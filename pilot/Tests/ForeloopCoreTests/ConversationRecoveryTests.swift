import Foundation
import Testing
@testable import ForeloopCore

private let first = "0199b1c2-1111-7aaa-8bbb-000000000001"
private let second = "0199b1c2-2222-7aaa-8bbb-000000000002"

/// Reads sessions as a saved file gives them. Each entry's `conversation` is written as it stands.
private func recovery(_ entries: [(space: String, folder: String, conversation: String?)], mayContinue: Bool = true) throws -> QuitRecovery? {
    let file = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let sessions = entries.map { entry in
        let conversation = entry.conversation.map { #","conversation":"# + $0 } ?? ""
        return #"{"id":"\#(UUID())","spaceID":"\#(entry.space)","name":"\#(entry.space)","directory":"\#(entry.folder)","mayContinue":\#(mayContinue)\#(conversation)}"#
    }
    try #"{"revision":1,"sessions":[\#(sessions.joined(separator: ","))]}"#.write(to: file, atomically: true, encoding: .utf8)
    return try QuitRecovery.read(from: file)
}

private func arguments(_ entries: (space: String, folder: String, conversation: String?)..., mayContinue: Bool = true) throws -> [[String]] {
    try #require(try recovery(entries, mayContinue: mayContinue)).sessions.map(\.continuationArguments)
}

@Test func twoPanesInOneFolderEachReopenTheirOwnConversation() throws {
    #expect(try arguments(("claude", "/tmp", "\"\(first)\""), ("claude", "/tmp", "\"\(second)\""), mayContinue: false)
        == [["--resume", first], ["--resume", second]])
    #expect(try arguments(("antigravity", "/tmp", "\"\(first)\""), ("grok", "/tmp", "\"\(second)\""))
        == [["--conversation", first], ["--resume", second]])
    // Alone in its folder too: the latest conversation there can be one started outside Foreloop.
    #expect(try arguments(("claude", "/tmp", "\"\(first)\"")) == [["--resume", first]])
}

@Test func oneConversationIsNeverReopenedTwice() throws {
    let upper = first.uppercased()
    #expect(try arguments(("claude", "/tmp", "\"\(first)\""), ("claude", "/usr", "\"\(upper)\"")) == [["--resume", first], []])
    // The second stays fresh when the first has already opened and only it is left to retry.
    let record = try #require(try recovery([("claude", "/tmp", "\"\(first)\""), ("claude", "/usr", "\"\(first)\"")]))
    #expect(record.retaining([record.sessions[1].id]).sessions.map(\.continuationArguments) == [[]])
}

