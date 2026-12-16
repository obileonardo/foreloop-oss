import Foundation
import Testing
@testable import ForeloopCore

// Payloads copy each agent's documented field names; the values are made up.

@Test func claudeHookEventsMapToTheirWaits() {
    func signal(_ json: String) -> AttentionSignal? { AttentionSignals.claude(Data(json.utf8)) }
    #expect(signal(#"{"hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"rm -rf build"}}"#) == .approval)
    #expect(signal(#"{"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":{}}"#) == .question)
    #expect(signal(#"{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{}}"#) == nil)
    #expect(signal(#"{"hook_event_name":"Notification","message":"Claude needs your permission","notification_type":"permission_prompt"}"#) == .approval)
    #expect(signal(#"{"hook_event_name":"Notification","notification_type":"elicitation_dialog"}"#) == .question)
    #expect(signal(#"{"hook_event_name":"Notification","notification_type":"elicitation_url_dialog"}"#) == .question)
    // Waiting idle ends a turn the person interrupted, which runs neither Stop nor StopFailure (#98).
    #expect(signal(#"{"hook_event_name":"Notification","notification_type":"idle_prompt"}"#) == .idle)
    #expect(signal(#"{"hook_event_name":"Notification","notification_type":"auth_success"}"#) == nil)
    #expect(signal(#"{"hook_event_name":"Stop","session_id":"fixture"}"#) == .finished)
    #expect(signal(#"{"hook_event_name":"StopFailure","error":"rate_limit"}"#) == .finished)
    // A sent prompt comes through its own command, unparsed; the reader never takes one.
    #expect(signal(#"{"hook_event_name":"UserPromptSubmit","prompt":"fixture"}"#) == nil)
    #expect(signal(#"{"hook_event_name":"SessionStart"}"#) == nil)
    #expect(signal("not json") == nil)
    #expect(AttentionSignals.claude(Data(repeating: 32, count: 262_145)) == nil)
}

@Test func grokHookEventsMapToTheirWaits() {
    func signal(_ json: String) -> AttentionSignal? { AttentionSignals.grok(Data(json.utf8)) }
    #expect(signal(#"{"hookEventName":"Stop","sessionId":"fixture","cwd":"/tmp"}"#) == .finished)
    #expect(signal(#"{"hookEventName":"Notification","message":"Grok needs your permission to run a command"}"#) == .approval)
    #expect(signal(#"{"hookEventName":"Notification","notificationType":"permission_prompt"}"#) == .approval)
    #expect(signal(#"{"hookEventName":"Notification","message":"Grok has a question for you"}"#) == .question)
    #expect(signal(#"{"hookEventName":"Notification","notificationType":"idle_prompt"}"#) == .finished)
    // A notification that names nothing still means the agent wants the person.
    #expect(signal(#"{"hookEventName":"Notification","message":"Grok"}"#) == .question)
    // "task" holds "ask" but is not a word that names a wait.
    #expect(signal(#"{"hookEventName":"Notification","message":"Background task update"}"#) == .question)
    #expect(signal(#"{"hookEventName":"PreToolUse","toolName":"Bash"}"#) == nil)
    #expect(signal(#"{"hook_event_name":"Stop"}"#) == .finished)
}

@Test func antigravityStatusLineReportsConfirmationsAndWork() {
    func signal(_ json: String) -> AttentionSignal? { AttentionSignals.antigravity(Data(json.utf8)) }
    #expect(signal(#"{"agent_state":"tool_use","tool_confirmation_pending":true,"email":"someone@example.com"}"#) == .approval)
    #expect(signal(#"{"agent_state":"working"}"#) == .working)
    #expect(signal(#"{"agent_state":"tool_use"}"#) == .working)
    #expect(signal(#"{"agent_state":"reviewing"}"#) == .working)
    #expect(signal(#"{"agent_state":"idle","tool_confirmation_pending":false}"#) == .idle)
    #expect(signal(#"{"agent_state":"initializing"}"#) == nil)
    #expect(signal(#"{"agent_state":7}"#) == nil)
    #expect(signal(#"{}"#) == nil)
}

