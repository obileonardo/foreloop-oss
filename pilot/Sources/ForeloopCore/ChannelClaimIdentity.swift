import Darwin
import Foundation

/// The process start timestamp distinguishes a surviving owner from a reused PID.
struct ChannelProcessIdentity: Equatable {
    let pid: Int32
    let start: String

    enum Liveness { case alive, gone, unknown }

    static func read(_ pid: Int32, parent: Int32? = nil) -> Self? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_pid == UInt32(pid), parent.map({ info.pbi_ppid == UInt32($0) }) != false else { return nil }
        return Self(pid: pid, start: "\(info.pbi_start_tvsec).\(info.pbi_start_tvusec)")
    }

    var liveness: Liveness {
        if let current = Self.read(pid) { return self == current ? .alive : .gone }
        if pid > 0, kill(pid, 0) == -1, errno == ESRCH { return .gone }
        return .unknown
    }
}

/// Resolve the checkout's actual Git common directory, including linked worktrees.
/// The device/inode key also keeps the repository shared after a directory rename.
struct ChannelGitIdentity {
    let repository: String
    let branch: String?

    init(_ path: String) throws {
        let root = URL(fileURLWithPath: path, isDirectory: true)
        guard let checkout = ProjectRegistry.existingFolder(root), checkout.path == path else { throw ChannelStore.StoreError.unavailable }
        let entry = checkout.appendingPathComponent(".git")
        let local: URL
        if let directory = ProjectRegistry.existingFolder(entry), directory.path == entry.path {
            local = directory
        } else {
            guard let pointer = Self.line(entry), pointer.hasPrefix("gitdir: "),
                  let directory = ProjectRegistry.existingFolder(Self.resolve(String(pointer.dropFirst(8)), from: checkout))
            else { throw ChannelStore.StoreError.unavailable }
            local = directory
        }
        let common: URL
        let commonPointer = local.appendingPathComponent("commondir")
        if FileManager.default.fileExists(atPath: commonPointer.path) {
            guard let raw = Self.line(commonPointer), let directory = ProjectRegistry.existingFolder(Self.resolve(raw, from: local)),
                  let backlink = Self.line(local.appendingPathComponent("gitdir")),
                  Self.resolve(backlink, from: local).resolvingSymlinksInPath().path == entry.path
            else { throw ChannelStore.StoreError.unavailable }
            common = directory
        } else {
            common = local
        }
        var info = stat()
        guard ProjectRegistry.existingFolder(common.appendingPathComponent("objects")) != nil,
              let head = Self.line(local.appendingPathComponent("HEAD")),
              stat(common.path, &info) == 0 else { throw ChannelStore.StoreError.unavailable }
        repository = "\(info.st_dev):\(info.st_ino)"
        let prefix = "ref: refs/heads/"
        branch = head.hasPrefix(prefix) ? String(head.dropFirst(prefix.count)) : nil
    }

    private static func resolve(_ value: String, from root: URL) -> URL {
        URL(fileURLWithPath: value, relativeTo: root).standardizedFileURL
    }

    private static func line(_ url: URL) -> String? {
        guard !SafetyGuards.isExcludedPath(url.path) else { return nil }
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var attributes = stat()
        guard fstat(fd, &attributes) == 0, attributes.st_mode & S_IFMT == S_IFREG,
              let data = try? handle.read(upToCount: 16_385), data.count <= 16_384,
              let raw = String(data: data, encoding: .utf8) else { return nil }
        let value = raw.trimmingCharacters(in: .newlines)
        guard !value.isEmpty, !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        return value
    }
}
