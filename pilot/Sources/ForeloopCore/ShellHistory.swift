import Darwin
import Foundation

public struct ShellHistoryEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let command: String
    public let project: String
    public let directory: String
    public let recordedAt: Date
}

public enum ShellHistory {
    public static func entry(command: String, project: String, directory: String, now: Date = .now) -> ShellHistoryEntry? {
        guard let first = command.first, !first.isWhitespace, command.utf8.count <= 8192,
              !command.contains("\0"), !SafetyGuards.isExcludedPath(project),
              ProjectRegistry.existingFolder(URL(fileURLWithPath: directory)) != nil,
              command.range(of: #"(?i)\b\w*(?:KEY|TOKEN|SECRET|PASSWORD)\w*\s*=|--(?:password|token|api-key)(?:\s|=)"#,
                            options: .regularExpression) == nil,
              SafetyGuards.redactSecrets(in: command) == command else { return nil }
        return ShellHistoryEntry(id: UUID(), command: command, project: project, directory: directory, recordedAt: now)
    }

    public static func append(_ entry: ShellHistoryEntry, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let handle = try openHistory(url, flags: O_WRONLY | O_APPEND | O_CREAT)
        defer { try? handle.close() }
        guard flock(handle.fileDescriptor, LOCK_EX) == 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { flock(handle.fileDescriptor, LOCK_UN) }
        var line = Data([10])
        line.append(try JSONEncoder().encode(entry))
        line.append(10)
        try handle.write(contentsOf: line)
    }

    public static func search(in url: URL, query: String, project: String? = nil, limit: Int = 150) async throws -> [ShellHistoryEntry] {
        guard limit > 0, FileManager.default.fileExists(atPath: url.path) else { return [] }
        let handle = try openHistory(url, flags: O_RDONLY)
        defer { try? handle.close() }
        let query = query.lowercased().filter { !$0.isWhitespace }
        let decoder = JSONDecoder()
        var matches: [ShellHistoryEntry] = []
        for try await line in handle.bytes.lines {
            try Task.checkCancellation()
            guard let entry = try? decoder.decode(ShellHistoryEntry.self, from: Data(line.utf8)),
                  project == nil || project == entry.project, matchesQuery(query, in: entry.command) else { continue }
            matches.append(entry)
            if matches.count > 2 * limit { matches.removeFirst(limit) }
        }
        return Array(matches.suffix(limit).reversed())
    }

    private static func matchesQuery(_ query: String, in command: String) -> Bool {
        var remaining = query[...]
        for character in command.lowercased() {
            if remaining.isEmpty { break }
            if character == remaining.first { remaining.removeFirst() }
        }
        return remaining.isEmpty
    }

    private static func openHistory(_ url: URL, flags: Int32) throws -> FileHandle {
        let descriptor = url.withUnsafeFileSystemRepresentation { path in
            path.map { Darwin.open($0, flags | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600) } ?? -1
        }
        guard descriptor >= 0 else { throw CocoaError(.fileReadUnknown) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_uid == getuid(),
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
            close(descriptor)
            throw CocoaError(.fileReadCorruptFile)
        }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }
}