@Test func codexNotificationTextsMapToTheirWaits() {
    #expect(AttentionSignals.codex("Approval requested: rm -rf build") == .approval)
    #expect(AttentionSignals.codex("Codex wants to edit src/main.rs") == .approval)
    #expect(AttentionSignals.codex("Codex wants to edit 3 files") == .approval)
    #expect(AttentionSignals.codex("Approval requested by github") == .approval)
    #expect(AttentionSignals.codex("Plan mode prompt: Ship it?") == .question)
    #expect(AttentionSignals.codex("Question: Which branch?") == .question)
    #expect(AttentionSignals.codex("Agent turn complete") == .finished)
    #expect(AttentionSignals.codex("I updated the tests and they pass.") == .finished)
}

@Test func attentionStatesRankByUrgency() {
    #expect(SpaceAttention.finished < .question)
    #expect(SpaceAttention.question < .approval)
    #expect([SpaceAttention.question, .approval, .finished].max() == .approval)
}

@Test func relayHandsBackSignalsInOrderAndOnlyOnce() throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("attention-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: base) }
    let relay = AttentionRelay(base: base)
    try relay.prepare()
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    try relay.record(.finished, at: start.addingTimeInterval(2))
    try relay.record(.working, at: start)
    try relay.record(.approval, at: start.addingTimeInterval(1))
    try Data("stray".utf8).write(to: relay.folder.appendingPathComponent("notes.txt"))
    #expect(relay.take() == [.working, .approval, .finished])
    #expect(relay.take().isEmpty)
    #expect(FileManager.default.fileExists(atPath: relay.folder.appendingPathComponent("notes.txt").path))
    let attrs = try FileManager.default.attributesOfItem(atPath: relay.folder.path)
    #expect((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o700)
}

@Test func relayIsFoundByArgumentThenEnvironmentAndNeverOutsideForeloop() {
    let id = UUID()
    let other = UUID()
    #expect(AttentionRelay.current(argument: id.uuidString, environment: [:])?.id == id)
    #expect(AttentionRelay.current(argument: nil, environment: [AttentionRelay.environmentKey: other.uuidString])?.id == other)
    #expect(AttentionRelay.current(argument: id.uuidString,
                                   environment: [AttentionRelay.environmentKey: other.uuidString])?.id == id)
    #expect(AttentionRelay.current(argument: nil, environment: [:]) == nil)
    #expect(AttentionRelay.current(argument: "../../etc", environment: [AttentionRelay.environmentKey: "x"]) == nil)
}

@Test func grokHookFileIsWrittenOnlyBesideGrokAndRemovedOnlyIfOurs() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("grok-home-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    let hooks = home.appendingPathComponent(".grok/hooks", isDirectory: true)
    // No Grok on this Mac: nothing is written.
    #expect(try GrokAttentionHook.install(in: hooks) == false)
    #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent(".grok").path))

    try FileManager.default.createDirectory(at: home.appendingPathComponent(".grok"), withIntermediateDirectories: true)
    #expect(try GrokAttentionHook.install(in: hooks))
    let url = hooks.appendingPathComponent(GrokAttentionHook.fileName)
    let file = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: [String: [[String: Any]]]])
    #expect(Set(file["hooks"].map { Array($0.keys) } ?? []) == ["SessionStart", "Notification", "Stop", "SubagentStart", "SubagentStop"])
    let hook = try #require((file["hooks"]?["Stop"]?.first?["hooks"] as? [[String: Any]])?.first)
    #expect(hook["type"] as? String == "command")
    #expect(hook["command"] as? String == GrokAttentionHook.command)
    #expect(!GrokAttentionHook.command.contains("/Applications"))

    // Someone else's file of the same name is left alone.
    try Data(#"{"hooks":{}}"#.utf8).write(to: url)
    GrokAttentionHook.remove(from: hooks)
    #expect(FileManager.default.fileExists(atPath: url.path))
    #expect(try GrokAttentionHook.install(in: hooks))
    GrokAttentionHook.remove(from: hooks)
    #expect(!FileManager.default.fileExists(atPath: url.path))
}

