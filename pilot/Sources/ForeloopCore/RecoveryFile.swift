import Darwin
import Foundation

/// Recovery files are per-user. Publish only after the private file is complete.
package enum RecoveryFile {
    package static func write(_ data: Data, to url: URL, limit: Int) throws {
        guard data.count <= limit else { throw CocoaError(.fileWriteOutOfSpace) }
        let parent = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try ProjectFileAccess.withRoot(parent) { folder in
            let staging = ".recovery-\(UUID()).tmp"
            let fd = openat(folder, staging, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
            defer { _ = unlinkat(folder, staging, 0) }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            try handle.write(contentsOf: data)
            try handle.close()
            guard renameat(folder, staging, folder, url.lastPathComponent) == 0 else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
    }

    package static func read(_ url: URL, limit: Int) throws -> Data? {
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        if fd < 0 && errno == ENOENT { return nil }
        guard fd >= 0 else { throw CocoaError(.fileReadNoPermission) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, ProjectFileAccess.isRegularFile(info),
              info.st_uid == getuid(), info.st_nlink == 1, info.st_size <= limit,
              let data = try handle.read(upToCount: limit + 1), data.count <= limit else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return data
    }

    package static func clear(_ url: URL) throws {
        if unlink(url.path) != 0 && errno != ENOENT { throw CocoaError(.fileWriteNoPermission) }
    }
}
