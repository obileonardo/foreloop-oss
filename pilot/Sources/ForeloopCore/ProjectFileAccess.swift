import Darwin
import Foundation

enum ProjectFileAccess {
    private static let ignoreRules = Data("*\n!.gitignore\n".utf8)

    static func withRoot<T>(_ url: URL, _ work: (Int32) throws -> T) throws -> T {
        guard let folder = ProjectRegistry.existingFolder(url) else { throw CocoaError(.fileReadNoPermission) }
        let descriptor = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw failure() }
        defer { close(descriptor) }
        return try work(descriptor)
    }

    static func metadata(_ name: String, in folder: Int32) -> stat? {
        var info = stat()
        return fstatat(folder, name, &info, AT_SYMLINK_NOFOLLOW) == 0 ? info : nil
    }

    static func isRegularFile(_ info: stat) -> Bool {
        (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG)
    }

    static func create(_ name: String, data: Data, in folder: Int32, mode: mode_t) throws -> Bool {
        let staging = ".foreloop-\(UUID().uuidString).draft"
        let descriptor = openat(folder, staging, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode)
        guard descriptor >= 0 else { throw failure() }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { _ = unlinkat(folder, staging, 0) }
        try handle.write(contentsOf: data)
        try handle.close()
        if linkat(folder, staging, folder, name, 0) == 0 { return true }
        if errno == EEXIST { return false }
        throw failure()
    }

    static func replace(_ name: String, data: Data, in folder: Int32, mode: mode_t, metadataFrom source: Int32,
                        validate: () throws -> Void) throws {
        let staging = ".foreloop-\(UUID().uuidString).draft"
        let fd = openat(folder, staging, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw failure() }
        defer {
            close(fd)
            _ = unlinkat(folder, staging, 0)
        }
        try FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: data)
        let metadata = copyfile_flags_t(COPYFILE_ACL | COPYFILE_XATTR)
        guard fchmod(fd, mode) == 0, fcopyfile(source, fd, nil, metadata) == 0, fsync(fd) == 0 else { throw failure() }
        try validate()
        guard renameat(folder, staging, folder, name) == 0 else { throw failure() }
    }

    static func read(_ name: String, in folder: Int32, maxBytes: Int, allowPrefix: Bool = false) throws -> Data? {
        let descriptor = openat(folder, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, isRegularFile(info), info.st_size > 0,
              allowPrefix || info.st_size <= maxBytes,
              let data = try handle.read(upToCount: allowPrefix ? maxBytes : maxBytes + 1), data.count <= maxBytes else { return nil }
        return data
    }

    static func withDirectory<T>(_ name: String, in parent: Int32, create: Bool,
                                 _ work: (Int32) throws -> T) throws -> T? {
        if create, mkdirat(parent, name, 0o700) != 0, errno != EEXIST { throw failure() }
        let descriptor = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if descriptor < 0, !create, errno == ENOENT { return nil }
        guard descriptor >= 0 else { throw failure() }
        defer { close(descriptor) }
        return try work(descriptor)
    }

    static func withLocalCollection<T>(_ name: String, in project: URL, create: Bool,
                                       _ work: (Int32) throws -> T) throws -> T? {
        try withRoot(project) { root in
            let result = try withDirectory(".foreloop", in: root, create: create) { state in
                try withDirectory(name, in: state, create: create, work)
            }
            return result ?? nil
        }
    }

    static func ensureGitIgnore(in directory: Int32) throws -> Bool {
        if metadata(".gitignore", in: directory) == nil {
            _ = try create(".gitignore", data: ignoreRules, in: directory, mode: 0o644)
        }
        return try read(".gitignore", in: directory, maxBytes: ignoreRules.count) == ignoreRules
    }

    static func publishFolder(named name: String, in parent: URL, populate: (URL) throws -> Void) throws -> URL {
        guard let parent = ProjectRegistry.existingFolder(parent), !name.isEmpty, !name.hasPrefix("."),
              !name.contains("/"), !name.contains("\0") else { throw CocoaError(.fileWriteNoPermission) }
        let draft = ".foreloop-folder-\(UUID().uuidString)"
        try withRoot(parent) { folder in
            guard metadata(name, in: folder) == nil else { throw CocoaError(.fileWriteFileExists) }
            let stage = parent.appendingPathComponent(draft, isDirectory: true)
            try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            var published = false
            defer { if !published { try? FileManager.default.removeItem(at: stage) } }
            try populate(stage)
            if renameatx_np(folder, draft, folder, name, UInt32(RENAME_EXCL)) != 0 {
                if errno == EEXIST { throw CocoaError(.fileWriteFileExists) }
                throw failure()
            }
            published = true
        }
        return parent.appendingPathComponent(name, isDirectory: true)
    }

    static func names(in directory: Int32) throws -> [String] {
        let descriptor = dup(directory)
        guard descriptor >= 0 else { throw failure() }
        guard let files = fdopendir(descriptor) else {
            let error = failure()
            close(descriptor)
            throw error
        }
        defer { closedir(files) }
        var names: [String] = []
        while let item = readdir(files) {
            var name = item.pointee.d_name
            let size = MemoryLayout.size(ofValue: name)
            let path = withUnsafePointer(to: &name) {
                $0.withMemoryRebound(to: CChar.self, capacity: size) { String(validatingCString: $0) }
            }
            if let path, path != ".", path != ".." { names.append(path) }
        }
        return names
    }

    private static func failure() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
