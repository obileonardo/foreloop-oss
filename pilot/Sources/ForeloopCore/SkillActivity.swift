import CryptoKit
import Darwin
import Foundation
import SQLite3

/// Claude identifies tool calls by session and tool-use ID. Arguments, tool output,
/// transcripts and the user's prompt never enter this store.
public struct SkillActivityStore: Sendable {
    public let url: URL

    public struct Reading: Equatable, Sendable {
        public let count: Int
        public let lastUsed: Date?
        public let active: Int
        public let lastProject: String?
    }

    public init(url: URL) { self.url = url }

    public func openSession(_ id: UUID, project: String) throws {
        guard let folder = ProjectRegistry.existingFolder(URL(fileURLWithPath: project)),
              SafetyGuards.redactSecrets(in: folder.path) == folder.path else { throw CocoaError(.fileReadNoPermission) }
        try database(create: true) { db in
            try db.execute("""
                INSERT INTO skill_sessions (id, project, closed) VALUES (?, ?, 0)
                """, [.text(id.uuidString), .text(folder.path)])
        }
    }

    public func closeSession(_ id: UUID) throws {
        try database { db in
            try db.execute("UPDATE skill_sessions SET closed = 1 WHERE id = ?", [.text(id.uuidString)])
        }
    }

    public func recordClaude(_ data: Data, session: UUID, at time: Date = .now) throws {
        guard data.count <= ClaudeContext.relayedInputLimit else { throw CocoaError(.fileReadTooLarge) }
        guard let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = event["hook_event_name"] as? String,
              let sessionID = Self.key(event["session_id"]) else { return }
        let key: String
        let skill: String
        let ended: Bool
        switch type {
        case "Stop", "StopFailure", "SessionEnd":
            try database { db in
                try db.execute("""
                    UPDATE skill_calls SET ended = ? WHERE session = ? AND conversation = ? AND ended IS NULL
                    """, [.number(time.timeIntervalSince1970), .text(session.uuidString), .text(sessionID)])
            }
            return
        case "UserPromptExpansion":
            guard event["expansion_type"] as? String == "slash_command",
                  let prompt = Self.key(event["prompt_id"]),
                  let name = Self.identifier(event["command_name"]) else { return }
            key = "prompt/" + prompt
            skill = name
            ended = false
        case "PreToolUse", "PostToolUse", "PostToolUseFailure":
            guard event["tool_name"] as? String == "Skill",
                  let call = Self.key(event["tool_use_id"]),
                  let input = event["tool_input"] as? [String: Any],
                  let name = Self.identifier(input["skill"]) else { return }
            key = "tool/" + call
            skill = name
            ended = type != "PreToolUse"
        default:
            return
        }
        let stamp = time.timeIntervalSince1970
        try database { db in
            // A completion can arrive before the start. A duplicate start must never reopen a finished call.
            try db.execute("""
                INSERT INTO skill_calls (session, conversation, call, skill, began, ended)
                SELECT id, ?, ?, ?, ?, ? FROM skill_sessions WHERE id = ? AND closed = 0
                ON CONFLICT(session, conversation, call) DO UPDATE SET
                    began = min(skill_calls.began, excluded.began),
                    ended = COALESCE(skill_calls.ended, excluded.ended)
                WHERE skill_calls.skill = excluded.skill
                """, [.text(sessionID), .text(key), .text(skill), .number(stamp), ended ? .number(stamp) : .empty,
                      .text(session.uuidString)])
        }
    }

