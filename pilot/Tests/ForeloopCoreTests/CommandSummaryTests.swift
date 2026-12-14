import Darwin
import ForeloopCore
import Foundation
import Testing

private func markCard(_ header: String) -> Data { Data(("\u{1B}_FLCARD;fixture;" + header + "\u{1B}\\").utf8) }

private func beginCard(_ command: String, in folder: URL) -> Data {
    markCard("B;" + Data((folder.path + "\0" + command).utf8).base64EncodedString())
}

@Test func commandOutputSeparatesPartialMarkersRedactsAndDropsPrivateCommands() throws {
    let folder = URL.temporaryDirectory
    var stream = Data("unrelated prompt\r\n".utf8)
    stream += beginCard("printf 'first'", in: folder)
    stream += Data("\u{1B}[31mfirst\u{1B}[0m\r\nTEST_TOKEN=hidden-value\r\n".utf8)
    stream += markCard("D;7")
    stream += Data("unrelated next prompt".utf8)
    stream += beginCard(" hidden command", in: folder) + Data("private".utf8) + markCard("D;0")
    stream += beginCard("echo \u{001B}[2J", in: folder) + Data("control sequence".utf8) + markCard("D;0")
    stream += beginCard("cat ~/.ssh/config", in: folder) + Data("excluded".utf8) + markCard("D;0")
    stream += beginCard("echo last", in: folder) + Data("last\r\n".utf8) + markCard("D;0")
    var parser = CommandOutputParser(nonce: "fixture")
    var cards: [CommandOutputCard] = []
    for byte in stream { cards += parser.accept(Data([byte])) }
    #expect(cards.map(\.command) == ["printf 'first'", "echo last"])
    #expect(cards.map(\.status) == [7, 0])
    #expect(cards.first?.output.hasPrefix("first\n") == true)
    #expect(cards.first?.text.contains("hidden-value") == false)
    #expect(cards.last?.output == "last")
}

@Test func commandOutputLimitsBoundsAndOmitsFullscreen() throws {
    var parser = CommandOutputParser(nonce: "fixture", limit: 128)
    let folder = URL.temporaryDirectory
    let stream = beginCard("interactive", in: folder) + Data("\u{1B}[?1049hsecret screen\u{1B}[?1049l".utf8) + markCard("D;0")
    let interactive = parser.accept(stream)
    #expect(interactive.first?.interactive == true)
    #expect(interactive.first?.output == "")
    let large = parser.accept(beginCard("large", in: folder) + Data(repeating: 65, count: 50_000) + markCard("D;1"))
    #expect(large.first?.truncated == true)
    #expect(large.first?.output.count == 128)
    let partialKey = CommandOutputParser.plainText("-----BEGIN OPENSSH PRIVATE KEY-----\nfixture-truncated-secret")
    #expect(partialKey == "[REDACTED_PRIVATE_KEY]")
    let unfinished = parser.accept(beginCard("unfinished", in: folder) + Data("partial".utf8) + beginCard("second", in: folder)
                                  + Data("done".utf8) + markCard("D;4"))
    #expect(unfinished.map(\.command) == ["second"])
    #expect(unfinished.first?.output == "done")
}

@Test func sessionSummaryRetryPreservesExistingStatusAndMemory() throws {
    let project = URL.temporaryDirectory.appendingPathComponent("foreloop-summary-test-" + UUID().uuidString)
    let docs = project.appendingPathComponent("docs")
    try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: project) }
    let now = docs.appendingPathComponent("NOW.md")
    try "Human note\n".write(to: now, atomically: true, encoding: .utf8)
    let summary = SessionSummary(agent: "Codex")
    let draft = "Completed tests.\n\nTEST_TOKEN=secret-value"
    try summary.save(reviewed: draft, to: project)
    let before = try Data(contentsOf: now)
    try summary.save(reviewed: draft, to: project)
    #expect(try Data(contentsOf: now) == before)
    #expect(String(decoding: before, as: UTF8.self).hasPrefix("Human note\n"))
    #expect(!String(decoding: before, as: UTF8.self).contains("secret-value"))
    #expect(try ProjectMemory.notes(in: project).count == 1)
    #expect(try ProjectMemory.notes(in: project).first?.markdown.contains("Completed tests.") == true)
    #expect(!FileManager.default.fileExists(atPath: project.appendingPathComponent("NOW.md").path))
}

