import ForeloopCore
import Foundation
import Testing

private let catalogue: [SpaceBar.Entry] = [
    .init(id: "shell", isInstalled: true),
    .init(id: "codex", isInstalled: true),
    .init(id: "antigravity", isInstalled: true),
    .init(id: "claude", isInstalled: true),
    .init(id: "gemini", isInstalled: true),
    .init(id: "mistral", isInstalled: false),
    .init(id: "grok", isInstalled: false),
    .init(id: "openclaw", isInstalled: false),
    .init(id: "custom-a", isInstalled: false, isCustom: true),
]
private let order = catalogue.map(\.id)

@Test func defaultBarHoldsShellInstalledAgentsAndCustomSpaces() {
    // A fresh profile and a profile from before the bar was editable both have no saved list.
    let members = SpaceBar.members(saved: nil, catalogue: catalogue)
    #expect(members == ["shell", "codex", "antigravity", "claude", "gemini", "custom-a"])
    let nothingInstalled = catalogue.map { SpaceBar.Entry(id: $0.id, isInstalled: false, isCustom: $0.isCustom) }
    #expect(SpaceBar.members(saved: nil, catalogue: nothingInstalled) == ["shell", "custom-a"])
}

@Test func savedBarKeepsKnownSpacesOnceAndAlwaysKeepsShell() {
    #expect(SpaceBar.members(saved: ["codex", "mistral", "codex", "gone"], catalogue: catalogue) == ["shell", "codex", "mistral"])
    #expect(SpaceBar.members(saved: [], catalogue: catalogue) == ["shell"])
    #expect(SpaceBar.members(saved: ["claude", "shell"], catalogue: catalogue) == ["claude", "shell"])
}

@Test func removingAndAddingBackRestoresTheBar() {
    let start = SpaceBar.members(saved: nil, catalogue: catalogue)
    let removed = SpaceBar.removing("gemini", from: start)
    #expect(removed == ["shell", "codex", "antigravity", "claude", "custom-a"])
    #expect(SpaceBar.adding("gemini", to: removed, catalogue: order) == start)
    #expect(SpaceBar.removing("shell", from: start) == start)
    #expect(SpaceBar.adding("mistral", to: removed, catalogue: order) == ["shell", "codex", "antigravity", "claude", "mistral", "custom-a"])
    #expect(SpaceBar.adding("codex", to: removed, catalogue: order) == removed)
    #expect(SpaceBar.adding("unknown", to: removed, catalogue: order) == removed)
    // A Space outside the catalogue order (an older saved order) still lands before later catalogue entries.
    #expect(SpaceBar.adding("codex", to: ["shell", "claude", "custom-a"], catalogue: order) == ["shell", "codex", "claude", "custom-a"])
}

@Test func removingTheActiveSpaceSelectsItsNeighbour() {
    let bar = ["shell", "codex", "claude"]
    #expect(SpaceBar.neighbour(of: "codex", in: bar) == "claude")
    #expect(SpaceBar.neighbour(of: "claude", in: bar) == "codex")
    #expect(SpaceBar.neighbour(of: "missing", in: bar) == "shell")
}

@Test func spaceBarSurvivesASettingsRoundTrip() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("foreloop-space-bar-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("Terminal.json")
    var settings = TerminalSettings()
    #expect(settings.spaceBar == nil)
    settings.spaceBar = SpaceBar.removing("gemini", from: SpaceBar.members(saved: nil, catalogue: catalogue))
    try settings.write(to: file)
    let read = try TerminalSettings.read(from: file)
    #expect(read.spaceBar == ["shell", "codex", "antigravity", "claude", "custom-a"])

    // Settings written before the bar existed still read, and follow the default rule.
    try Data(#"{"copyOnSelect":false,"profiles":[]}"#.utf8).write(to: file)
    #expect(try TerminalSettings.read(from: file).spaceBar == nil)

    settings.spaceBar = ["codex", "codex"]
    try settings.write(to: file)
    #expect(throws: (any Error).self) { try TerminalSettings.read(from: file) }
    settings.spaceBar = ["line\nbreak"]
    try settings.write(to: file)
    #expect(throws: (any Error).self) { try TerminalSettings.read(from: file) }
}
