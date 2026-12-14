import ForeloopCore
import Foundation
import Testing

@Test func handoffIncludesOrderedProjectFilesAndRejectsEscapesAndCredentials() throws {
    let parent = URL.temporaryDirectory.appendingPathComponent("foreloop-handoff-\(UUID())", isDirectory: true)
    let root = parent.appendingPathComponent("Project", isDirectory: true)
    let docs = root.appendingPathComponent("docs", isDirectory: true)
    try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: root.appendingPathComponent(".git"), withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: parent) }
    let values = ["NOW.md": "Continue the fixture.", "PROJECT.md": "FIXTURE_TOKEN=fixture-secret\nProject notes.",
                  ".env": "Do not read this fixture.", ".git/config": "Private Git settings fixture."]
    for (path, contents) in values { try Data(contents.utf8).write(to: root.appendingPathComponent(path)) }
    let outside = parent.appendingPathComponent("Other.md")
    try Data("Outside-project fixture".utf8).write(to: outside)
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("Link.md"), withDestinationURL: outside)
    var registry = ProjectRegistry()
    let registration = registry.register(root)
    let project = try #require(registration)
    let paths = ["docs/NOW.md", "PROJECT.md", ".env", ".git/config", "../Other.md", "Link.md", "NOW.md"]
    let packet = try ProjectHandoff.prepare(project: project, from: "Claude", to: "Codex", paths: paths,
                                            branch: "main", workingTree: "Clean", notes: "Test the packet.",
                                            globalRules: "Use the local fixture.\nFIXTURE_TOKEN=handoff-global-secret")
    #expect(packet.sources.map(\.relativePath) == ["NOW.md", "PROJECT.md"])
    #expect(packet.omitted == [".env", ".git/config", "../Other.md", "Link.md"])
    #expect(packet.markdown.contains("Continue the fixture."))
    #expect(!packet.markdown.contains("fixture-secret"))
    #expect(packet.markdown.contains("Use the local fixture."))
    #expect(!packet.markdown.contains("handoff-global-secret"))
    #expect(!packet.markdown.contains("Outside-project fixture"))
    let folder = parent.appendingPathComponent("Handoffs")
    let first = try packet.save(in: folder)
    #expect(try String(contentsOf: first, encoding: .utf8) == packet.markdown)
    #expect(try packet.save(in: folder) == first)
}

@Test func longProjectStatusCarriesTheNextStepAndLatestReviewedSession() throws {
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let docs = root.appendingPathComponent("docs")
    try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    var registry = ProjectRegistry()
    let registration = registry.register(root)
    let project = try #require(registration)
    let history = String(repeating: "## Earlier review\nReviewed the résumé 🛠️\n", count: 2_000)
    let progress = """
    # Now
    Current task: restore the filters.
    \(history)
    ## Resume here
    Run the keyboard checks.
    ## Waiting on you
    Decide which filters to retain.
    FIXTURE_TOKEN=private-value
    ## Proof
    \(history)
    """
    try progress.write(to: docs.appendingPathComponent("NOW.md"), atomically: true, encoding: .utf8)
    try progress.write(to: root.appendingPathComponent("archive.md"), atomically: true, encoding: .utf8)
    try SessionSummary(agent: "Codex").save(reviewed: "Focus still jumps on Escape.", to: root)
    let files = ["docs/NOW.md", "archive.md"]
    let packet = try ProjectHandoff.prepare(project: project, from: "Codex", to: "Codex",
                                            paths: files, branch: nil, workingTree: nil, notes: "")
    #expect(packet.omitted == ["archive.md"])
    #expect(packet.fileContext.contains("Current task: restore the filters."))
    #expect(packet.fileContext.contains("Run the keyboard checks."))
    #expect(packet.fileContext.contains("Decide which filters to retain."))
    #expect(packet.fileContext.contains("Focus still jumps on Escape."))
    #expect(!packet.markdown.contains("private-value"))
    #expect(!packet.markdown.contains("\u{FFFD}"))
    #expect(packet.fileContext.utf8.count < 65_536)
    #expect(try ProjectContextCost(project: project, paths: files).byteCount == packet.fileContext.utf8.count)
}

@Test func longStatusPrefersCurrentProofAndSkipsHardLinkedContext() throws {
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    var registry = ProjectRegistry()
    let registration = registry.register(root)
    let project = try #require(registration)
    let log = "# Now\n## This week\nVerified release.\n## Proof\n"
        + String(repeating: "Older report.\n", count: 7_000) + "Obsolete decision."
    try log.write(to: root.appendingPathComponent("NOW.md"), atomically: true, encoding: .utf8)
    let hidden = root.appendingPathComponent(".env")
    try "private fixture".write(to: hidden, atomically: true, encoding: .utf8)
    try FileManager.default.linkItem(at: hidden, to: root.appendingPathComponent("public.md"))
    let packet = try ProjectHandoff.prepare(project: project, from: "Codex", to: "Codex",
                                            paths: ["docs/NOW.md", "public.md"], branch: nil, workingTree: nil, notes: "")
    #expect(packet.omitted == ["public.md"])
    #expect(packet.fileContext.contains("Verified release."))
    #expect(!packet.fileContext.contains("Obsolete decision."))
    #expect(!packet.fileContext.contains("private fixture"))
}
