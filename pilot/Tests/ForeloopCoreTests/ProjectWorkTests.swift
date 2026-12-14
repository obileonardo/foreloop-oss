import ForeloopCore
import Foundation
import Testing

@Test func projectRequestsAreBoundedVisibleAndNeverShellHistory() throws {
    #expect(ProjectPrompt.visible(["❯ Test every tab", "  in the sidebar.", "  ⏵ auto mode"], agent: "claude") == "Test every tab in the sidebar.")
    #expect(ProjectPrompt.visible(["› Prior turn", "  response", "› "], agent: "codex") == nil)
    #expect(ProjectPrompt.visible(["› Check tests"], agent: "shell") == nil)
    #expect(ProjectPrompt.visible(["> Verify tabs"], agent: "antigravity") == "Verify tabs")
    #expect(ProjectPrompt.visible(["❯ Test input"], agent: "grok") == "Test input")
    for item in ["/help", "!whoami", "[Pasted text 12]", "passphrase: fixture", "https://fake:fixture@example.test", "API_KEY=fixture", String(repeating: "x", count: 6001)] {
        #expect(ProjectPrompt.visible(["› " + item], agent: "codex") == nil)
    }
    #expect(ProjectPrompt.visible(["› Audit", "  - Help", "  - Settings", "  ───"], agent: "codex") == "Audit - Help - Settings")
    let empty = Array(repeating: "  ", count: 48)
    #expect(ProjectPrompt.visible(["› Check the first response."] + empty, agent: "codex") == "Check the first response.")
    #expect(ProjectPrompt.visible(["› Earlier", "› "] + empty, agent: "codex") == nil)
    #expect(ProjectPrompt.visible(["› Earlier"] + Array(repeating: "more output", count: 21) + empty, agent: "codex") == nil)
    let text = "Check the shape. Verify alignment."
    #expect(ProjectPrompt.instructions(text) == ["Check the shape.", "Verify alignment."])
    #expect(ProjectPrompt.instructions("I saw a bug. Check the shape.").count == 1)
    #expect(ProjectPrompt.partition(text, proposal: ["Done.", "Verify alignment."]) == [text])
    #expect(ProjectPrompt.partition(text, proposal: ["Verify alignment.", "Check the shape."]) == [text])
    #expect(ProjectPrompt.partition(text, proposal: ["Check the shape.", "Verify alignment."]).count == 2)
}

@Test func projectWorkSurvivesTurnsEditsAndDifferentAgents() throws {
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let other = root.appendingPathComponent("Other")
    try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    var registry = ProjectRegistry()
    let a = registry.register(root)
    let b = registry.register(other)
    let project = try #require(a)
    let next = try #require(b)
    let file = root.appendingPathComponent("work.sqlite")
    let store = ChannelStore(url: file)
    let id = UUID(), version = UUID()
    let text = "Clean up the edges. Check the spacing."
    let split = ["Clean up the edges.", "Check the spacing."]
    for _ in 0..<2 {
        try store.recordTasks([text], in: project, provider: "Codex", turn: id, version: version, state: .working)
    }
    try store.finishTurn(id, in: next)
    #expect(try store.projectTasks(in: next).isEmpty)
    let original = try #require(store.projectTasks(in: project).first)
    #expect(original.state == .working)
    try store.finishTurn(id, in: project)
    try store.splitTurn(id, in: project, original: text, proposal: split)
    let reopened = try ChannelStore(url: file).projectTasks(in: project)
    #expect(reopened.map(\.title) == split)
    #expect(reopened.allSatisfy { $0.provider == "Codex" && $0.state == .review && $0.version == version })
    try store.revise(reopened[0], in: project, title: "Edges", state: .done)
    try store.finishTurn(id, in: project)
    #expect(throws: ChannelStore.StoreError.self) { try store.removeTask(reopened[0], in: project) }
    #expect(throws: ChannelStore.StoreError.self) { try store.removeTask(reopened[1], in: next) }
    try store.removeTask(reopened[1], in: project)
    try store.splitTurn(id, in: project, original: text, proposal: split)
    #expect(try store.projectTasks(in: project).map(\.state) == [.done])
    try store.recordTasks(["Review"], in: project, provider: "Claude")
    #expect(try store.projectTasks(in: project).map(\.provider) == ["Claude", "Codex"])
}

@Test func projectWorkDefaultsPreserveExplicitChoices() throws {
    var settings = TerminalSettings()
    #expect(settings.tracksTasks && settings.keepsCheckpoints && settings.showsQuoteOnSelect)
    settings.trackProjectTasks = false
    settings.automaticCheckpoints = false
    let decoded = try JSONDecoder().decode(TerminalSettings.self, from: JSONEncoder().encode(settings))
    #expect(!decoded.tracksTasks && !decoded.keepsCheckpoints && decoded.showsQuoteOnSelect)
}