    /// The CLI exposes names, rather than canonical file paths. The UI identifies this scope.
    /// Live sessions come from this Foreloop process so an app crash cannot leave a permanent active badge.
    public func reading(skillNames: Set<String>, liveSessions: Set<UUID>) throws -> Reading {
        let names = Set(skillNames.compactMap { Self.identifier($0) }).sorted()
        let empty = Reading(count: 0, lastUsed: nil, active: 0, lastProject: nil)
        guard !names.isEmpty, FileManager.default.fileExists(atPath: url.path) else { return empty }
        let places = Array(repeating: "?", count: names.count).joined(separator: ",")
        return try database { db in
            let groups = try db.rows("""
                SELECT c.session, s.project, s.closed, COUNT(*), MAX(c.began), SUM(c.ended IS NULL)
                FROM skill_calls c JOIN skill_sessions s ON c.session = s.id
                WHERE c.skill IN (\(places)) GROUP BY c.session
                """, names.map(ChannelStore.Database.Value.text)) { row in
                    (db.string(row, at: 0).flatMap(UUID.init(uuidString:)), db.string(row, at: 1),
                     sqlite3_column_int(row, 2) != 0, Int(sqlite3_column_int64(row, 3)),
                     Date(timeIntervalSince1970: sqlite3_column_double(row, 4)), Int(sqlite3_column_int64(row, 5)))
                }
            let latest = groups.max { $0.4 < $1.4 }
            let active = groups.reduce(0) { count, group in
                count + ((group.0.map(liveSessions.contains) == true && !group.2) ? group.5 : 0)
            }
            return Reading(count: groups.reduce(0) { $0 + $1.3 }, lastUsed: latest?.4, active: active,
                           lastProject: latest?.1)
        }
    }

    private static func identifier(_ raw: Any?) -> String? {
        guard let name = raw as? String, name.utf8.count <= 200,
              name.range(of: #"^[A-Za-z0-9][A-Za-z0-9._:/-]*\z"#, options: .regularExpression) != nil,
              SafetyGuards.redactSecrets(in: name) == name else { return nil }
        return name
    }

    private static func key(_ raw: Any?) -> String? {
        guard let value = raw as? String, !value.isEmpty, value.utf8.count <= 256 else { return nil }
        return SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func database<T>(create: Bool = false, _ body: (ChannelStore.Database) throws -> T) throws -> T {
        guard url.isFileURL, url.lastPathComponent == "SkillActivity.sqlite",
              !SafetyGuards.isExcludedPath(url.resolvingSymlinksInPath().path) else { throw CocoaError(.fileReadNoPermission) }
        let parent = url.deletingLastPathComponent()
        if create { try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true) }
        guard let root = ProjectRegistry.existingFolder(parent), let location = realpath(root.path, nil) else {
            throw CocoaError(.fileReadNoPermission)
        }
        defer { free(location) }
        let path = URL(fileURLWithPath: String(cString: location), isDirectory: true).appendingPathComponent(url.lastPathComponent).path
        if create {
            let fd = Darwin.open(path, O_CREAT | O_EXCL | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
            if fd >= 0 { Darwin.close(fd) } else if errno != EEXIST { throw CocoaError(.fileWriteNoPermission) }
        }
        var info = stat()
        guard lstat(path, &info) == 0, info.st_uid == getuid(), ProjectFileAccess.isRegularFile(info),
              info.st_nlink == 1, info.st_mode & 0o077 == 0 else { throw CocoaError(.fileReadNoPermission) }
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        guard sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOFOLLOW, nil) == SQLITE_OK,
              let handle else { throw CocoaError(.fileReadUnknown) }
        sqlite3_busy_timeout(handle, 1_500)
        let db = ChannelStore.Database(handle: handle)
        if create {
            try db.execute("CREATE TABLE IF NOT EXISTS skill_sessions (id TEXT PRIMARY KEY, project TEXT NOT NULL, closed INTEGER NOT NULL)")
            try db.execute("""
                CREATE TABLE IF NOT EXISTS skill_calls (session TEXT NOT NULL, conversation TEXT NOT NULL,
                    call TEXT NOT NULL, skill TEXT NOT NULL, began REAL NOT NULL, ended REAL,
                    PRIMARY KEY(session, conversation, call))
                """)
            try db.execute("CREATE INDEX IF NOT EXISTS skill_calls_name ON skill_calls(skill)")
        }
        return try body(db)
    }
}
