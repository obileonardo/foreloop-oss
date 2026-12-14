import ForeloopCore
import Foundation
import Testing

@Test func contextSyncCreatesMissingImportsAndPreservesExistingEntries() throws {
    let directory = URL.temporaryDirectory.appendingPathComponent("foreloop-context-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let agents = directory.appendingPathComponent("AGENTS.md")
    let claude = directory.appendingPathComponent("CLAUDE.md")
    let gemini = directory.appendingPathComponent("GEMINI.md")
    let source = "# Project rules\nRun the fixture.\n"
    let custom = "Handwritten Claude instructions.\n"

    #expect(try !AgentContextSync.preview(in: directory).sourceAvailable)
    #expect(throws: CocoaError.self) { try AgentContextSync.create(.gemini, in: directory) }
    try source.write(to: agents, atomically: true, encoding: .utf8)
    let initial = try AgentContextSync.preview(in: directory)
    #expect(initial.sourceAvailable && initial.entries.allSatisfy { $0.status == .missing })
    try custom.write(to: claude, atomically: true, encoding: .utf8)
    #expect(try !AgentContextSync.create(.claude, in: directory))
    #expect(try String(contentsOf: claude, encoding: .utf8) == custom)
    #expect(try AgentContextSync.create(.gemini, in: directory))
    #expect(try !AgentContextSync.create(.gemini, in: directory))
    #expect(try String(contentsOf: gemini, encoding: .utf8).contains("\n@./AGENTS.md\n"))
    #expect(try String(contentsOf: agents, encoding: .utf8) == source)
    #expect(try AgentContextSync.preview(in: directory).entries.allSatisfy { $0.status == .present })
}

@Test func contextSyncPreservesDanglingSymlinksAndRequiresARegularSource() throws {
    let directory = URL.temporaryDirectory.appendingPathComponent("foreloop-context-link-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let missing = directory.appendingPathComponent("absent.md")
    let agents = directory.appendingPathComponent("AGENTS.md")
    let claude = directory.appendingPathComponent("CLAUDE.md")
    try FileManager.default.createSymbolicLink(at: agents, withDestinationURL: missing)
    try FileManager.default.createSymbolicLink(at: claude, withDestinationURL: missing)
    let plan = try AgentContextSync.preview(in: directory)
    #expect(plan.sourceAvailable == false)
    #expect(plan.entries.first { $0.dialect == .claude }?.status == .present)
    #expect(throws: CocoaError.self) { try AgentContextSync.create(.claude, in: directory) }
    #expect(!FileManager.default.fileExists(atPath: missing.path))
}
