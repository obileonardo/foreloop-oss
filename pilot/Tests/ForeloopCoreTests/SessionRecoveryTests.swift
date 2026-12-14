import Foundation
import Testing
@testable import ForeloopCore

@Test func sessionRecoveryKeepsSelectionAndPrunesClosedLeaves() throws {
    let a = UUID(), b = UUID(), c = UUID()
    let first = TerminalTab(layout: .split(.right, .pane(a), .pane(b)), selectedPaneID: b)
    let last = TerminalTab(layout: .pane(c), selectedPaneID: c)
    let original = RecoveryLayout(tabs: [first, last], selectedTabID: last.id)
    #expect(original.matches([c, a, b]))
    #expect(!original.matches([a, b, b]))
    #expect(!RecoveryLayout(tabs: [first, first], selectedTabID: first.id).matches([a, b, c]))
    #expect(!RecoveryLayout(tabs: [first], selectedTabID: last.id).matches([a, b]))
    let only = try #require(original.keeping([a]))
    #expect(original.deferredPanes(available: [a, c]) == [a, b])
    #expect(original.deferredPanes(available: [a, b, c]).isEmpty)
    #expect(only.selectedTabID == first.id)
    #expect(only.tabs.first?.layout == .pane(a))
    #expect(only.tabs.first?.selectedPaneID == a)
    #expect(original.keeping([]) == nil)
}

@Test func sessionRecoverySeparatesAnInterruptionFromQuitAndRetainsAnUnansweredNotice() throws {
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("QuitRecovery.json")
    let old = QuitRecovery.Session(id: UUID(), spaceID: "codex", name: "Codex", directory: "/tmp/Unplugged")
    let active = (0..<2).map { _ in
        QuitRecovery.Session(id: UUID(), spaceID: "codex", name: "Codex", directory: "/tmp")
    }
    let pending = QuitRecovery(sessions: [old])
    let left = active[0].id, right = active[1].id
    let tab = TerminalTab(layout: .split(.below, .pane(left), .pane(right)), selectedPaneID: right)
    let layout = RecoveryLayout(tabs: [tab], selectedTabID: tab.id)
    let live = pending.checkpoint(active, layouts: ["codex": layout], interrupted: true)
    try live.write(to: file)
    let reopened = try #require(try QuitRecovery.read(from: file))
    #expect(reopened.sessions.map(\.interrupted) == [nil, true, true])
    #expect(reopened.layouts?["codex"] == layout)
    #expect(reopened.retaining([left]).sessions.first?.continuationArguments == [])
    #expect(reopened.retaining([right]).layouts?["codex"]?.matches([right]) == true)
    let clean = pending.checkpoint(active, layouts: ["codex": layout], interrupted: false)
    #expect(clean.sessions.allSatisfy { $0.interrupted == nil })
    #expect(pending.checkpoint([], layouts: [:], interrupted: true) == pending)
    try clean.write(to: file)
    #expect(try QuitRecovery.read(from: file) == clean)
    let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
    #expect(attrs[.posixPermissions] as? Int == 0o600)
}

@Test func sessionRecoveryReadsLegacyRecordsAndHonorsExplicitPreferences() throws {
    let config = try JSONDecoder().decode(TerminalSettings.self, from: JSONEncoder().encode(TerminalSettings()))
    #expect(config.restoresWorkspace && !config.retainsShellOutput)
    var preferences = config
    preferences.captureCommandOutput = true
    #expect(!preferences.retainsShellOutput)
    preferences.retainShellOutput = true
    #expect(preferences.retainsShellOutput)
    preferences.restoreShellWorkspace = false
    #expect(!preferences.restoresWorkspace && !preferences.retainsShellOutput)
    let file = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let old = """
    {"revision":1,"sessions":[{"id":"\(UUID())","spaceID":"codex","name":"Codex","directory":"/tmp","mayContinue":true}]}
    """
    try old.write(to: file, atomically: true, encoding: .utf8)
    let record = try #require(try QuitRecovery.read(from: file))
    #expect(record.layouts == nil && record.sessions.first?.interrupted == nil)
    #expect(record.sessions.first?.continuationArguments == ["resume", "--last"])
}

@Test func sessionRecoveryOutputIsBoundedPrivateAndRestrictedToRestoredPanes() throws {
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("output.json")
    let pane = UUID(), other = UUID()
    func card(_ text: String, command: String = "echo report", interactive: Bool = false) -> CommandOutputCard {
        .init(command: command, directory: "/tmp", output: text, status: 0, truncated: false, interactive: interactive)
    }
    var output = ShellRecoveryOutput()
    output.append([card("Not for this pane")], to: other)
    output.append([card(String(repeating: "🌊", count: 3000)),
                   card("private report", command: " cat notes"),
                   card("unwanted input", interactive: true),
                   card("raw settings", command: "cat .env"),
                   card("safe result", command: "check private-argument"),
                   card("Focus restored\nFIXTURE_TOKEN=private-fixture\n{\"password\":\"private-fixture\"}\n\u{1b}]52;c;never-save\u{07}")],
                  to: pane)
    try output.save(to: file)
    let saved = try String(contentsOf: file, encoding: .utf8)
    for marker in ["private report", "unwanted input", "raw settings", "private-argument", "private-fixture", "never-save"] {
        #expect(!saved.contains(marker))
    }
    let loaded = try ShellRecoveryOutput.read(from: file, panes: [pane])
    let text = try #require(loaded.text[pane])
    #expect(loaded.text[other] == nil && text.contains("Focus restored"))
    #expect(!text.contains("\u{fffd}") && text.utf8.count <= 8192)
    let link = root.appendingPathComponent("alias")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    #expect(throws: (any Error).self) { try ShellRecoveryOutput.read(from: link, panes: [pane]) }
    output.restrict(to: [])
    try output.save(to: file)
    #expect(!FileManager.default.fileExists(atPath: file.path))
}