@Test(arguments: [#""--dangerously-skip-permissions""#, #""latest""#, #""""#, #""\#(first) --model x""#, #""-\#(first)""#,
                  #""{\#(first)}""#, "7", "null", #"["\#(first)"]"#, #"{"id":"\#(first)"}"#])
func anythingButAUUIDCountsAsNoConversation(_ saved: String) throws {
    // The entry beside it is untouched, and the pane itself follows the rule for one with no ID.
    #expect(try arguments(("claude", "/tmp", saved), ("claude", "/usr", "\"\(second)\"")) == [["--continue"], ["--resume", second]])
    #expect(try arguments(("claude", "/tmp", saved), ("claude", "/tmp", nil)) == [[], []])
    #expect(try arguments(("antigravity", "/tmp", saved)) == [[]])
}

@Test func panesWithoutAConversationKeepTheirRule() throws {
    #expect(try arguments(("codex", "/tmp", nil), ("gemini", "/tmp", nil), ("claude", "/tmp", nil), ("antigravity", "/tmp", nil))
        == [["resume", "--last"], ["--resume", "latest"], ["--continue"], []])
    #expect(try arguments(("claude", "/tmp", nil), ("claude", "/tmp", nil)) == [[], []])
    // Beside a pane that knows its conversation, the latest one in the folder could be that pane's.
    #expect(try arguments(("claude", "/tmp", "\"\(first)\""), ("claude", "/tmp", nil)) == [["--resume", first], []])
    // Codex, Gemini and Vibe take no ID yet.
    #expect(try arguments(("codex", "/tmp", "\"\(first)\"")) == [["resume", "--last"]])
}

private func claude(_ event: String, _ id: String, _ more: String = "") -> ConversationReport? {
    ConversationReport.claude(Data(#"{"hook_event_name":"\#(event)","session_id":"\#(id)"\#(more)}"#.utf8))
}

@Test func clearingOrStartingAConversationReplacesTheOldOne() throws {
    let start = #","source":"startup""#, clear = #","source":"clear""#, resume = #","source":"resume""#
    var pane = PaneConversation()
    #expect(pane.id == nil && !pane.isEmpty)
    // A new conversation has nothing to reopen until the person says something.
    pane.apply(try #require(claude("SessionStart", first, start)))
    #expect(pane.id == nil && pane.isEmpty)
    pane.prompted()
    #expect(pane.id == ConversationID(first) && !pane.isEmpty)
    pane.apply(try #require(claude("SessionStart", second, clear)))
    #expect(pane.id == nil && pane.isEmpty)
    pane.apply(try #require(claude("Stop", second)))
    #expect(pane.id == ConversationID(second))
    pane.apply(try #require(claude("SessionStart", first, resume)))
    #expect(pane.id == ConversationID(first))
    // A new one whose ID can't be used leaves no ID, and never the old one.
    pane.apply(try #require(claude("SessionStart", "--model", resume)))
    #expect(pane.id == nil && !pane.isEmpty)
}

@Test func agentsReportOnlyTheirOwnConversation() throws {
    #expect(claude("Stop", first, #","agent_id":"a1""#) == nil)
    #expect(claude("Stop", "--dangerously-skip-permissions")?.id == nil)
    func grok(_ json: String) -> ConversationReport? { ConversationReport.grok(Data(json.utf8)) }
    let start = grok(#"{"hookEventName":"session_start","hook_event_name":"SessionStart","sessionId":"\#(first)"}"#)
    #expect(start == ConversationReport(agent: "grok", id: ConversationID(first), isEmpty: false))
    #expect(grok(#"{"hook_event_name":"Stop","sessionId":"\#(first)","subagentType":"explore"}"#) == nil)
    #expect(grok(#"{"hook_event_name":"SubagentStart","sessionId":"\#(first)"}"#) == nil)
    func antigravity(_ json: String) -> ConversationReport? { ConversationReport.antigravity(Data(json.utf8)) }
    #expect(antigravity(#"{"conversation_id":"\#(first)","email":"person@example.com"}"#)?.id == ConversationID(first))
    #expect(antigravity(#"{"conversation_id":""}"#) == ConversationReport(agent: "antigravity", id: nil, isEmpty: true))
    #expect(antigravity(#"{"conversation_id":"-c"}"#) == ConversationReport(agent: "antigravity", id: nil, isEmpty: false))
    #expect(antigravity("{}") == nil)
    for broken in ["", "[]", String(repeating: " ", count: AttentionSignals.inputLimit + 1)] {
        #expect(ConversationReport.claude(Data(broken.utf8)) == nil && antigravity(broken) == nil)
    }
}

@Test func aReopenedConversationCountsAsMissingOnlyBeforeItsAgentOpensOne() throws {
    let now = Date()
    let id = try #require(ConversationID(first))
    var pane = PaneConversation(reopening: id, at: now)
    #expect(pane.id == id && pane.failedToReopen(at: now + 2))
    // Antigravity's status line is empty while it loads.
    pane.apply(.init(agent: "antigravity", id: nil, isEmpty: true))
    #expect(pane.id == id && pane.failedToReopen(at: now + 2))
    #expect(!pane.failedToReopen(at: now + 60))
    pane.apply(.init(agent: "antigravity", id: id, isEmpty: false))
    #expect(pane.id == id && !pane.failedToReopen(at: now + 3))
    pane.apply(.init(agent: "antigravity", id: nil, isEmpty: true))
    #expect(pane.id == nil && pane.isEmpty)
}

@Test func conversationMarkersArriveInOrderAndAreCheckedAgain() throws {
    let base = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: base) }
    let relay = AttentionRelay(base: base)
    try relay.prepare()
    let reports = [ConversationReport(agent: "claude", id: ConversationID(second), isEmpty: true),
                   ConversationReport(agent: "grok", id: nil, isEmpty: false),
                   ConversationReport(agent: "claude", id: ConversationID(first), isEmpty: false)]
    for (index, report) in reports.enumerated() { try relay.recordConversation(report, at: Date(timeIntervalSince1970: 100 + Double(index))) }
    try relay.record(.finished)
    let forged = "conversation.00000000999999999.claude.open.--dangerously-skip-permissions.AAAAAAAA"
    try Data().write(to: relay.folder.appendingPathComponent(forged))
    #expect(relay.takeConversations() == reports + [ConversationReport(agent: "claude", id: nil, isEmpty: false)])
    #expect(relay.takeConversations().isEmpty && relay.take() == [.finished])
    try relay.recordConversation(reports[0])
    relay.remove()
    #expect(!FileManager.default.fileExists(atPath: relay.folder.path))
}

@Test func recoveryFilesWithConversationsOpenInTheVersionBefore() throws {
    // The shape Foreloop 0.1.9 reads.
    struct Previous: Decodable {
        struct Session: Decodable {
            let id: UUID, spaceID: String, name: String, directory: String, mayContinue: Bool
            let interrupted: Bool?
        }
        let revision: Int
        let sessions: [Session]
        let layouts: [String: RecoveryLayout]?
    }
    let file = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let ids = [UUID(), UUID(), UUID()]
    let live = [QuitRecovery.Session(id: ids[0], spaceID: "claude", name: "Claude", directory: "/tmp", conversation: ConversationID(first)),
                .init(id: ids[1], spaceID: "claude", name: "Claude", directory: "/tmp", conversation: ConversationID(second)),
                .init(id: ids[2], spaceID: "claude", name: "Claude", directory: "/usr", startsFresh: true)]
    let record = QuitRecovery(sessions: []).checkpoint(live, layouts: [:], interrupted: true)
    try record.write(to: file)
    #expect(try QuitRecovery.read(from: file) == record)
    #expect(record.sessions.map(\.continuationArguments) == [["--resume", first], ["--resume", second], []])
    let previous = try JSONDecoder().decode(Previous.self, from: Data(contentsOf: file))
    #expect(previous.revision == 1 && previous.sessions.map(\.id) == ids && previous.sessions.allSatisfy { $0.interrupted == true })
    // It knows only the latest conversation in a folder, so it must not use that here.
    #expect(previous.sessions.allSatisfy { !$0.mayContinue })
}

@Test func aConversationIDIsNeverPrinted() throws {
    let id = try #require(ConversationID(first))
    let session = QuitRecovery.Session(id: UUID(), spaceID: "claude", name: "Claude", directory: "/tmp", conversation: id)
    for text in ["\(id)", String(reflecting: id), "\(session)", String(reflecting: QuitRecovery(sessions: [session])),
                 "\(PaneConversation(reopening: id))"] {
        #expect(!text.lowercased().contains(first))
    }
}

@Test(arguments: [("[features]\nshared_daemon = true", true), ("[cli]\nuse_leader=true", true), ("features.shared_daemon = true", true),
                  ("features = { shared_daemon = true }", true), ("# shared_daemon = true", false), ("shared_daemon = false", false),
                  ("shared_daemon_keep_alive = true", false), ("", false)])
func grokConversationsAreLeftOutWhenItsWindowsShareAService(_ config: String, _ shares: Bool) throws {
    let home = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let hooks = home.appendingPathComponent("hooks")
    #expect(!GrokAttentionHook.sharesService(beside: hooks, environment: [:]))
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    try config.write(to: home.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8)
    #expect(GrokAttentionHook.sharesService(beside: hooks, environment: [:]) == shares)
    #expect(GrokAttentionHook.sharesService(beside: hooks, environment: ["GROK_SHARED_DAEMON": "1"]))
}

@Test func paneChoiceSurvivesRecoveryWithoutGuessingAnotherConversation() throws {
    let id = try #require(ConversationID(UUID().uuidString))
    func session(_ mode: QuitRecovery.ResumeChoice, _ conversation: ConversationID? = nil) throws -> QuitRecovery.Session {
        let entry = QuitRecovery.Session(id: UUID(), spaceID: "claude", name: "Review", directory: "/tmp",
                                         conversation: conversation, resumeChoice: mode)
        return try JSONDecoder().decode(QuitRecovery.Session.self, from: JSONEncoder().encode(entry))
    }
    #expect(try session(.automatic).returns == .latest)
    #expect(try session(.exact).returns == .fresh)
    #expect(try session(.exact, id).returns == .conversation(id))
    let fresh = try session(.fresh, id)
    #expect(fresh.conversation == nil && fresh.continuationArguments.isEmpty)
    let pair = try QuitRecovery(sessions: [session(.fresh, id), session(.exact, id)])
    #expect(pair.sessions.map(\.returns) == [.fresh, .conversation(id)])
    let data = try JSONEncoder().encode(session(.automatic, id))
    let unknown = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "automatic", with: "future")
    let decoded = try JSONDecoder().decode(QuitRecovery.Session.self, from: Data(unknown.utf8))
    #expect(decoded.returns == .fresh && decoded.conversation == nil)
}
