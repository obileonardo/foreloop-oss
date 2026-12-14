import Darwin
import Foundation

/// Captures one existing text file from an assigned checkout for a later approval.
public struct ManagedEditSnapshot: Sendable {
    static let maximumBytes = 16_000

    public enum EditError: LocalizedError {
        case invalidFile, stale, invalidReplacement

        public var errorDescription: String? {
            switch self {
            case .invalidFile: "Choose a small, regular UTF-8 text file inside an allowed write folder."
            case .stale: "The reviewed file or its checkout changed. Request a new proposal."
            case .invalidReplacement: "The agent did not return a safe replacement for the selected text file."
            }
        }
    }

    private struct Identity: Equatable, Sendable {
        let device: dev_t
        let inode: ino_t

        init(_ info: stat) {
            device = info.st_dev
            inode = info.st_ino
        }
    }

    public let relativePath: String
    public let original: String
    private let root: URL
    private let originalBytes: Data
    private let file: Identity
    private let directory: Identity
    private let mode: mode_t

    public static func capture(_ relativePath: String, in root: URL, writableFolders: [String]) throws -> Self {
        let parts = try pathParts(relativePath)
        guard writableFolders.contains(where: { folder in
            guard let allowed = try? pathParts(folder) else { return false }
            return parts.count > allowed.count && parts.starts(with: allowed)
        }) else { throw EditError.invalidFile }
        return try withParent(parts, in: root) { parent, name in
            try withFile(name, in: parent) { descriptor, info in
                let bytes = try read(descriptor)
                let text = try validatedText(bytes)
                return Self(relativePath: relativePath, original: text, root: root, originalBytes: bytes,
                            file: Identity(info), directory: try identity(parent), mode: info.st_mode & 0o777)
            }
        }
    }

    public func apply(_ replacement: String) throws {
        let bytes = try replacementBytes(replacement)
        let parts = try Self.pathParts(relativePath)
        try Self.withParent(parts, in: root) { folder, name in
            guard try Self.identity(folder) == directory else { throw EditError.stale }
            try Self.withFile(name, in: folder) { descriptor, info in
                guard flock(descriptor, LOCK_EX | LOCK_NB) == 0, Identity(info) == file,
                      info.st_mode & 0o777 == mode, try Self.read(descriptor) == originalBytes else { throw EditError.stale }
                try ProjectFileAccess.replace(name, data: bytes, in: folder, mode: mode, metadataFrom: descriptor) {
                    let currentDirectory = try Self.withParent(parts, in: root) { parent, _ in try Self.identity(parent) }
                    guard currentDirectory == directory, let current = ProjectFileAccess.metadata(name, in: folder), Identity(current) == file,
                          current.st_nlink == 1, current.st_mode & 0o777 == mode,
                          try Self.read(descriptor) == originalBytes else { throw EditError.stale }
                }
            }
        }
    }

    /// True while the file, its folder and its bytes still match what was reviewed. Takes no lock.
    public func isCurrent() -> Bool {
        guard let parts = try? Self.pathParts(relativePath) else { return false }
        return (try? Self.withParent(parts, in: root) { folder, name in
            guard try Self.identity(folder) == directory else { return false }
            return try Self.withFile(name, in: folder) { descriptor, info in
                guard Identity(info) == file, info.st_mode & 0o777 == mode else { return false }
                return try Self.read(descriptor) == originalBytes
            }
        }) == true
    }

    public func replacementBytes(_ replacement: String) throws -> Data {
        let bytes = Data(replacement.utf8)
        _ = try Self.validatedText(bytes)
        return bytes
    }

    private static func pathParts(_ path: String) throws -> [String] {
        let parts = path.components(separatedBy: "/")
        guard path.utf8.count <= 1024, parts.count <= 24,
              parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") }),
              !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              ProjectHandoff.isAllowed(URL(fileURLWithPath: "/" + path)),
              SafetyGuards.redactSecrets(in: path) == path else { throw EditError.invalidFile }
        return parts
    }

    private static func withParent<T>(_ parts: [String], in root: URL, _ work: (Int32, String) throws -> T) throws -> T {
        guard ProjectRegistry.existingFolder(root)?.path == root.path, let name = parts.last,
              ProjectHandoff.isAllowed(root.appendingPathComponent(parts.joined(separator: "/"))) else { throw EditError.stale }
        return try ProjectFileAccess.withRoot(root) { descriptor in
            func descend(_ remainder: ArraySlice<String>, in folder: Int32) throws -> T {
                guard let component = remainder.first else { return try work(folder, name) }
                guard let result = try ProjectFileAccess.withDirectory(component, in: folder, create: false, {
                    try descend(remainder.dropFirst(), in: $0)
                }) else { throw EditError.stale }
                return result
            }
            return try descend(parts.dropLast(), in: descriptor)
        }
    }

    private static func withFile<T>(_ name: String, in folder: Int32, _ work: (Int32, stat) throws -> T) throws -> T {
        let fd = openat(folder, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw EditError.invalidFile }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, ProjectFileAccess.isRegularFile(info), info.st_nlink == 1,
              info.st_mode & 0o7111 == 0, info.st_size >= 0, info.st_size <= maximumBytes else { throw EditError.invalidFile }
        return try work(fd, info)
    }

    private static func identity(_ fd: Int32) throws -> Identity {
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw EditError.stale }
        return Identity(info)
    }

    private static func read(_ fd: Int32) throws -> Data {
        guard lseek(fd, 0, SEEK_SET) == 0 else { throw EditError.stale }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        let bytes = try handle.read(upToCount: maximumBytes + 1) ?? Data()
        guard bytes.count <= maximumBytes else { throw EditError.invalidFile }
        return bytes
    }

    private static func validatedText(_ bytes: Data) throws -> String {
        // Decoding drops a leading byte order mark, so require an exact round trip. Otherwise the reviewed
        // diff would differ from the bytes that are written.
        guard bytes.count <= maximumBytes, let text = String(data: bytes, encoding: .utf8), Data(text.utf8) == bytes,
              text.unicodeScalars.allSatisfy({ $0 == "\n" || $0 == "\r" || $0 == "\t" || !CharacterSet.controlCharacters.contains($0) }),
              SafetyGuards.redactSecrets(in: text) == text else { throw EditError.invalidReplacement }
        return text
    }
}
