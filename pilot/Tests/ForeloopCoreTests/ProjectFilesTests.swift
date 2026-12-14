import ForeloopCore
import Foundation
import Testing

@Test func projectFilesBrowseSubfoldersAndExcludeProtectedOrRedirectedEntries() throws {
    let folder = URL.temporaryDirectory.appendingPathComponent("foreloop-files-\(UUID())", isDirectory: true)
    let project = folder.appendingPathComponent("Project", isDirectory: true)
    let docs = project.appendingPathComponent("docs", isDirectory: true)
    try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let readme = project.appendingPathComponent("Read Me.md")
    let outside = folder.appendingPathComponent("Outside.md")
    for url in [readme, outside, docs.appendingPathComponent("Notes.md"), project.appendingPathComponent(".env")] {
        try "fixture\n".write(to: url, atomically: true, encoding: .utf8)
    }
    try FileManager.default.createSymbolicLink(at: project.appendingPathComponent("Outside Link.md"), withDestinationURL: outside)
    var registry = ProjectRegistry()
    let registration = registry.register(project)
    let registered = try #require(registration)
    let browser = try ProjectFiles(project: registered)
    let rootPaths = try browser.children().map(\.relativePath)
    let childPaths = try browser.children(in: "docs").map(\.relativePath)
    #expect(rootPaths == ["docs", "Read Me.md"])
    #expect(childPaths == ["docs/Notes.md"])
    #expect(browser.entry(at: "../Outside.md") == nil)
    #expect(browser.entry(at: "Outside Link.md") == nil)
    #expect(browser.entry(at: ".env") == nil)
    let original = try #require(browser.entry(at: "Read Me.md"))
    try "replacement\n".write(to: readme, atomically: true, encoding: .utf8)
    #expect(browser.entry(at: "Read Me.md") != original)
}
