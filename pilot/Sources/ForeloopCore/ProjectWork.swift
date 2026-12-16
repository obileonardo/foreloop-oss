import Foundation
import SQLite3

/// A provider finishing a turn is evidence for review. Only a human or the
/// original Channel ticket decides whether the requested work is complete.
package struct ProjectTask: Sendable, Equatable, Identifiable {
    package enum State: String, CaseIterable, Sendable {
        case pending = "To do"
        case working = "In progress"
        case review = "Needs review"
        case done = "Done"
    }
    package let id: UUID
    package let title: String
    package let provider: String
    package let state: State
    package let date: Date
    package let turn: UUID?
    package let version: UUID?
}

/// Parse only the visible, marked input of a supported agent. No key logging,
/// observing the clipboard, prompt history, arbitrary Shell input or hidden fields.
package enum ProjectPrompt {
    package static func visible(_ rows: [String], agent: String) -> String? {
        let markers: [String]
        switch agent {
        case "codex": markers = ["› ", "❯ "]
        case "claude": markers = ["❯ ", "› "]
        case "grok", "antigravity", "gemini": markers = ["❯ ", "› ", "> "]
        default: return nil
        }
        // A newly launched pane can have dozens of blank rows below the input.
        // Bound the search from the last occupied row, still stopping on an empty marker.
        guard let last = rows.lastIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return nil }
        let bottom = Array(rows[...last].suffix(20))
        for i in bottom.indices.reversed() {
            let line = bottom[i].trimmingCharacters(in: .whitespaces)
            guard let marker = markers.first(where: { line.hasPrefix($0) }) else {
                // An empty prompt must never pick up a previous submitted turn.
                if markers.contains(where: { line == String($0.dropLast()) }) { return nil }
                continue
            }
            var parts = [String(line.dropFirst(marker.count))]
            for line in bottom.dropFirst(i + 1) {
                let text = line.trimmingCharacters(in: .whitespaces)
                guard !text.isEmpty, line.hasPrefix("  "),
                      text.range(of: #"^(?:[-]{3,}|[─━═│╰└⏵⎿✻])"#, options: .regularExpression) == nil,
                      !text.contains(" · "), !text.contains("for shortcuts") else { break }
                parts.append(text)
            }
            return safeTitle(parts.joined(separator: " "))
        }
        return nil
    }

    /// A numbered choice in an agent's own menu is an answer, not a request.
    package static func isChoice(_ visible: String) -> Bool {
        visible.range(of: #"^\d{1,2}[.)]\s"#, options: .regularExpression) != nil
    }

    package static func safeTitle(_ raw: String) -> String? {
        let text = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty, text.utf8.count <= 6000, !text.hasPrefix("/"), !text.hasPrefix("!"),
              !text.hasPrefix(">"), !text.lowercased().hasPrefix("[pasted"),
              !text.hasPrefix("Ask Codex to "), !text.hasPrefix("Try \""),
              !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              SafetyGuards.redactSecrets(in: text) == text,
              text.range(of: #"(?i)(password|passphrase|passcode|one[- ]time code|recovery code|api[_ -]?key|authorization:|access[_ -]?token|secret\s*[:=]|-----BEGIN|[a-z0-9_./+=-]{45,}|://[^\s]+:[^\s]+@)"#,
                         options: .regularExpression) == nil else { return nil }
        return text
    }

    /// On Macs without an available model, use sentence boundaries for direct
    /// instructions. Leave questions and narrative context attached to the request.
    package static func instructions(_ original: String) -> [String] {
        var parts: [String] = []
        original.enumerateSubstrings(in: original.startIndex..<original.endIndex, options: .bySentences) {
            text, _, _, _ in
            if let text { parts.append(text) }
        }
        guard parts.allSatisfy({ $0.range(of: #"(?i)^\s*(?:please\s+)?(add|build|change|check|create|fix|implement|make|move|review|run|show|test|update|verify|write)\b"#,
                                          options: .regularExpression) != nil }) else { return [original] }
        return partition(original, proposal: parts)
    }

    /// Model output can only partition existing text. Reject paraphrases, omissions,
    /// duplication, injected instructions and rearrangements without losing the request.
    package static func partition(_ original: String, proposal: [String]) -> [String] {
        let phrases = proposal.compactMap(safeTitle)
        guard (2...12).contains(phrases.count), phrases.count == proposal.count,
              phrases.joined(separator: " ") == original else { return [original] }
        return phrases
    }
}

extension ChannelStore {
    private func withProjectTasks<T>(_ project: RegisteredProject, _ body: (Database) throws -> T) throws -> T {
        guard project.path != "/", project.path != NSHomeDirectory(),
              !SafetyGuards.isExcludedPath(project.path) else { throw StoreError.unavailable }
        return try withDatabase { db in
            try db.execute("""
                CREATE TABLE IF NOT EXISTS project_tasks (
                    id TEXT PRIMARY KEY, project TEXT NOT NULL, title TEXT NOT NULL,
                    provider TEXT NOT NULL, turn TEXT, version TEXT, state TEXT NOT NULL,
                    created REAL NOT NULL, UNIQUE(project,turn,title))
                """)
            try db.execute("CREATE INDEX IF NOT EXISTS project_tasks_folder ON project_tasks(project,created)")
            return try body(db)
        }
    }

    package func recordTasks(_ titles: [String], in project: RegisteredProject, provider: String = "",
                             turn: UUID? = nil, version: UUID? = nil, state: ProjectTask.State = .pending) throws {
        let checked = titles.compactMap(ProjectPrompt.safeTitle)
        guard checked.count == titles.count, (1...12).contains(checked.count),
              provider.isEmpty || ProjectPrompt.safeTitle(provider) == provider else { throw StoreError.invalidTask }
        try withProjectTasks(project) { db in
            try db.transaction {
                for title in checked {
                    try db.execute("""
                        INSERT OR IGNORE INTO project_tasks (id, project, title, provider, turn, version, state, created)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                        """, [.text(UUID().uuidString), .text(project.path), .text(title), .text(provider),
                              turn.map { .text($0.uuidString) } ?? .empty, version.map { .text($0.uuidString) } ?? .empty,
                              .text(state.rawValue), .number(Date.now.timeIntervalSince1970)])
                }
            }
        }
    }

    package func projectTasks(in project: RegisteredProject) throws -> [ProjectTask] {
        try withProjectTasks(project) { db in
            try db.rows("""
                SELECT id,title,provider,state,created,turn,version FROM project_tasks
                WHERE project=? ORDER BY created DESC, rowid DESC
                """, [.text(project.path)]) { row in
                guard let id = db.string(row, at: 0).flatMap(UUID.init(uuidString:)),
                      let title = db.string(row, at: 1), let provider = db.string(row, at: 2),
                      let state = db.string(row, at: 3).flatMap(ProjectTask.State.init(rawValue:)) else { throw StoreError.unavailable }
                return ProjectTask(id: id, title: title, provider: provider, state: state,
                                   date: Date(timeIntervalSince1970: sqlite3_column_double(row, 4)),
                                   turn: db.string(row, at: 5).flatMap(UUID.init(uuidString:)),
                                   version: db.string(row, at: 6).flatMap(UUID.init(uuidString:)))
            }
        }
    }

    /// Save the original immediately. A late local result must never replace an edit,
    /// undo a deletion or change a task the person has already resolved.
    package func splitTurn(_ id: UUID, in project: RegisteredProject, original: String, proposal: [String]) throws {
        let parts = ProjectPrompt.partition(original, proposal: proposal)
        guard parts.count > 1, Set(parts).count == parts.count else { return }
        try withProjectTasks(project) { db in
            try db.transaction {
                let scope: [Database.Value] = [.text(project.path), .text(id.uuidString), .text(original)]
                for title in parts.dropLast().reversed() {
                    try db.execute("""
                        INSERT INTO project_tasks (id, project, title, provider, turn, version, state, created)
                        SELECT ?, project, ?, provider, turn, version, state, created FROM project_tasks
                        WHERE project=? AND turn=? AND title=? AND state IN ('In progress','Needs review')
                        """, [.text(UUID().uuidString), .text(title)] + scope)
                }
                try db.execute("""
                    UPDATE project_tasks SET title=? WHERE project=? AND turn=? AND title=?
                    AND state IN ('In progress','Needs review')
                    """, [.text(parts[parts.count - 1])] + scope)
            }
        }
    }

    /// A restore point can be ready a moment after its request is recorded.
    package func link(_ version: UUID, toTurn id: UUID, in project: RegisteredProject) throws {
        try withProjectTasks(project) { db in
            try db.execute("UPDATE project_tasks SET version=? WHERE project=? AND turn=? AND version IS NULL",
                           [.text(version.uuidString), .text(project.path), .text(id.uuidString)])
        }
    }

    package func finishTurn(_ id: UUID, in project: RegisteredProject) throws {
        try withProjectTasks(project) { db in
            try db.execute("UPDATE project_tasks SET state=? WHERE project=? AND turn=? AND state=?",
                           [.text(ProjectTask.State.review.rawValue), .text(project.path), .text(id.uuidString),
                            .text(ProjectTask.State.working.rawValue)])
        }
    }

    package func revise(_ task: ProjectTask, in project: RegisteredProject, title: String, state: ProjectTask.State) throws {
        guard let title = ProjectPrompt.safeTitle(title) else { throw StoreError.invalidTask }
        try withProjectTasks(project) { db in
            try db.execute("UPDATE project_tasks SET title=?,state=? WHERE project=? AND id=? AND state=? AND title=?",
                           [.text(title), .text(state.rawValue), .text(project.path), .text(task.id.uuidString),
                            .text(task.state.rawValue), .text(task.title)])
            guard sqlite3_changes(db.handle) == 1 else { throw StoreError.unavailable }
        }
    }

    package func removeTask(_ task: ProjectTask, in project: RegisteredProject) throws {
        try withProjectTasks(project) { db in
            try db.execute("DELETE FROM project_tasks WHERE project=? AND id=? AND state=? AND title=?",
                           [.text(project.path), .text(task.id.uuidString), .text(task.state.rawValue), .text(task.title)])
            guard sqlite3_changes(db.handle) == 1 else { throw StoreError.unavailable }
        }
    }
}