@Test func grokHookCommandDoesNothingOutsideForeloopAndAlwaysSucceeds() throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", GrokAttentionHook.command]
    process.environment = ["PATH": "/usr/bin:/bin", AttentionRelay.receiverKey: "/nonexistent/Foreloop"]
    let input = Pipe()
    process.standardInput = input
    // The command exits without reading. On a busy Mac it is gone before this write, and the default SIGPIPE
    // ended the whole test run while the slowest test, the loopback one, was still going (#159).
    let writer = input.fileHandleForWriting
    try #require(fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) == 0)
    try process.run()
    try? writer.write(contentsOf: Data(#"{"hookEventName":"Stop"}"#.utf8))
    try writer.close()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
}

@Test func claudeSettingsAddTheAttentionHooksBesideTheTurnHook() throws {
    let session = UUID()
    let attention = UUID()
    let path = "/Apps/Fore loop.app/Contents/MacOS/Foreloop"
    let json = try ClaudeContext.settings(executable: path, sessionID: session, statusLine: false, trackTurns: true,
                                          attention: attention)
    let settings = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    #expect(settings["statusLine"] == nil)
    let hooks = try #require(settings["hooks"] as? [String: [[String: Any]]])
    #expect(Set(hooks.keys) == ["PermissionRequest", "PreToolUse", "Notification", "Stop", "StopFailure",
                                "UserPromptSubmit", "SubagentStart", "SubagentStop", "SessionStart"])
    let start = try #require((hooks["SessionStart"]?.first?["hooks"] as? [[String: Any]])?.first)
    #expect(start["async"] as? Bool == true)
    #expect(hooks["Stop"]?.count == 2)
    // The prompt hook runs in the background, so a sent prompt never waits on Foreloop (#98).
    let prompt = try #require((hooks["UserPromptSubmit"]?.first?["hooks"] as? [[String: Any]])?.first)
    #expect(prompt["async"] as? Bool == true)
    #expect(prompt["command"] as? String
        == "'/Apps/Fore loop.app/Contents/MacOS/Foreloop' --receive-attention claude-prompt \(attention.uuidString)")
    #expect(hooks["PreToolUse"]?.first?["matcher"] as? String == "AskUserQuestion")
    let command = ((hooks["PermissionRequest"]?.first?["hooks"] as? [[String: Any]])?.first?["command"]) as? String
    #expect(command == "'/Apps/Fore loop.app/Contents/MacOS/Foreloop' --receive-attention claude \(attention.uuidString)")

    let plain = try ClaudeContext.settings(executable: path, sessionID: session)
    #expect(!plain.contains("hooks"))
}

@Test func antigravitySettingsCanReportAttentionWithoutMeters() throws {
    let attention = UUID()
    let settings = try AntigravityStatus.settings(executable: "/Apps/Foreloop", sessionID: nil, attention: attention)
    let parsed = try #require(JSONSerialization.jsonObject(with: Data(settings.utf8)) as? [String: [String: Any]])
    #expect(parsed["statusLine"]?["command"] as? String
        == "'/Apps/Foreloop' --receive-antigravity-status - \(attention.uuidString)")
    #expect(parsed["statusLine"]?["stack_with_default"] as? Bool == true)
}

@Test func noticesDistinguishSampledStateFromNewEvents() {
    var gate = AgentNoticeGate()
    func send(_ signal: AttentionSignal, at time: TimeInterval, sampled: Bool = false,
              visible: Bool = false, separate: Bool = false) -> SpaceAttention? {
        gate.accept(signal, level: sampled, visible: visible, separateFinish: separate, now: time)
    }
    #expect(send(.approval, at: 1, sampled: true) == .approval)
    #expect(send(.approval, at: 24, sampled: true) == nil)
    #expect(send(.working, at: 25, sampled: true) == nil)
    #expect(send(.approval, at: 25.1, sampled: true) == .approval)
    #expect(send(.question, at: 26) == .question)
    #expect(send(.question, at: 27) == nil)
    #expect(send(.finished, at: 27.1, separate: true) == nil)
    #expect(send(.finished, at: 30) == .finished)
    #expect(send(.finished, at: 33) == .finished)
    #expect(send(.prompted, at: 33.1) == nil)
    #expect(send(.finished, at: 33.2) == .finished)
    #expect(send(.approval, at: 34, visible: true) == nil)
    #expect(send(.approval, at: 34.1) == nil)
}
