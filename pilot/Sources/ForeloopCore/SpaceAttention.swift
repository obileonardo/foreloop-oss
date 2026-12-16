import Darwin
import Foundation

/// What an agent in a Space out of sight is waiting on (D-046), in rising urgency. A Space keeps the most urgent of
/// its waits until the person opens it.
public enum SpaceAttention: String, Codable, Sendable, CaseIterable, Comparable {
    /// The agent finished its turn and is waiting for the next prompt.
    case finished
    /// The agent asked the person a question.
    case question
    /// The agent needs the person to approve an action before it goes on.
    case approval

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }

    private var rank: Int {
        switch self {
        case .finished: 0
        case .question: 1
        case .approval: 2
        }
    }

    /// What VoiceOver says, after the Space's name: "Codex needs your approval".
    public var spoken: String {
        switch self {
        case .finished: "finished and is waiting"
        case .question: "asked you a question"
        case .approval: "needs your approval"
        }
    }

    /// The tab's status in a few words, for its value and tooltip.
    public var label: String {
        switch self {
        case .finished: "Finished, waiting"
        case .question: "Asked a question"
        case .approval: "Needs approval"
        }
    }
}

/// One thing an agent reported: an attention state, or that it is working or idle. Working then idle is how
/// Antigravity, which has no turn-end event, says it finished. `prompted` is a prompt sent to Claude, the start of its
/// turn, which Severance's Bins lid shows (#98).
public enum AttentionSignal: String, Codable, Sendable, Equatable {
    case finished, question, approval, working, idle, prompted

    public var attention: SpaceAttention? { SpaceAttention(rawValue: rawValue) }
}

/// Reads each agent's own, documented signals into ``AttentionSignal``s. Every reader keeps only the event's kind and
/// drops the rest of the payload on arrival.
public enum AttentionSignals {
    static let inputLimit = 256 * 1024

    /// A Claude Code hook event (https://code.claude.com/docs/en/hooks): `PermissionRequest` runs the moment Claude
    /// asks for permission; `PreToolUse` for `AskUserQuestion` when it asks a question; `Notification` carries
    /// `notification_type`; `Stop` when it finishes responding, and `StopFailure` instead when an API error ends the
    /// turn. Neither runs when the person interrupts it, so `idle_prompt`, sent once Claude has waited for input a
    /// while, counts as idle: it ends a turn that nothing else ended. A sent prompt arrives through ``drain(_:)``,
    /// never through here, so its text is never read.
    public static func claude(_ data: Data) -> AttentionSignal? {
        guard data.count <= inputLimit, let event = try? JSONDecoder().decode(HookEvent.self, from: data) else {
            return nil
        }
        switch event.name {
        case "PermissionRequest": return .approval
        case "PreToolUse": return event.toolName == "AskUserQuestion" ? .question : nil
        case "Stop", "StopFailure": return .finished
        case "Notification":
            switch event.notificationType {
            case "permission_prompt": return .approval
            case "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input": return .question
            case "idle_prompt": return .idle
            default: return nil
            }
        default: return nil
        }
    }

    /// A Grok hook event (https://docs.x.ai/build/features/hooks): `Stop` when a turn ends, `Notification` when the
    /// agent sends one. The docs don't list a notification's fields, so its words decide, and a notification that
    /// names neither an approval nor the end of a turn counts as a question: the agent wants the person.
    public static func grok(_ data: Data) -> AttentionSignal? {
        guard data.count <= inputLimit, let event = try? JSONDecoder().decode(HookEvent.self, from: data) else {
            return nil
        }
        switch event.name {
        case "Stop": return .finished
        case "Notification":
            let text = [event.notificationType, event.title, event.message].compactMap { $0 }.joined(separator: " ")
            return classify(text) ?? .question
        default: return nil
        }
    }

    /// Antigravity's status-line JSON (https://antigravity.google/docs/cli/statusline): `tool_confirmation_pending` is
    /// true "when a tool confirmation dialog is showing"; `agent_state` is `idle`, `working`, `tool_use`,
    /// `reviewing`, `authenticating`, `initializing` or `error`.
    public static func antigravity(_ data: Data) -> AttentionSignal? {
        guard data.count <= inputLimit, let status = try? JSONDecoder().decode(AntigravityState.self, from: data) else {
            return nil
        }
        if status.confirmationPending == true { return .approval }
        switch status.agentState {
        case "working", "tool_use", "reviewing": return .working
        case "idle": return .idle
        default: return nil
        }
    }

    /// A desktop notification from the Codex TUI, which Foreloop has it send as OSC 9. Its texts, from
    /// `codex-rs/tui/src/chatwidget/notifications.rs`: "Approval requested: …", "Codex wants to edit …" and
    /// "Approval requested by <server>" for approvals; "Plan mode prompt: …" and "Question: …" for questions; anything
    /// else is the finished turn's preview or "Agent turn complete".
    public static func codex(_ body: String) -> AttentionSignal {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("Approval requested") || text.hasPrefix("Codex wants to edit") { return .approval }
        if text.hasPrefix("Plan mode prompt:") || text.hasPrefix("Question:") { return .question }
        return .finished
    }

