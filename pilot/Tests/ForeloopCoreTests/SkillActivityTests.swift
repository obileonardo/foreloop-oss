import Foundation
import Testing
@testable import ForeloopCore

@Test func skillActivityDeduplicatesLifecycleAndSurvivesReopen() throws {
    let root = URL.temporaryDirectory.appendingPathComponent("skill-proof-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SkillActivityStore(url: root.appendingPathComponent("SkillActivity.sqlite"))
    let id = UUID()
    try store.openSession(id, project: root.path)
    func event(_ type: String, _ call: String = "one", _ tool: String = "Skill", _ date: TimeInterval = 100) throws {
        let payload: [String: Any] = ["session_id": "private-conversation", "tool_use_id": call,
                                      "tool_name": tool, "tool_input": ["skill": "review", "args": "private-arguments"],
                                      "hook_event_name": type, "last_assistant_message": "private-conversation-text"]
        try store.recordClaude(JSONSerialization.data(withJSONObject: payload), session: id, at: Date(timeIntervalSince1970: date))
    }
    func sample() throws -> SkillActivityStore.Reading {
        try SkillActivityStore(url: store.url).reading(skillNames: ["review"], liveSessions: [id])
    }
    try event("PreToolUse")
    try event("PreToolUse")
    #expect(try sample().active == 1)
    try event("PostToolUseFailure")
    try event("PreToolUse")
    try event("PostToolUse", "two", "Skill", 201)
    try event("PreToolUse", "two", "Skill", 200)
    try event("PreToolUse", "other", "Bash")
    #expect(try sample().count == 2)
    #expect(try sample().active == 0)
    #expect(try sample().lastUsed == Date(timeIntervalSince1970: 200))
    let manual = Data(#"{"session_id":"private-conversation","prompt_id":"another","hook_event_name":"UserPromptExpansion","expansion_type":"slash_command","command_name":"review","command_args":"private-arguments"}"#.utf8)
    try store.recordClaude(manual, session: id)
    try store.recordClaude(manual, session: id)
    #expect(try sample().count == 3 && sample().active == 1)
    #expect(try store.reading(skillNames: ["review"], liveSessions: []).active == 0)
    try event("Stop")
    #expect(try sample().active == 0)
    try store.closeSession(id)
    try event("PreToolUse", "after-close")
    #expect(try sample().count == 3)
    let disk = String(decoding: try Data(contentsOf: store.url), as: UTF8.self)
    #expect(!disk.contains("private-"))
}

@Test func skillActivityHooksComposeWithTurnAndAttentionSettings() throws {
    let id = UUID()
    let settings = try ClaudeContext.settings(executable: "/a path/Foreloop", sessionID: id, trackTurns: true,
                                              attention: UUID(), skillDatabase: URL(fileURLWithPath: "/folder's path/SkillActivity.sqlite"))
    let content = try #require(JSONSerialization.jsonObject(with: Data(settings.utf8)) as? [String: Any])
    let hooks = try #require(content["hooks"] as? [String: [[String: Any]]])
    for event in ["PreToolUse", "PostToolUse", "PostToolUseFailure", "UserPromptExpansion", "Stop", "StopFailure", "SessionEnd"] {
        let groups = try #require(hooks[event])
        let matched = groups.filter {
            let command = ($0["hooks"] as? [[String: Any]])?.first?["command"] as? String
            return command?.contains("--receive-claude-skill " + id.uuidString) == true
        }
        #expect(matched.count == 1)
        if ["PreToolUse", "PostToolUse", "PostToolUseFailure"].contains(event) {
            #expect(matched.first?["matcher"] as? String == "Skill")
        }
    }
    #expect(hooks["Stop"]?.count == 3)
}
