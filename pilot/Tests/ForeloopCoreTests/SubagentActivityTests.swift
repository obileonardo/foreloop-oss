import Foundation
import ForeloopCore
import Testing

@Test func childActivityNeverStoresPromptsAndCannotCrossPanes() throws {
    let a = AttentionRelay(), b = AttentionRelay()
    try a.prepare()
    defer { a.remove() }
    try b.prepare()
    defer { b.remove() }
    let start = try #require(WorkerEvent.decode(Data(#"{"hook_event_name":"SubagentStart","agent_id":"opaque-id","agent_type":"Design","prompt":"private"}"#.utf8)).first)
    let end = try #require(WorkerEvent.decode(Data(#"{"hook_event_name":"SubagentStop","agent_id":"opaque-id","last_assistant_message":"private"}"#.utf8)).first)
    try a.recordWorker(start)
    try a.record(.finished)
    #expect(b.takeWorkers().isEmpty)
    #expect(a.take() == [.finished])
    let paths = try FileManager.default.contentsOfDirectory(atPath: a.folder.path)
    #expect(paths.count == 1)
    for path in paths {
        #expect(!path.contains("private") && !path.contains("opaque-id"))
        let bytes = try Data(contentsOf: a.folder.appendingPathComponent(path))
        #expect(bytes.isEmpty)
    }
    var activity = SubagentActivity()
    let event = try #require(a.takeWorkers().first)
    activity.apply(event)
    activity.apply(event)
    #expect(activity.rows.map(\.name) == ["Design"])
    #expect(a.takeWorkers().isEmpty)
    try a.recordWorker(end)
    for marker in a.takeWorkers() { activity.apply(marker) }
    #expect(activity.rows.isEmpty)
}

@Test func childActivityIgnoresUnknownEventsAndBoundsNames() {
    for input in [#"{"hook_event_name":"SubagentStart"}"#, #"{"hook_event_name":"Stop","agent_id":"a"}"#,
                  #"{"hook_event_name":"SubagentStart","agent_id":""}"#, "broken", String(repeating: " ", count: 262145)] {
        #expect(WorkerEvent.decode(Data(input.utf8)).isEmpty)
    }
    var activity = SubagentActivity()
    for i in 0..<80 {
        let json = #"{"hookEventName":"SubagentStart","agentId":"\#(i)","agentType":"danger\nline"}"#
        for e in WorkerEvent.decode(Data(json.utf8)) { activity.apply(e) }
    }
    #expect(activity.rows.count == 64)
    #expect(activity.rows.allSatisfy { $0.name == "Subagent" })
}

@Test func antigravityDelegationsAreScopedToTheMatchingToolCall() {
    var activity = SubagentActivity()
    func process(_ json: String) {
        for event in WorkerEvent.decode(Data(json.utf8), source: "worker-agy") { activity.apply(event) }
    }
    process(#"{"hookEventName":"PreToolUse","toolCall":{"id":"one","name":"invoke_subagent","args":{"Subagents":[{"TypeName":"Research","Prompt":"hidden"},{"Role":"secret"}]}}}"#)
    process(#"{"hookEventName":"PostToolUse","toolCall":{"id":"two","name":"invoke_subagent"}}"#)
    #expect(activity.rows.map(\.name) == ["Research", "Subagent"])
    #expect(activity.rows.allSatisfy { $0.delegation })
    process(#"{"hookEventName":"PostToolUse","toolCall":{"id":"one","name":"invoke_subagent"}}"#)
    #expect(activity.rows.isEmpty)
}

@Test func optionalHookFilesUseTheProviderSchemaAndNeverOverwrite() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let app = URL(fileURLWithPath: "/Applications/Foreloop User's Test.app/Contents/MacOS/Foreloop")
    defer { try? FileManager.default.removeItem(at: home) }
    for provider in SubagentHooks.allCases {
        let file = provider.destination(home: home, codexHome: nil)
        #expect(try provider.create(at: file, executable: app))
        let bytes = try Data(contentsOf: file)
        if provider == .vibe {
            let commands = String(decoding: bytes, as: UTF8.self).components(separatedBy: "\n")
                .filter { $0.hasPrefix("command = ") }
            #expect(commands.count == 2)
            for line in commands {
                let parsed = try JSONDecoder().decode(String.self, from: Data(line.dropFirst(10).utf8))
                #expect(parsed == provider.command(executable: app))
            }
        } else {
            let config = try JSONSerialization.jsonObject(with: bytes) as? [String: Any]
            let group = try #require(config?[provider == .antigravity ? "foreloop-subagents" : "hooks"] as? [String: Any])
            let event = provider == .codex ? "SubagentStart" : provider == .gemini ? "BeforeTool" : "PreToolUse"
            #expect(group[event] != nil)
        }
        let original = Data("custom".utf8)
        try original.write(to: file)
        #expect(try !provider.create(at: file, executable: app))
        #expect(try Data(contentsOf: file) == original)
    }
}

@Test func namedAndAnonymousToolCallsBalanceAndIgnoreUnrelatedEvents() {
    var activity = SubagentActivity()
    func process(_ input: String, source: String = "worker-gemini") {
        for event in WorkerEvent.decode(Data(input.utf8), source: source) { activity.apply(event) }
    }
    process(#"{"hook_event_name":"BeforeTool","tool_name":"run_shell_command"}"#)
    process(#"{"hook_event_name":"pre_agent","session_id":"s","agent_name":"main"}"#, source: "worker-vibe")
    #expect(activity.rows.isEmpty)
    for _ in 0..<2 { process(#"{"hook_event_name":"BeforeTool","tool_name":"generalist"}"#) }
    process(#"{"hook_event_name":"AfterTool","tool_name":"generalist"}"#)
    #expect(activity.rows.map(\.name) == ["generalist"])
    process(#"{"hookEventName":"SubagentStart","sessionId":"root"}"#, source: "grok")
    #expect(activity.rows.count == 2)
    process(#"{"hookEventName":"SubagentStop","sessionId":"root"}"#, source: "grok")
    process(#"{"hook_event_name":"AfterTool","tool_name":"generalist"}"#)
    #expect(activity.rows.isEmpty)
}
