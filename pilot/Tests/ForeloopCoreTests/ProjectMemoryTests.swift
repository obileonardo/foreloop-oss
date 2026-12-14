import ForeloopCore
import Foundation
import Testing

@Test func memoryWritesMarkdownAndReloadsInReadingOrder() throws {
    let folder = URL.temporaryDirectory.appendingPathComponent("foreloop-memory-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    #expect(try ProjectMemory.notes(in: folder).isEmpty)
    #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent(".foreloop").path))
    let fact = try ProjectMemory.add(title: "Existing Protocol", body: "The fixture uses local Markdown.", to: folder)
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)],
                                          ofItemAtPath: folder.appendingPathComponent(fact.relativePath).path)
    let decision = try ProjectMemory.add(title: "Keep the new file", body: "FIXTURE_TOKEN=keep-this-out\n\nUse the local note.", to: folder)
    #expect(try ProjectMemory.notes(in: folder).map(\.id) == [decision.id, fact.id])
    #expect(try String(contentsOf: folder.appendingPathComponent(decision.relativePath), encoding: .utf8) == decision.markdown)
    #expect(!decision.markdown.contains("keep-this-out"))
    #expect(try String(contentsOf: folder.appendingPathComponent(".foreloop/memory/.gitignore"), encoding: .utf8) == "*\n!.gitignore\n")
}

@Test func memoryProtectsExistingGitRulesAndRejectsAnOutsideDirectory() throws {
    let folder = URL.temporaryDirectory.appendingPathComponent("foreloop-memory-link-\(UUID())", isDirectory: true)
    let project = folder.appendingPathComponent("project", isDirectory: true)
    let outside = folder.appendingPathComponent("outside", isDirectory: true)
    let state = project.appendingPathComponent(".foreloop")
    try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }

    let memory = state.appendingPathComponent("memory")
    try FileManager.default.createSymbolicLink(at: memory, withDestinationURL: outside)
    #expect(throws: (any Error).self) { try ProjectMemory.add(title: "Fixture", body: "No outside write.", to: project) }
    #expect(try FileManager.default.contentsOfDirectory(atPath: outside.path).isEmpty)

    try FileManager.default.removeItem(at: memory)
    try FileManager.default.createDirectory(at: memory, withIntermediateDirectories: false)
    let settings = memory.appendingPathComponent(".gitignore")
    try "# Custom ignore rules.\n".write(to: settings, atomically: true, encoding: .utf8)
    #expect(throws: ProjectMemory.SaveError.customIgnoreFile) {
        try ProjectMemory.add(title: "Fixture", body: "Keep the custom file.", to: project)
    }
    #expect(try String(contentsOf: settings, encoding: .utf8) == "# Custom ignore rules.\n")
}
