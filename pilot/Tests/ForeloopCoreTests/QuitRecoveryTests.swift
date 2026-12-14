import Foundation
import Testing
@testable import ForeloopCore

@Test func quitRecoveryKeepsPaneIdentityAndScopedContinuationAcrossRetries() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let folder = root.appendingPathComponent("project")
    let alias = root.appendingPathComponent("alias")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: folder)
    func session(_ space: String, at directory: URL) -> QuitRecovery.Session {
        .init(id: UUID(), spaceID: space, name: space.capitalized, directory: directory.path)
    }
    let first = session("codex", at: folder), second = session("codex", at: alias)
    let gemini = session("gemini", at: folder), separate = session("codex", at: root)
    let record = QuitRecovery(sessions: [first, second, gemini, separate])
    #expect(record.sessions.map(\.continuationArguments) == [[], [], ["--resume", "latest"], ["resume", "--last"]])
    let file = root.appendingPathComponent("QuitRecovery.json")
    try record.write(to: file)
    #expect(try QuitRecovery.read(from: file) == record)
    let remaining = QuitRecovery(sessions: [record.sessions[1]])
    #expect(remaining.sessions.first?.continuationArguments == [])
    #expect(remaining.merging([second]).sessions.count == 1)
    try QuitRecovery(sessions: []).write(to: file)
    #expect(try QuitRecovery.read(from: file) == nil)
    try QuitRecovery.clear(at: file)
}

@Test func quitRecoveryStartsUnscopedPlatformsFreshAndRejectsInvalidRecords() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    func session(_ space: String, _ directory: String = "/tmp") -> QuitRecovery.Session {
        .init(id: UUID(), spaceID: space, name: space, directory: directory)
    }
    #expect(["antigravity", "openclaw", "custom-cli"].allSatisfy { session($0).continuationArguments.isEmpty })
    #expect(["claude", "grok", "mistral"].allSatisfy { session($0).continuationArguments == ["--continue"] })
    #expect(throws: (any Error).self) { try QuitRecovery(sessions: [session("shell")]).write(to: file) }
    #expect(throws: (any Error).self) { try QuitRecovery(sessions: [session("gemini", "relative")]).write(to: file) }
    try Data("{}".utf8).write(to: file)
    #expect(throws: (any Error).self) { try QuitRecovery.read(from: file) }
}