    /// The state a notification's words name, if any.
    static func classify(_ text: String) -> AttentionSignal? {
        let words = Set(text.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "_" }).flatMap {
            $0.split(separator: "_").map(String.init)
        })
        if !words.isDisjoint(with: ["permission", "approval", "approve", "allow", "confirm", "confirmation"]) {
            return .approval
        }
        if !words.isDisjoint(with: ["question", "elicitation", "answer", "input"]) { return .question }
        if !words.isDisjoint(with: ["idle", "complete", "completed", "finished", "done"]) { return .finished }
        return nil
    }

    private struct HookEvent: Decodable {
        let name: String
        let toolName: String?
        let notificationType: String?
        let title: String?
        let message: String?

        private enum CodingKeys: String, CodingKey {
            case snakeName = "hook_event_name", camelName = "hookEventName"
            case snakeTool = "tool_name", camelTool = "toolName"
            case snakeType = "notification_type", camelType = "notificationType"
            case title, message
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            guard let name = try (fields.decodeIfPresent(String.self, forKey: .snakeName)
                ?? fields.decodeIfPresent(String.self, forKey: .camelName)) else {
                throw DecodingError.keyNotFound(CodingKeys.snakeName, .init(codingPath: [], debugDescription: "No event"))
            }
            self.name = name
            toolName = (try? fields.decodeIfPresent(String.self, forKey: .snakeTool))
                ?? (try? fields.decodeIfPresent(String.self, forKey: .camelTool))
            notificationType = (try? fields.decodeIfPresent(String.self, forKey: .snakeType))
                ?? (try? fields.decodeIfPresent(String.self, forKey: .camelType))
            title = try? fields.decodeIfPresent(String.self, forKey: .title)
            message = try? fields.decodeIfPresent(String.self, forKey: .message)
        }
    }

    private struct AntigravityState: Decodable {
        let agentState: String?
        let confirmationPending: Bool?

        private enum CodingKeys: String, CodingKey {
            case agentState = "agent_state"
            case confirmationPending = "tool_confirmation_pending"
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            agentState = try? fields.decodeIfPresent(String.self, forKey: .agentState)
            confirmationPending = try? fields.decodeIfPresent(Bool.self, forKey: .confirmationPending)
        }
    }
}

/// One agent session's private folder in the temporary directory, where its hook or status-line command leaves one
/// small marker per signal for the app to take, oldest first. The session finds it by the UUID in
/// `FORELOOP_ATTENTION`, which Foreloop sets in the agent's terminal.
public struct AttentionRelay: Equatable, Sendable {
    public static let environmentKey = "FORELOOP_ATTENTION"
    /// The Foreloop executable that receives signals, so a hook file can name it without a path of its own.
    public static let receiverKey = "FORELOOP_ATTENTION_RECEIVER"

    public let id: UUID
    let base: URL

    public init(id: UUID = UUID(), base: URL = .temporaryDirectory) {
        self.id = id
        self.base = base
    }

    public var folder: URL {
        base.appendingPathComponent("Foreloop-Attention-\(id.uuidString)", isDirectory: true)
    }

    public func prepare() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
    }

    /// Leaves a marker named by the time it arrived, so the app reads signals in order.
    public func record(_ signal: AttentionSignal, at date: Date = .now) throws {
        let micros = UInt64(max(0, date.timeIntervalSince1970) * 1_000_000)
        let name = String(format: "%017llu", micros) + "-" + signal.rawValue + "-" + UUID().uuidString.prefix(8)
        try ProjectFileAccess.withRoot(folder) {
            _ = try ProjectFileAccess.create(name, data: Data([1]), in: $0, mode: 0o600)
        }
    }

    /// Takes every marker waiting, oldest first, and removes it. A file that isn't a marker is left alone.
    public func take() -> [AttentionSignal] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        return names.sorted().compactMap { name -> AttentionSignal? in
            let parts = name.split(separator: "-")
            guard parts.count == 3, parts[0].count == 17, parts[0].allSatisfy(\.isNumber),
                  let signal = AttentionSignal(rawValue: String(parts[1])) else { return nil }
            let removed = folder.appendingPathComponent(name).withUnsafeFileSystemRepresentation { path in
                path.map { unlink($0) } ?? -1
            }
            return removed == 0 ? signal : nil
        }
    }

    public func remove() {
        _ = take()
        _ = takeWorkers()
        _ = takeConversations()
        _ = folder.withUnsafeFileSystemRepresentation { path in path.map { rmdir($0) } }
    }

    /// The relay a hook or status-line command was started for: the UUID it was given, else the one in its
    /// environment. Nil outside a Foreloop terminal.
    public static func current(argument: String?, environment: [String: String]) -> AttentionRelay? {
        (argument.flatMap(UUID.init(uuidString:)) ?? environment[environmentKey].flatMap(UUID.init(uuidString:)))
            .map { AttentionRelay(id: $0) }
    }

    /// Reads a hook's standard input to its end and keeps none of it: Claude's prompt hook carries the prompt itself,
    /// which Foreloop never reads. Reading it all lets Claude finish writing however long the prompt is.
    public static func drain(_ handle: FileHandle) {
        var total = 0
        while total < 64 * 1024 * 1024, let chunk = try? handle.read(upToCount: 65_536), !chunk.isEmpty {
            total += chunk.count
        }
    }

    /// Reads a hook's event from standard input, at most 256 KB.
    public static func readInput(_ handle: FileHandle) throws -> Data {
        var data = Data()
        while let chunk = try handle.read(upToCount: min(16_384, AttentionSignals.inputLimit + 1 - data.count)),
              !chunk.isEmpty {
            data.append(chunk)
            guard data.count <= AttentionSignals.inputLimit else { throw CocoaError(.fileReadTooLarge) }
        }
        return data
    }
}

