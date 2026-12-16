import Darwin
import Foundation

extension ProjectVersions {
    static func allowedRoot(_ url: URL) -> Bool {
        !SafetyGuards.isExcludedPath(url.path) &&
        !url.pathComponents.contains { $0.lowercased().hasPrefix("onedrive") || $0.lowercased() == ".git" }
    }

    static func allowedPath(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard path.utf8.count <= 1024, !parts.isEmpty, parts.count <= 32,
              !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              !path.hasPrefix(":"), parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") }),
              SafetyGuards.redactSecrets(in: path) == path else { return false }
        let url = URL(fileURLWithPath: "/" + path)
        guard ProjectHandoff.isAllowed(url), allowedRoot(url) else { return false }
        for component in parts {
            let name = component.lowercased()
            if skippedNames.contains(name) || name.hasSuffix(".app") || name.hasPrefix("id_rsa")
                || name.hasPrefix("id_ed25519") || name.hasPrefix("id_dsa") || name.hasPrefix("id_ecdsa")
                || name.hasPrefix("service-account") || name.hasPrefix("credentials.")
                || name.hasPrefix("secrets.") || name.hasSuffix(".keychain-db") || name.contains("private-key") { return false }
        }
        return !binaryExtensions.contains(url.pathExtension.lowercased())
    }

    private static let skippedNames: Set<String> = [
        "build", "dist", "deriveddata", "node_modules", "vendor", "target", "pods", "__pycache__", "venv",
        "exports", "logs", "secrets", "credentials", "private keys", "passwords", "tokens", "keychains",
        "google-services.json", "googleservice-info.plist", "package-lock.bak", "yarn-error.log",
        "authorized_keys", "known_hosts", "terraform.tfstate.backup"
    ]
    private static let binaryExtensions: Set<String> = [
        "mov", "mp4", "mp3", "aiff", "wav", "m4a", "png", "jpg", "jpeg", "gif", "webp", "avif", "heic",
        "pdf", "docx", "xlsx", "woff", "woff2", "ttf", "otf", "gz", "zip", "7z", "tar", "dmg", "bin",
        "db", "sqlite", "sqlite3", "p8", "crt", "cer", "der", "gpg", "jks", "kdbx", "log", "mobileprovision",
        "asc", "ovpn", "tfstate"
    ]

    private static let sensitive = try? NSRegularExpression(
        pattern: #"(?im)-----BEGIN [^-\r\n]*PRIVATE KEY|(?:password|passwd|api[_-]?key|(?:refresh|access)[_-]?token|client[_-]?secret|secret[_-]?key|\b(?:token|secret|authorization)\b)["']?\s*[:=]\s*["']?[^\s"']+|://[^/\s:]+:[^/\s]+@|\b(?:AKIA|ASIA)[A-Z0-9]{16}\b"#)

    static func allowedText(_ data: Data) -> Bool {
        let binary = data.withUnsafeBytes { bytes in
            bytes.baseAddress.map { memchr($0, 0, bytes.count) != nil } ?? false
        }
        guard !binary, let sensitive, let text = String(data: data, encoding: .utf8),
              SafetyGuards.redactSecrets(in: text) == text else { return false }
        return sensitive.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil
    }

    static func withParent<T>(_ path: String, root: Int32, create: Bool = false,
                              _ body: (Int32, String) throws -> T) throws -> T? {
        guard allowedPath(path) else { throw Failure.unsafe }
        let components = path.components(separatedBy: "/")
        func visit(_ folder: Int32, _ index: Int) throws -> T? {
            let name = components[index]
            guard index < components.count - 1 else { return try body(folder, name) }
            return try ProjectFileAccess.withDirectory(name, in: folder, create: create) { child in
                guard ProjectFileAccess.metadata(".git", in: child) == nil else { throw Failure.unsafe }
                return try visit(child, index + 1)
            } ?? nil
        }
        return try visit(root, 0)
    }

    // Only an automatic baseline can reuse content. A review and every
    // restore read the actual file again before any change to the project.
    private static func stamp(_ info: stat) -> String {
        "\(info.st_dev):\(info.st_ino):\(info.st_size):\(info.st_mode):" +
        "\(info.st_ctimespec.tv_sec).\(info.st_ctimespec.tv_nsec):\(info.st_mtimespec.tv_sec).\(info.st_mtimespec.tv_nsec)"
    }

    /// Unlike the modification date, no program can set this one back.
    private static func changed(_ info: stat) -> Int { PromptCheckpoint.nanoseconds(info.st_ctimespec) }

    static func read(_ fd: Int32) throws -> (Entry, Data) {
        var before = stat(), after = stat()
        guard fstat(fd, &before) == 0, ProjectFileAccess.isRegularFile(before), before.st_nlink == 1,
              before.st_mode & 0o7000 == 0, before.st_size >= 0, before.st_size <= fileLimit,
              lseek(fd, 0, SEEK_SET) == 0 else { throw Failure.stale }
        let bytes = try FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: fileLimit + 1) ?? Data()
        guard before.st_size == bytes.count, fstat(fd, &after) == 0, before.st_mode == after.st_mode,
              before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec,
              before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec else { throw Failure.stale }
        return (Entry(digest: digest(bytes), mode: before.st_mode & 0o777, bytes: bytes.count, stamp: stamp(before)), bytes)
    }

