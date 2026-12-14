import Foundation
import ForeloopCore
import Testing

@Test func contextCostUsesOnlyTheFilesThatWillReachTheAgent() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try "ok\n你好\nFIXTURE_TOKEN=placeholder-not-to-count".write(to: folder.appendingPathComponent("file.md"), atomically: true, encoding: .utf8)
    try "private material".write(to: folder.appendingPathComponent(".env"), atomically: true, encoding: .utf8)
    var registry = ProjectRegistry()
    let registered = registry.register(folder)
    let project = try #require(registered)
    let cost = try ProjectContextCost(project: project, paths: ["file.md", ".env", "file.md", "missing"])
    let bytes = "\n## file.md\n\nok\n你好\nFIXTURE_TOKEN=[REDACTED]\n".utf8.count
    #expect(cost.fileCount == 1)
    #expect(cost.omitted == [".env", "missing"])
    #expect(cost.byteCount == bytes)
    #expect(cost.estimatedTokens == (bytes + 3) / 4)
    #expect(cost.share(of: 2) == Double(cost.estimatedTokens) / 2)
    #expect(cost.share(of: nil) == nil)
    #expect(cost.share(of: 0) == nil)
    let empty = try ProjectContextCost(project: project, paths: [])
    #expect(empty.estimatedTokens == 0 && empty.share(of: 100) == 0)
}

@Test func contextCostAcceptsOnlyProviderReportedPositiveWindowSizes() throws {
    let sample = Data(#"{"context_window":{"context_window_size":1048576,"used_percentage":14}}"#.utf8)
    #expect(try ClaudeContext.decode(sample).windowTokens == 1_048_576)
    #expect(try AntigravityStatus.decode(sample).windowTokens == 1_048_576)
    for value in ["0", "-1", "null", #""unknown""#] {
        let raw = Data("{\"context_window\":{\"context_window_size\":\(value),\"used_percentage\":14}}".utf8)
        let claude = try ClaudeContext.decode(raw)
        let antigravity = try AntigravityStatus.decode(raw)
        #expect(claude.windowTokens == nil && claude.usedPercent == 14)
        #expect(antigravity.windowTokens == nil && antigravity.usedPercent == 14)
    }
    let legacy = try JSONDecoder().decode(ContextSample.self, from: Data(#"{"usedPercent":12,"sampledAt":0}"#.utf8))
    #expect(legacy.windowTokens == nil)
}
