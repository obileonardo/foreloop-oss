import Darwin
import Foundation
import SQLite3

/// Only the human Channel composer calls this parser. Attachments and agent replies are always displayed as text.
public struct ChannelCommand: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case shell = "Shell command"
        case prompt = "Agent prompt"
        case computer = "Computer use"
    }

    public enum InputError: LocalizedError {
        case missingText, shellPermission, computerMember, invalidTarget, stale, alreadyReviewed
        public var errorDescription: String? {
            switch self {
            case .missingText: "Enter the command or task after its prefix."
            case .shellPermission: "Choose a member with Shell permission and an assigned worktree."
            case .computerMember: "Choose one active Claude member with Computer Use permission using /use @member followed by the task."
            case .invalidTarget: "This member’s interactive platform is unavailable."
            case .stale: "The Channel, member or working folder changed. Review the command again."
            case .alreadyReviewed: "This command already has an approval receipt."
            }
        }
    }

    public let kind: Kind
    public let text: String
    public let agent: AgentProfile?

    /// Ordinary task posts and posts assigning multiple agents retain their existing ticket/inbox behavior.
    public static func parse(_ input: String, members: [AgentProfile]) throws -> Self? {
        let body = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, body.utf8.count <= 24_576, SafetyGuards.redactSecrets(in: body) == body,
              !body.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) && $0 != "\n" && $0 != "\t" })
        else { throw ChannelStore.StoreError.invalidTask }
        let active = members.filter { $0.archivedAt == nil }
        func popHandle(_ text: inout String) throws -> AgentProfile? {
            guard text.hasPrefix("@") else { return nil }
            let token = text.prefix(while: { !$0.isWhitespace })
            let name = token.dropFirst().lowercased()
            let hits = active.filter { ChannelStore.handle($0).lowercased() == name }
            guard hits.count == 1 else { throw ChannelStore.StoreError.unknownAgent(String(token)) }
            text = String(text.dropFirst(token.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            return hits[0]
        }
        var text = body
        let target = try popHandle(&text)
        let kind: Kind
        var agent = target
        if text.first == "!" {
            kind = .shell
            text.removeFirst()
            guard target?.permissions.shell != false else { throw InputError.shellPermission }
        } else if text == "/use" || (text.hasPrefix("/use") && text.dropFirst(4).first?.isWhitespace == true) {
            kind = .computer
            text = String(text.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            if agent == nil { agent = try popHandle(&text) }
            let eligible = active.filter { $0.platformID == "claude" && $0.permissions.computerUse }
            if agent == nil && eligible.count == 1 { agent = eligible[0] }
            guard let agent, eligible.contains(agent) else { throw InputError.computerMember }
        } else if target != nil {
            // Existing composite assignments still go to the board.
            if text.range(of: #"(?<![\p{L}\p{N}._/])@[\p{L}\p{N}_-]+"#, options: .regularExpression) != nil { return nil }
            kind = .prompt
        } else { return nil }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw InputError.missingText }
        return Self(kind: kind, text: text, agent: agent)
    }
}

extension ChannelStore {
    public struct CommandReceipt: Identifiable, Sendable {
        public let id: UUID
        public let agentID: UUID?
        public let kind: ChannelCommand.Kind
        public let text: String
        public let status: String
        public let output: String
        public let directory: String
    }

    func createCommandTable(_ db: Database) throws {
        try db.execute("""
            CREATE TABLE IF NOT EXISTS channel_commands (
                id TEXT PRIMARY KEY, channel TEXT NOT NULL REFERENCES channels(id), agent TEXT, at REAL NOT NULL,
                kind TEXT NOT NULL, body TEXT NOT NULL, directory TEXT NOT NULL, status TEXT NOT NULL, output TEXT NOT NULL)
            """)
        try db.execute("""
            CREATE TABLE IF NOT EXISTS channel_command_hosts (
                command TEXT PRIMARY KEY REFERENCES channel_commands(id), pid INTEGER NOT NULL, started TEXT NOT NULL)
            """)
        try db.execute("CREATE INDEX IF NOT EXISTS channel_commands_channel ON channel_commands(channel,at)")
    }

    public func recordCommand(_ id: UUID, command: ChannelCommand, directory: String, in channel: Channel) throws {
        guard let host = ChannelProcessIdentity.read(getpid()) else { throw StoreError.unavailable }
        try withDatabase { db in
            try db.transaction {
                var scope = channel.projectPath
                if let agent = command.agent {
                    let joined = try db.rows("SELECT 1 FROM channel_members WHERE channel=? AND agent=?",
                                             [.text(channel.id.uuidString), .text(agent.id.uuidString)]) { _ in true }
                    guard !joined.isEmpty else { throw ChannelCommand.InputError.stale }
                    let tree = try db.rows("SELECT path FROM channel_worktrees WHERE channel=? AND agent=?",
                                           [.text(channel.id.uuidString), .text(agent.id.uuidString)]) { db.string($0, at: 0) }.first ?? nil
                    if let tree { scope = tree }
                    else if command.kind == .shell { throw ChannelCommand.InputError.shellPermission }
                }
                guard scope == directory,
                      try db.rows("SELECT 1 FROM channels WHERE id=? AND project=?", [.text(channel.id.uuidString), .text(channel.projectPath)],
                                  read: { _ in true }).first == true else { throw ChannelCommand.InputError.stale }
                try db.execute("""
                    INSERT OR IGNORE INTO channel_commands(id,channel,agent,at,kind,body,directory,status,output)
                    VALUES(?,?,?,?,?,?,?,'Approved, result pending','')
                    """, [.text(id.uuidString), .text(channel.id.uuidString), command.agent.map { .text($0.id.uuidString) } ?? .empty,
                          .number(Date.now.timeIntervalSince1970), .text(command.kind.rawValue), .text(command.text), .text(directory)])
                guard sqlite3_changes(db.handle) == 1 else { throw ChannelCommand.InputError.alreadyReviewed }
                try db.execute("INSERT INTO channel_command_hosts(command,pid,started) VALUES(?,?,?)",
                               [.text(id.uuidString), .integer(Int(host.pid)), .text(host.start)])
            }
        }
    }

    public func finishCommand(_ id: UUID, in channel: Channel, status: String, output: String = "") throws {
        let safe = CommandOutputParser.plainText(output)
        try withDatabase { db in
            try db.execute("UPDATE channel_commands SET status=?,output=? WHERE id=? AND channel=? AND status='Approved, result pending'",
                           [.text(status), .text(safe), .text(id.uuidString), .text(channel.id.uuidString)])
            guard sqlite3_changes(db.handle) == 1 else { throw ChannelCommand.InputError.stale }
        }
    }

    public func commands(in channel: Channel) throws -> [CommandReceipt] {
        try withDatabase { db in
            try db.rows("""
                SELECT c.id,c.agent,c.kind,c.body,c.directory,c.status,c.output,h.pid,h.started FROM channel_commands c
                LEFT JOIN channel_command_hosts h ON h.command=c.id WHERE c.channel=? ORDER BY c.at DESC,c.rowid DESC
                """, [.text(channel.id.uuidString)]) { row in
                guard let id = db.string(row, at: 0).flatMap(UUID.init(uuidString:)),
                      let kind = db.string(row, at: 2).flatMap(ChannelCommand.Kind.init(rawValue:)),
                      let body = db.string(row, at: 3), let directory = db.string(row, at: 4),
                      let status = db.string(row, at: 5), let output = db.string(row, at: 6) else { throw StoreError.unavailable }
                let owner = db.string(row, at: 8).map { ChannelProcessIdentity(pid: sqlite3_column_int(row, 7), start: $0) }
                let visible = status == "Approved, result pending" && (owner == nil || owner?.liveness == .gone)
                    ? "Result unconfirmed" : status
                return CommandReceipt(id: id, agentID: db.string(row, at: 1).flatMap(UUID.init(uuidString:)), kind: kind,
                                      text: body, status: visible, output: output, directory: directory)
            }
        }
    }
}
