import ForeloopCore
import Foundation
import Testing

@Test func workspaceExportRoundTripsMetadataAndIncludesOnlySelectedMemory() throws {
    let folder = URL.temporaryDirectory.appendingPathComponent("foreloop-export-\(UUID())", isDirectory: true)
    let project = folder.appendingPathComponent("Project", isDirectory: true)
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    var registry = ProjectRegistry()
    _ = registry.register(project)
    let note = try ProjectMemory.add(title: "Fixture decision", body: "Keep local notes.", to: project)
    var look = WorkspaceLook()
    look.backgroundImagePath = "/tmp/fixture-asset.png"
    var settings = TerminalSettings()
    settings.darkLook = look
    settings.copyOnSelect = true
    settings.sessionSummaryMode = .agentPlan
    let snapshot = WorkspaceExport(projects: registry, settings: settings, look: look)
    let minimal = try snapshot.write(in: folder, includeMemory: false)
    #expect(try ProjectRegistry.read(from: minimal.appendingPathComponent("Projects.json")) == registry)
    #expect(try TerminalSettings.read(from: minimal.appendingPathComponent("Terminal.json")).copyOnSelect)
    #expect(try TerminalSettings.read(from: minimal.appendingPathComponent("Terminal.json")).sessionSummaryMode == nil)
    #expect(try WorkspaceLook.read(from: minimal.appendingPathComponent("Look.json")).backgroundImagePath == nil)
    #expect(!FileManager.default.fileExists(atPath: minimal.appendingPathComponent("Memory").path))

    let complete = try snapshot.write(in: folder, includeMemory: true)
    let exported = complete.appendingPathComponent("Memory/Project 1").appendingPathComponent(note.filename)
    #expect(try String(contentsOf: exported, encoding: .utf8) == note.markdown)
    #expect(FileManager.default.fileExists(atPath: minimal.appendingPathComponent("Look.json").path))
    #expect(try String(contentsOf: project.appendingPathComponent(note.relativePath), encoding: .utf8) == note.markdown)
}
