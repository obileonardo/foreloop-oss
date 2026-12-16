import Darwin
import Foundation

/// A conversation, by the ID its agent gave it. The ID goes into a command line, so only a UUID counts as one, both
/// when an agent reports it and when a saved file is read. Printing the value never shows the ID.
public struct ConversationID: Hashable, Sendable, Encodable, CustomStringConvertible {
    private let uuid: UUID

    public init?(_ text: String?) {
        guard let text, text.utf8.count == 36, let uuid = UUID(uuidString: text) else { return nil }
        self.uuid = uuid
    }

    /// The form every agent here prints and saves.
    public var argument: String { uuid.uuidString.lowercased() }
    public var description: String { "a conversation ID" }

    public func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(argument)
    }
}

/// What an agent says about the conversation in its terminal, in a hook event or a status line. Nothing else in the
/// payload is kept.
package struct ConversationReport: Equatable, Sendable {
    package let agent: String
    /// Nil when the agent has no conversation yet, or gave an ID that is not a UUID.
    package let id: ConversationID?
    /// Nothing has been said in it, so there is nothing to reopen.
    package let isEmpty: Bool

    package init(agent: String, id: ConversationID?, isEmpty: Bool) {
        (self.agent, self.id, self.isEmpty) = (agent, id, isEmpty)
    }

    /// Claude Code (https://code.claude.com/docs/en/hooks): every event has a `session_id`. `SessionStart` runs for a
    /// new, resumed, cleared, compacted or forked one, and its `source` says which. A subagent's events carry an
    /// `agent_id` and are left out.
    package static func claude(_ data: Data) -> Self? {
        guard let event = HookEvent(data), event.agentID == nil else { return nil }
        let isNew = event.name == "SessionStart" && ["startup", "clear"].contains(event.source)
        return Self(agent: "claude", id: ConversationID(event.sessionID), isEmpty: isNew)
    }

    /// Grok (its own guide, `10-hooks.md`): every event has a `sessionId`. `SessionStart` runs when a session starts or
    /// is reopened, never for a subagent's, and `/new` and `/clear` begin a new session. Events from inside a subagent
    /// name its `subagentType`. The guide doesn't say how to tell a new session from a reopened one.
    package static func grok(_ data: Data) -> Self? {
        guard let event = HookEvent(data), event.agentID == nil, !event.name.hasPrefix("Subagent") else { return nil }
        return Self(agent: "grok", id: ConversationID(event.sessionID), isEmpty: false)
    }

    /// Antigravity (https://antigravity.google/docs/cli/statusline): `conversation_id` is the "ID of the active
    /// conversation (empty before the first one starts)".
    package static func antigravity(_ data: Data) -> Self? {
        guard data.count <= AttentionSignals.inputLimit,
              let status = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = status["conversation_id"] as? String else { return nil }
        return Self(agent: "antigravity", id: ConversationID(id), isEmpty: id.isEmpty)
    }

    private struct HookEvent {
        let name: String
        let sessionID: String?
        let agentID: String?
        let source: String?

        init?(_ data: Data) {
            guard data.count <= AttentionSignals.inputLimit,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let name = (json["hook_event_name"] ?? json["hookEventName"]) as? String else { return nil }
            self.name = name
            sessionID = (json["session_id"] ?? json["sessionId"]) as? String
            agentID = (json["agent_id"] ?? json["agentId"] ?? json["subagentId"] ?? json["subagentType"]) as? String
            source = json["source"] as? String
        }
    }
}

extension AttentionRelay {
    /// The ID travels in the marker's name, checked again when it is taken, so the app never opens a file an agent's
    /// process could have put there.
    package func recordConversation(_ report: ConversationReport, at date: Date = .now) throws {
        let micros = UInt64(max(0, date.timeIntervalSince1970) * 1_000_000)
        let marker = ["conversation", String(format: "%017llu", micros), report.agent, report.isEmpty ? "empty" : "open",
                      report.id?.argument ?? "none", String(UUID().uuidString.prefix(8))].joined(separator: ".")
        try ProjectFileAccess.withRoot(folder) {
            _ = try ProjectFileAccess.create(marker, data: Data(), in: $0, mode: 0o600)
        }
    }

    package func takeConversations() -> [ConversationReport] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        return names.filter { $0.hasPrefix("conversation.") }.sorted().compactMap { name in
            let parts = name.components(separatedBy: ".")
            let removed = folder.appendingPathComponent(name).withUnsafeFileSystemRepresentation { path in
                path.map { unlink($0) } ?? -1
            }
            guard removed == 0, parts.count == 6 else { return nil }
            return ConversationReport(agent: parts[2], id: ConversationID(parts[4]), isEmpty: parts[3] == "empty")
        }
    }
}

/// The conversation in one agent pane, as far as its agent has said.
package struct PaneConversation: Equatable, Sendable {
    private enum State: Equatable {
        case unknown
        /// New, with nothing said in it.
        case empty(ConversationID?)
        case open(ConversationID)
    }

    private var state = State.unknown
    private var askedToReopen: Date?

    package init() {}

    package init(reopening id: ConversationID, at date: Date = .now) {
        state = .open(id)
        askedToReopen = date
    }

    package mutating func apply(_ report: ConversationReport) {
        // A status line can come before the agent has loaded the conversation it was asked for.
        if askedToReopen != nil, report.id == nil, report.isEmpty { return }
        askedToReopen = nil
        state = report.isEmpty ? .empty(report.id) : report.id.map(State.open) ?? .unknown
    }

    /// The person sent a prompt, so the conversation is worth reopening from now on.
    package mutating func prompted() {
        if case .empty(let id?) = state { state = .open(id) }
    }

    package var id: ConversationID? {
        if case .open(let id) = state { id } else { nil }
    }

    /// The pane shows a conversation with nothing in it, so the latest one in its folder is another one.
    package var isEmpty: Bool {
        if case .empty = state { true } else { false }
    }

    /// The agent ended soon after it was asked for a conversation, without ever opening one.
    package func failedToReopen(at date: Date = .now) -> Bool {
        askedToReopen.map { date.timeIntervalSince($0) < 30 } ?? false
    }
}