    /// Enumerate by descriptor, then ask Git for the ignored subset before opening any candidate file.
    static func scan(_ archive: Archive, including prior: [String] = [], reuseUnchanged: Bool = false,
                     sent: () -> Int? = { nil }) throws -> Scan {
        var scan = Scan()
        var root = stat()
        guard fstat(archive.projectFD, &root) == 0 else { throw Failure.unsafe }
        var candidates = [String: (stamp: String, changed: Int)]()
        var visited = 0
        var usesIgnore = false
        func collect(in folder: Int32, prefix: String) throws {
            try Task.checkCancellation()
            if ProjectFileAccess.metadata(".gitignore", in: folder) != nil { usesIgnore = true }
            for name in try ProjectFileAccess.names(in: folder) {
                try Task.checkCancellation()
                if name.hasPrefix(".") {
                    if name != ".git" && name != ".foreloop" && name != ".DS_Store" { scan.skipped += 1 }
                    continue
                }
                visited += 1
                guard visited <= 40_000 else { throw Failure.oversized }
                let path = prefix + name
                guard allowedPath(path), let info = ProjectFileAccess.metadata(name, in: folder),
                      info.st_dev == root.st_dev else {
                    scan.skipped += 1
                    continue
                }
                if info.st_mode & S_IFMT == S_IFDIR {
                    try ProjectFileAccess.withDirectory(name, in: folder, create: false) { child in
                        guard ProjectFileAccess.metadata(".git", in: child) == nil else { scan.skipped += 1; return }
                        try collect(in: child, prefix: path + "/")
                    }
                } else if ProjectFileAccess.isRegularFile(info), info.st_nlink == 1,
                          info.st_size <= fileLimit, info.st_mode & 0o7000 == 0 {
                    candidates[path] = (stamp(info), changed(info))
                } else { scan.skipped += 1 }
            }
            // Read after the listing, so a file added or removed in the meantime shows here.
            var listed = stat()
            guard fstat(folder, &listed) == 0 else { throw Failure.stale }
            scan.newest = max(scan.newest, changed(listed))
        }
        // A fresh file description gives each scan an independent directory cursor.
        try ProjectFileAccess.withDirectory(".", in: archive.projectFD, create: false) { try collect(in: $0, prefix: "") }
        let paths = Set(candidates.keys).union(prior)
        try Task.checkCancellation()
        guard paths.count <= 12_000, prior.allSatisfy(allowedPath) else { throw Failure.oversized }
        let ignored = try ignoredPaths(paths, archive: archive, usesIgnore: usesIgnore, scan: &scan)
        guard ignored.isDisjoint(with: prior) else { throw Failure.unsafe }
        var bytes = 0
        var unread = [String: String]()
        for (path, file) in candidates {
            try Task.checkCancellation()
            if ignored.contains(path) { scan.skipped += 1; continue }
            scan.newest = max(scan.newest, file.changed)
            guard reuseUnchanged, let previous = archive.history.first?.files[path], previous.stamp == file.stamp else {
                unread[path] = file.stamp
                continue
            }
            scan.files[path] = previous
            bytes += previous.bytes
            guard bytes <= sizeLimit else { throw Failure.oversized }
        }
        // Reading takes a fraction of the time the privacy filter needs. Hold the contents first, so a request
        // sent in the meantime rarely catches a file unread.
        var held = [(path: String, data: Data)]()
        var heldBytes = 0
        func filter() throws {
            for (path, data) in held {
                try Task.checkCancellation()
                try settle(&scan, in: archive, sent: sent)
                guard let digest = scan.files[path]?.digest, archive.history.first?.files[path]?.digest == digest ||
                      scan.content[digest] != nil || allowedText(data) else {
                    scan.files[path] = nil
                    scan.skipped += 1
                    continue
                }
                bytes += data.count
                guard bytes <= sizeLimit else { throw Failure.oversized }
                scan.content[digest] = data
            }
            held.removeAll(keepingCapacity: true)
            heldBytes = 0
        }
        for (path, stamp) in unread {
            try Task.checkCancellation()
            try settle(&scan, in: archive, sent: sent)
            let file = try withParent(path, root: archive.projectFD) { folder, name in
                let fd = openat(folder, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
                guard fd >= 0 else { throw Failure.stale }
                defer { close(fd) }
                return try read(fd)
            }
            guard let (entry, data) = file, entry.stamp == stamp else { throw Failure.stale }
            scan.files[path] = entry
            held.append((path, data))
            heldBytes += data.count
            if heldBytes > sizeLimit { try filter() }
        }
        try filter()
        return scan
    }

    /// Once the request is sent, check that the files read so far are unchanged. From then on the agent may
    /// edit them: this capture already holds their contents from before the request.
    static func settle(_ scan: inout Scan, in archive: Archive, sent: () -> Int?) throws {
        guard !scan.settled, sent() != nil else { return }
        try validateFiles(scan, in: archive)
        scan.settled = true
    }

    private static func validateFiles(_ scan: Scan, in archive: Archive) throws {
        for (path, entry) in scan.files {
            try Task.checkCancellation()
            let valid = try withParent(path, root: archive.projectFD) { folder, name in
                guard let info = ProjectFileAccess.metadata(name, in: folder) else { return false }
                return info.st_nlink == 1 && stamp(info) == entry.stamp
            }
            guard valid == true else { throw Failure.stale }
        }
    }

    /// A long capture can overlap another edit or checkout. Check again after writing
    /// the private objects and before publishing the snapshot or restoring any source.
    static func validate(_ scan: Scan, in archive: Archive) throws {
        if !scan.settled { try validateFiles(scan, in: archive) }
        if let checkout = try checkoutRoot(archive) {
            let identity = try ChannelGitIdentity(checkout.path)
            guard scan.repository == identity.repository, scan.branch == identity.branch,
                  scan.revision == (try git(["rev-parse", "--verify", "--quiet", "HEAD"], archive: archive))
            else { throw Failure.stale }
        } else if scan.repository != nil { throw Failure.stale }
    }

    private static func ignoredPaths(_ paths: Set<String>, archive: Archive, usesIgnore: Bool,
                                     scan: inout Scan) throws -> Set<String> {
        let flags: [String]
        if let checkout = try checkoutRoot(archive) {
            let identity = try ChannelGitIdentity(checkout.path)
            guard let branch = identity.branch, SafetyGuards.redactSecrets(in: branch) == branch else { throw Failure.unsafe }
            scan.repository = identity.repository
            scan.branch = branch
            scan.revision = try git(["rev-parse", "--verify", "--quiet", "HEAD"], archive: archive)
            flags = []
        } else {
            guard usesIgnore else { return [] }
            // Plain folders may ship .gitignore files. Give Git an empty, private rules context.
            let rules = archive.folder.appendingPathComponent("ignore").path
            if ProjectFileAccess.metadata("ignore", in: archive.archiveFD) == nil {
                _ = try git(["init", "--quiet", "--bare", "--template=", rules], archive: archive)
            }
            guard let info = ProjectFileAccess.metadata("ignore", in: archive.archiveFD),
                  info.st_mode & S_IFMT == S_IFDIR else { throw Failure.unsafe }
            flags = ["--git-dir", rules, "--work-tree", archive.root.path]
        }
        guard !paths.isEmpty else { return [] }
        let input = Data((paths.joined(separator: "\0") + "\0").utf8)
        let output = try git(flags + ["check-ignore", "--no-index", "-z", "--stdin"], archive: archive, input: input)
        var ignored = Set<String>()
        for row in output.split(separator: 0) {
            guard let path = String(bytes: row, encoding: .utf8), paths.contains(path) else { throw Failure.unsafe }
            ignored.insert(path)
        }
        return ignored
    }

    /// A registered subfolder still inherits ignore rules from the containing Git project.
    private static func checkoutRoot(_ archive: Archive) throws -> URL? {
        var directory = archive.root
        var root = stat()
        guard fstat(archive.projectFD, &root) == 0 else { throw Failure.unsafe }
        while directory.path != "/" {
            var current = stat(), git = stat()
            guard stat(directory.path, &current) == 0, current.st_mode & S_IFMT == S_IFDIR else { throw Failure.unsafe }
            if directory == archive.root, current.st_ino != root.st_ino || current.st_dev != root.st_dev { throw Failure.stale }
            guard current.st_dev == root.st_dev else { return nil }
            if lstat(directory.appendingPathComponent(".git").path, &git) == 0 { return directory }
            guard errno == ENOENT else { throw Failure.unsafe }
            directory.deleteLastPathComponent()
        }
        return nil
    }

    /// No shell, user config, network, hooks or inherited agent environment.
    private static func git(_ arguments: [String], archive: Archive, input: Data? = nil) throws -> Data {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        child.arguments = ["--no-optional-locks", "-C", archive.root.path, "-c", "core.fsmonitor=false",
                           "-c", "core.hooksPath=/dev/null", "-c", "protocol.allow=never"] + arguments
        child.environment = ["PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
                             "GIT_TERMINAL_PROMPT": "0", "GIT_NO_LAZY_FETCH": "1", "GIT_NO_REPLACE_OBJECTS": "1"]
        let output = Pipe()
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        child.standardInput = FileHandle.nullDevice
        if let input {
            let name = UUID().uuidString
            let fd = openat(archive.archiveFD, name, O_CREAT | O_RDWR | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
            guard fd >= 0 else { throw Failure.unavailable }
            let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            guard unlinkat(archive.archiveFD, name, 0) == 0 else { throw Failure.unavailable }
            try file.write(contentsOf: input)
            try file.seek(toOffset: 0)
            child.standardInput = file
        }
        try child.run()
        let timeout = DispatchWorkItem { if child.isRunning { child.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 8, execute: timeout)
        defer { timeout.cancel() }
        let limit = max(256, input?.count ?? 0)
        var data = Data()
        while data.count <= limit, let bytes = try output.fileHandleForReading.read(upToCount: min(65_536, limit + 1 - data.count)) {
            if bytes.isEmpty { break }
            data.append(bytes)
        }
        try output.fileHandleForReading.close()
        child.waitUntilExit()
        guard child.terminationReason == .exit, [0, 1].contains(child.terminationStatus),
              data.count <= limit, child.terminationStatus == 0 || data.isEmpty else { throw Failure.unavailable }
        return data
    }
}
