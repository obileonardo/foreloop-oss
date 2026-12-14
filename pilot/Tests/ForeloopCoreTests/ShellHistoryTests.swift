import ForeloopCore
import Foundation
import Testing

@Test func shellHistoryFiltersAcrossProjectsAndSkipsCredentialLikeCommands() async throws {
    let root = URL.temporaryDirectory.appendingPathComponent("foreloop-history-\(UUID())", isDirectory: true)
    let other = root.appendingPathComponent("Other", isDirectory: true)
    try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let url = root.appendingPathComponent("ShellHistory.jsonl")
    let first = try #require(ShellHistory.entry(command: "git status --short", project: root.path, directory: root.path))
    let second = try #require(ShellHistory.entry(command: "git stash list", project: other.path, directory: other.path))
    try ShellHistory.append(first, to: url)
    try ShellHistory.append(second, to: url)
    #expect(try await ShellHistory.search(in: url, query: "gst") == [second, first])
    #expect(try await ShellHistory.search(in: url, query: "gst", project: root.path) == [first])
    #expect(ShellHistory.entry(command: " git status", project: root.path, directory: root.path) == nil)
    #expect(ShellHistory.entry(command: "export EXAMPLE_TOKEN=fixture", project: root.path, directory: root.path) == nil)
    #expect(ShellHistory.entry(command: "example --password fixture", project: root.path, directory: root.path) == nil)
}