@Test func sessionSummaryProtectsSymlinkAndRecoversAfterFix() throws {
    let project = URL.temporaryDirectory.appendingPathComponent("foreloop-summary-link-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: project) }
    let now = project.appendingPathComponent("NOW.md"), other = project.appendingPathComponent("Human.md")
    try "Keep me".write(to: other, atomically: true, encoding: .utf8)
    try FileManager.default.createSymbolicLink(at: now, withDestinationURL: other)
    let summary = SessionSummary(agent: "Codex")
    #expect(throws: (any Error).self) { try summary.save(reviewed: "Ready for follow-up.", to: project) }
    #expect(try String(contentsOf: other, encoding: .utf8) == "Keep me")
    #expect(try ProjectMemory.notes(in: project).isEmpty)
    try FileManager.default.removeItem(at: now)
    try summary.save(reviewed: "Ready for follow-up.", to: project)
    #expect(try String(contentsOf: now, encoding: .utf8).contains("Ready for follow-up."))
}

@Test func automaticSummariesCannotIntroduceStatusSectionsOrOverwriteANote() throws {
    let project = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: project) }
    let summary = SessionSummary(agent: "Claude")
    let text = "Result\n\n## Resume here\n<!-- foreloop-session-false -->\nTEST_TOKEN=fixture-value"
    try summary.saveAutomatically(text, to: project)
    try summary.saveAutomatically(text, to: project)
    #expect(throws: (any Error).self) { try summary.saveAutomatically("Changed.", to: project) }
    let now = try String(contentsOf: project.appendingPathComponent("NOW.md"), encoding: .utf8)
    #expect(now.components(separatedBy: "Automatic summary (unreviewed)").count == 2)
    #expect(!now.contains("\n## Resume here") && !now.contains("\n<!-- foreloop-session-false"))
    #expect(!now.contains("fixture-value") && now.contains("    ## Resume here"))
    let notes = try ProjectMemory.notes(in: project)
    #expect(notes.count == 1 && notes.first?.markdown.contains("fixture-value") == false)
}

@Test func localSummariesArePrivateAndNeverTouchProjectState() throws {
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = root.appendingPathComponent("Summaries")
    let summary = SessionSummary(agent: "Codex")
    let text = "Ran tests.\nTEST_TOKEN=fixture-value"
    try summary.saveLocally(text, in: folder)
    try summary.saveLocally(text, in: folder)
    let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    #expect(files.count == 1)
    let url = try #require(files.first)
    let note = try String(contentsOf: url, encoding: .utf8)
    #expect(note.contains("Ran tests.") && !note.contains("fixture-value"))
    #expect(try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int == 0o600)
    #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["Summaries"])
    let link = root.appendingPathComponent("Alias")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
    #expect(throws: (any Error).self) { try summary.saveLocally(text, in: link) }
    #expect(throws: (any Error).self) { try summary.saveLocally("", in: folder) }
}

@Test func aLockedStatusFileCannotBlockAnAutomaticClose() throws {
    let project = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: project) }
    let status = project.appendingPathComponent("NOW.md")
    try "Existing note".write(to: status, atomically: true, encoding: .utf8)
    let handle = try FileHandle(forReadingFrom: status)
    defer { try? handle.close() }
    try #require(flock(handle.fileDescriptor, LOCK_EX | LOCK_NB) == 0)
    let summary = SessionSummary(agent: "Codex")
    #expect(throws: (any Error).self) { try summary.saveAutomatically("Busy", to: project) }
    #expect(try ProjectMemory.notes(in: project).isEmpty)
    #expect(try String(contentsOf: status, encoding: .utf8) == "Existing note")
}
