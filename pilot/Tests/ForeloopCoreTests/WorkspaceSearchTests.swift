import Foundation
import Testing
@testable import ForeloopCore

@Test func workspaceSearchFindsAllSourcesAndKeepsProjectScope() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let first = root.appendingPathComponent("First")
    let second = root.appendingPathComponent("Second")
    try FileManager.default.createDirectory(at: first, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    var registry = ProjectRegistry()
    let registered = registry.register(first)
    let project = try #require(registered)
    _ = registry.register(second)
    let history = root.appendingPathComponent("history.jsonl")
    for folder in [first, second] {
        let entry = try #require(ShellHistory.entry(command: "printf alignment", project: folder.path, directory: folder.path))
        try ShellHistory.append(entry, to: history)
    }
    let source = root.appendingPathComponent("Imported.md")
    try "The alignment check passed.\nFIXTURE_TOKEN=example-private-string".write(to: source, atomically: true, encoding: .utf8)
    try ProjectTranscripts.save(ProjectTranscripts.preview(file: source, platform: "Gemini"), in: first)
    _ = try ProjectMemory.add(title: "Decision", body: "Use shared alignment.", to: first)
    try "fixture".write(to: first.appendingPathComponent("alignment.md"), atomically: true, encoding: .utf8)
    try "fixture".write(to: first.appendingPathComponent("alignment.key"), atomically: true, encoding: .utf8)
    try FileManager.default.createSymbolicLink(at: first.appendingPathComponent("alignment-alias.md"), withDestinationURL: source)

    let all = try await WorkspaceSearch.find("ALIGNMENT", projects: registry.entries, history: history)
    #expect(all.matches.map(\.source) == [.history, .history, .transcript, .memory, .file])
    #expect(all.matches.last?.file?.name == "alignment.md")
    #expect(all.matches.first(where: { $0.source == .transcript })?.text.contains("example-private-string") == false)
    let scoped = try await WorkspaceSearch.find("alignment", projects: [project], history: history, historyProject: first.path)
    #expect(scoped.matches.map(\.source) == [.history, .transcript, .memory, .file])
    let fuzzy = try await WorkspaceSearch.find("praln", projects: registry.entries, history: history)
    #expect(fuzzy.matches.map(\.source) == [.history, .history])
}

@Test func workspaceSearchShowsFileLinesAndSkipsPrivateAndGeneratedContent() async throws {
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root.appendingPathComponent("build"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    var registry = ProjectRegistry()
    _ = registry.register(root)
    let text = "FIXTURE_TOKEN=private-needle\n\nRestore keyboard focus\n"
    for path in ["Editor.swift", ".env", "build/out.swift", "machine.key", "auth.json"] {
        try text.write(to: root.appendingPathComponent(path), atomically: true, encoding: .utf8)
    }
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("alias.swift"),
                                               withDestinationURL: root.appendingPathComponent("Editor.swift"))
    let found = try await WorkspaceSearch.find("KEYBOARD focus", projects: registry.entries, history: nil)
    #expect(found.matches.map(\.file?.name) == ["Editor.swift"])
    #expect(found.matches.first?.text.contains("Editor.swift:3") == true)
    #expect(found.matches.first?.text.contains("Restore keyboard focus") == true)
    #expect(found.matches.first?.text.contains("private-needle") == false)
    let secret = try await WorkspaceSearch.find("private-needle", projects: registry.entries, history: nil)
    #expect(secret.matches.isEmpty)
}