/// The personal hook file Foreloop keeps in `~/.grok/hooks` while attention alerts are on: Grok reads every JSON file
/// there. Its command names no path of Foreloop's: it does nothing unless the terminal it runs in is Foreloop's, which
/// sets `FORELOOP_ATTENTION` and `FORELOOP_ATTENTION_RECEIVER`, and it always exits 0, so it never blocks or fails a
/// Grok session.
public enum GrokAttentionHook {
    public static let fileName = "foreloop-attention.json"

    public static let command = #"[ -n "$FORELOOP_ATTENTION" ] && [ -x "$FORELOOP_ATTENTION_RECEIVER" ] && "$FORELOOP_ATTENTION_RECEIVER" --receive-attention grok; exit 0"#

    public static func contents() throws -> Data {
        let hook: [String: Any] = ["type": "command", "command": command, "timeout": 5]
        let events = ["SessionStart", "Notification", "Stop", "SubagentStart", "SubagentStop"]
        let file: [String: Any] = ["hooks": Dictionary(uniqueKeysWithValues: events.map { ($0, [["hooks": [hook]]]) })]
        return try JSONSerialization.data(withJSONObject: file, options: [.prettyPrinted, .sortedKeys])
    }

    /// Writes the file into `hooks` (normally `~/.grok/hooks`) when Grok's own folder exists, and leaves it as it is
    /// when it already holds the same bytes. Returns whether the file is in place.
    @discardableResult
    public static func install(in hooks: URL) throws -> Bool {
        let grok = hooks.deletingLastPathComponent()
        guard FileManager.default.fileExists(atPath: grok.path) else { return false }
        let url = hooks.appendingPathComponent(fileName)
        let data = try contents()
        if (try? Data(contentsOf: url)) == data { return true }
        try FileManager.default.createDirectory(at: hooks, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        return true
    }

    /// Whether the person has Grok's windows share one background service, with `features.shared_daemon` or
    /// `cli.use_leader` (both off by default). It runs every window's hooks in the environment of the window that
    /// started it, so an event can't be tied to the pane it came from.
    package static func sharesService(beside hooks: URL, environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        if let value = environment["GROK_SHARED_DAEMON"]?.lowercased(), ["1", "true"].contains(value) { return true }
        let config = hooks.deletingLastPathComponent().appendingPathComponent("config.toml")
        guard let text = try? String(contentsOf: config, encoding: .utf8) else { return false }
        return text.split(separator: "\n").contains { line in
            line.prefix { $0 != "#" }.firstMatch(of: /(^|[\s{,.])(shared_daemon|use_leader)\s*=\s*true/) != nil
        }
    }

    /// Removes the file when attention alerts are turned off. Only Foreloop's own file is touched.
    public static func remove(from hooks: URL) {
        let url = hooks.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url),
              String(decoding: data, as: UTF8.self).contains("--receive-attention grok") else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

/// One gate per pane. Status lines report a level, while hooks and OSC report distinct events.
public struct AgentNoticeGate: Sendable {
    private var last: SpaceAttention?
    private var lastAt: TimeInterval = 0

    public init() {}

    public mutating func accept(_ signal: AttentionSignal, level: Bool, visible: Bool,
                                separateFinish: Bool, now: TimeInterval) -> SpaceAttention? {
        guard let wait = signal.attention else {
            if signal == .working || signal == .prompted || level { last = nil }
            return nil
        }
        if wait == last && (level || now - lastAt < 2) { return nil }
        last = wait
        lastAt = now
        guard !visible, !(separateFinish && wait == .finished) else { return nil }
        return wait
    }
}
