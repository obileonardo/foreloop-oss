import ForeloopCore
import Foundation
import Testing

@Test func terminalLinkResolvesLocalPathsAndRejectsUnsafeSchemes() throws {
    let root = URL.temporaryDirectory.appendingPathComponent("foreloop-links-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("Source File.swift")
    try Data().write(to: file)
    #expect(TerminalLink.resolve("./Source File.swift:22:4", relativeTo: root.path) == .file(file.resolvingSymlinksInPath()))
    #expect(TerminalLink.resolve(file.absoluteString, relativeTo: root.path) == .file(file.resolvingSymlinksInPath()))
    #expect(TerminalLink.resolve("https://example.invalid/docs", relativeTo: root.path) == .browser(URL(string: "https://example.invalid/docs")!))
    #expect(TerminalLink.resolve("file://example.invalid/etc/hosts", relativeTo: root.path) == nil)
    #expect(TerminalLink.resolve("ssh://example.invalid/", relativeTo: root.path) == nil)
    #expect(TerminalLink.resolve("https://fixture:credential@example.invalid/", relativeTo: root.path) == nil)
    #expect(TerminalLink.resolve("~/.ssh", relativeTo: root.path) == nil)
}
