import Darwin
import Foundation

public struct ProjectFiles: Sendable {
    public struct Entry: Identifiable, Equatable, Sendable {
        public let url: URL
        public let relativePath: String
        public let isDirectory: Bool
        fileprivate let device: dev_t
        fileprivate let inode: ino_t

        public var id: String { relativePath }
        public var name: String { url.lastPathComponent }
    }

    private let root: URL

    public init(project: RegisteredProject) throws {
        guard let folder = ProjectRegistry.existingFolder(URL(fileURLWithPath: project.path, isDirectory: true)) else {
            throw CocoaError(.fileReadNoPermission)
        }
        root = folder
    }

    public func children(in directory: String = "") throws -> [Entry] {
        let folder: URL
        if directory.isEmpty {
            folder = root
        } else if let entry = entry(at: directory), entry.isDirectory {
            folder = entry.url
        } else {
            throw CocoaError(.fileReadNoPermission)
        }
        let children = try FileManager.default.contentsOfDirectory(at: folder,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants])
        let entries = children.compactMap { file in
            let path = directory.isEmpty ? file.lastPathComponent : directory + "/" + file.lastPathComponent
            return entry(at: path)
        }
        return entries.sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    public func entry(at path: String) -> Entry? {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !components.isEmpty, components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
              !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        return checkedEntry(root.appendingPathComponent(path), relativePath: path)
    }

    /// Open each component relative to its parent, even if a folder moved since enumeration.
    func searchContents(of entry: Entry, remaining: inout Int) throws -> String? {
        guard !entry.isDirectory, remaining > 0 else { return nil }
        func read(_ parent: Int32, path: ArraySlice<Substring>) throws -> String? {
            guard let first = path.first else { return nil }
            let name = String(first)
            if path.count > 1 {
                return try ProjectFileAccess.withDirectory(name, in: parent, create: false) {
                    try read($0, path: path.dropFirst())
                } ?? nil
            }
            let descriptor = openat(parent, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
            guard descriptor >= 0 else { return nil }
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            defer { try? handle.close() }
            var info = stat()
            guard fstat(descriptor, &info) == 0, ProjectFileAccess.isRegularFile(info), info.st_nlink == 1,
                  info.st_dev == entry.device, info.st_ino == entry.inode, info.st_size > 0,
                  info.st_size <= 524_288 else { return nil }
            guard info.st_size <= remaining else { remaining = 0; return nil }
            remaining -= Int(info.st_size)
            guard let data = try handle.read(upToCount: Int(info.st_size) + 1),
                  data.count == info.st_size, !data.contains(0) else { return nil }
            return String(data: data, encoding: .utf8)
        }
        return try ProjectFileAccess.withRoot(root) {
            try read($0, path: entry.relativePath.split(separator: "/")[...])
        }
    }

    private func checkedEntry(_ file: URL, relativePath: String) -> Entry? {
        guard !relativePath.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              ProjectHandoff.isAllowed(file),
              file.resolvingSymlinksInPath().path == file.path,
              ProjectHandoff.isAllowed(root) else { return nil }
        var info = stat()
        guard lstat(file.path, &info) == 0 else { return nil }
        let kind = info.st_mode & mode_t(S_IFMT)
        guard kind == mode_t(S_IFDIR) || kind == mode_t(S_IFREG) else { return nil }
        return Entry(url: file, relativePath: relativePath, isDirectory: kind == mode_t(S_IFDIR),
                     device: info.st_dev, inode: info.st_ino)
    }
}
