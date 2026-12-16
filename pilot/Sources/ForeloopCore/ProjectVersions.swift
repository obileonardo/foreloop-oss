import CryptoKit
import Darwin
import Foundation

/// Private local checkpoints of project source. The prompt, terminal and Git index are never archived.
package struct ProjectVersions: Sendable {
    package enum Reason: String, Codable, Sendable { case prompt, manual, safety }

    package struct Checkpoint: Codable, Identifiable, Equatable, Sendable {
        package let id: UUID
        package let date: Date
        package let reason: Reason
        package let count: Int
        package let skipped: Int
        package let branch: String?
    }

    package enum Failure: Error, Equatable {
        case unsafe, busy, oversized, stale, unavailable, interrupted
    }

    struct Entry: Codable, Equatable, Sendable {
        let digest: Data
        let mode: mode_t
        let bytes: Int
        let stamp: String

        func sameContent(as other: Entry) -> Bool { digest == other.digest && mode == other.mode }
    }

    struct Snapshot: Codable, Sendable {
        let checkpoint: Checkpoint
        let files: [String: Entry]
    }

    struct Scan {
        var files = [String: Entry]()
        var content = [Data: Data]()
        var skipped = 0
        /// The latest change to any saved file or listed folder, and whether the request was already sent
        /// when the files read so far were last checked.
        var newest = 0
        var settled = false
        var repository: String?
        var branch: String?
        var revision: Data?
    }

    struct Archive {
        let root: URL
        let folder: URL
        let projectFD: Int32
        let archiveFD: Int32
        let objectFD: Int32
        let history: [Snapshot]
    }

    static let fileLimit = 1_048_576
    static let sizeLimit = 48 * 1_048_576
    static let archiveLimit = 256 * 1_048_576
    static let countLimit = 30
    private static let indexLimit = 40 * 1_048_576
    private static let index = "Checkpoints.plist"

    let storage: URL
    package init(storage: URL) { self.storage = storage }

    /// `sent` is the moment the request went to the agent, once it has. A capture still running then may
    /// finish, but it is saved only if everything in it last changed before that moment.
    @discardableResult
    package func capture(project: RegisteredProject, reason: Reason,
                         sent: @Sendable () -> Int? = { nil }) throws -> Checkpoint {
        try Task.checkCancellation()
        return try withArchive(project) { archive in
            let scan = try Self.scan(archive, reuseUnchanged: reason == .prompt, sent: sent)
            try Task.checkCancellation()
            if let sent = sent(), scan.newest >= sent || !PromptCheckpoint.hasExactTimes(archive.projectFD) {
                throw PromptCheckpoint.TooLate()
            }
            if let previous = archive.history.first, previous.files.count == scan.files.count,
               scan.files.allSatisfy({ previous.files[$0.key]?.sameContent(as: $0.value) == true }),
               previous.checkpoint.branch == scan.branch, previous.checkpoint.skipped == scan.skipped {
                return previous.checkpoint
            }
            return try Self.record(scan, reason: reason, in: archive, sent: sent)
        }
    }

    package func history(project: RegisteredProject) throws -> [Checkpoint] {
        try withArchive(project) { $0.history.map(\.checkpoint) }
    }

    static func digest(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }
    private static func key(_ digest: Data) -> String {
        digest.base64EncodedString().replacingOccurrences(of: "/", with: "_")
    }

    /// Pin both roots while doing work. A new directory at an old path gets a separate history.
    func withArchive<T>(_ project: RegisteredProject, _ body: (Archive) throws -> T) throws -> T {
        let candidate = URL(fileURLWithPath: project.path, isDirectory: true)
        guard project.path != "/", project.path != NSHomeDirectory(), candidate.pathComponents.count > 2,
              Self.allowedRoot(candidate), let root = ProjectRegistry.existingFolder(candidate), root.path == project.path,
              storage.isFileURL, Self.allowedRoot(storage) else { throw Failure.unsafe }
        let base = storage.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
        let destination = base.appendingPathComponent(storage.lastPathComponent, isDirectory: true)
        guard !destination.pathComponents.starts(with: root.pathComponents),
              !root.pathComponents.starts(with: destination.pathComponents),
              Self.allowedRoot(destination) else { throw Failure.unsafe }
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return try ProjectFileAccess.withRoot(root) { rootFD in
            var info = stat()
            guard fstat(rootFD, &info) == 0 else { throw Failure.unsafe }
            let identity = "\(root.path)\0\(info.st_dev)\0\(info.st_ino)\0\(info.st_birthtimespec.tv_sec)"
            let name = Self.key(Self.digest(Data(identity.utf8)))
            return try ProjectFileAccess.withRoot(base) { baseFD in
                let vault = try Self.directory(destination.lastPathComponent, in: baseFD)
                defer { close(vault) }
                let folder = try Self.directory(name, in: vault)
                defer { close(folder) }
                let lock = openat(folder, "write.lock", O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
                guard lock >= 0 else { throw Failure.unsafe }
                defer { close(lock) }
                guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw Failure.busy }
                // A concurrent process launch can retain this descriptor until exec.
                defer { flock(lock, LOCK_UN) }
                let objects = try Self.directory("objects", in: folder)
                defer { close(objects) }
                var history = [Snapshot]()
                if ProjectFileAccess.metadata(Self.index, in: folder) != nil {
                    guard let data = try ProjectFileAccess.read(Self.index, in: folder, maxBytes: Self.indexLimit),
                          let decoded = try? PropertyListDecoder().decode([Snapshot].self, from: data),
                          decoded.count <= Self.countLimit else { throw Failure.unavailable }
                    history = decoded
                }
                return try body(Archive(root: root, folder: destination.appendingPathComponent(name, isDirectory: true),
                                        projectFD: rootFD, archiveFD: folder, objectFD: objects, history: history))
            }
        }
    }

    static func directory(_ name: String, in parent: Int32) throws -> Int32 {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/") else { throw Failure.unsafe }
        if mkdirat(parent, name, 0o700) != 0, errno != EEXIST { throw Failure.unavailable }
        let fd = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        var info = stat()
        guard fd >= 0, fstat(fd, &info) == 0, info.st_uid == getuid(), info.st_mode & 0o077 == 0 else {
            if fd >= 0 { close(fd) }
            throw Failure.unsafe
        }
        return fd
    }

    static func object(_ entry: Entry, in archive: Archive) throws -> Data {
        guard entry.digest.count == 32, entry.bytes >= 0, entry.bytes <= fileLimit, entry.mode & ~0o777 == 0 else {
            throw Failure.unsafe
        }
        if entry.bytes == 0, entry.digest == digest(Data()) { return Data() }
        guard let data = try ProjectFileAccess.read(key(entry.digest), in: archive.objectFD, maxBytes: fileLimit),
              data.count == entry.bytes, digest(data) == entry.digest, allowedText(data) else { throw Failure.unavailable }
        return data
    }

    /// Each revision shares unchanged blobs. Publish a complete index before retiring any cached bytes.
    static func record(_ scan: Scan, reason: Reason, in archive: Archive,
                       sent: () -> Int? = { nil }) throws -> Checkpoint {
        var scan = scan
        let checkpoint = Checkpoint(id: UUID(), date: .now, reason: reason, count: scan.files.count,
                                    skipped: scan.skipped, branch: scan.branch)
        let current = Snapshot(checkpoint: checkpoint, files: scan.files)
        var history = [Snapshot]()
        var retained = Set<Data>()
        var bytes = 0
        for snapshot in [current] + archive.history.prefix(countLimit - 1) {
            var next = retained
            var total = bytes
            for entry in snapshot.files.values where next.insert(entry.digest).inserted { total += entry.bytes }
            guard total <= archiveLimit else { break }
            history.append(snapshot)
            retained = next
            bytes = total
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let indexData = try encoder.encode(history)
        guard indexData.count <= indexLimit else { throw Failure.oversized }
        var unpublished = [String]()
        defer {
            for name in unpublished { _ = unlinkat(archive.objectFD, name, 0) }
        }
        for (digest, data) in scan.content where !data.isEmpty {
            try Task.checkCancellation()
            try settle(&scan, in: archive, sent: sent)
            let name = key(digest)
            if ProjectFileAccess.metadata(name, in: archive.objectFD) == nil {
                guard try ProjectFileAccess.create(name, data: data, in: archive.objectFD, mode: 0o600) else { throw Failure.busy }
                unpublished.append(name)
            } else {
                guard try ProjectFileAccess.read(name, in: archive.objectFD, maxBytes: fileLimit) == data else {
                    throw Failure.unavailable
                }
            }
        }
        try validate(scan, in: archive)
        try Task.checkCancellation()
        if archive.history.isEmpty {
            guard try ProjectFileAccess.create(index, data: indexData, in: archive.archiveFD, mode: 0o600) else { throw Failure.busy }
        } else {
            let source = openat(archive.archiveFD, index, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard source >= 0 else { throw Failure.unavailable }
            defer { close(source) }
            try ProjectFileAccess.replace(index, data: indexData, in: archive.archiveFD, mode: 0o600, metadataFrom: source) {
                try Task.checkCancellation()
            }
        }
        unpublished.removeAll()
        let obsolete = Set(archive.history.flatMap { $0.files.values.map(\.digest) }).subtracting(retained)
        for digest in obsolete where digest.count == 32 {
            _ = unlinkat(archive.objectFD, key(digest), 0)
        }
        return checkpoint
    }
}
