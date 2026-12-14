import ForeloopCore
import Foundation
import Testing

@Test func skillLibraryGroupsAliasesAndShowsTheCanonicalMarkdown() throws {
    let folder = URL.temporaryDirectory.appendingPathComponent("foreloop-skills-\(UUID())", isDirectory: true)
    let shared = folder.appendingPathComponent("shared")
    let claude = folder.appendingPathComponent("claude")
    let skill = shared.appendingPathComponent("example")
    let privateSkill = folder.appendingPathComponent("Secrets.noindex/private")
    for path in [skill, claude, privateSkill] { try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true) }
    defer { try? FileManager.default.removeItem(at: folder) }
    let source = "---\nname: fixture-skill\ndescription: \"Works with Project A: locally.\"\n---\n# Fixture\nFIXTURE_TOKEN=outside-the-preview\n"
    try source.write(to: skill.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
    try "# Skip protected files\n".write(to: privateSkill.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
    try FileManager.default.createSymbolicLink(at: claude.appendingPathComponent("alias"), withDestinationURL: skill)
    try FileManager.default.createSymbolicLink(at: shared.appendingPathComponent("private"), withDestinationURL: privateSkill)
    let roots = [SkillLibrary.Root(url: shared, label: "Project", project: "Project A"),
                 SkillLibrary.Root(url: claude, label: "Claude Code")]
    let found = try SkillLibrary.scan(roots)
    let result = try #require(found.first)
    #expect(found.count == 1)
    #expect(result.name == "fixture-skill")
    #expect(result.summary == "Works with Project A: locally.")
    #expect(result.locations.map(\.label) == ["Project", "Claude Code"])
    #expect(result.locations.first?.project == "Project A")
    let contents = try SkillLibrary.markdown(for: result)
    #expect(contents.contains("# Fixture"))
    #expect(!contents.contains("outside-the-preview"))
}

@Test func skillLinksOnlyRemoveForeloopLinksAndPreserveTheOriginalSkill() throws {
    let folder = URL.temporaryDirectory.appendingPathComponent("foreloop-skill-links-\(UUID())", isDirectory: true)
    let source = folder.appendingPathComponent("skills/review")
    let claude = folder.appendingPathComponent(".claude/skills")
    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: claude, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let original = source.appendingPathComponent("SKILL.md")
    try "# Review\n".write(to: original, atomically: true, encoding: .utf8)
    var registry = ProjectRegistry()
    let registration = registry.register(folder)
    let project = try #require(registration)
    let roots = [SkillLibrary.Root(url: folder.appendingPathComponent("skills"), label: "Project")]
    let found = try SkillLibrary.scan(roots)
    let skill = try #require(found.first)
    let handMade = claude.appendingPathComponent("review")
    try FileManager.default.createSymbolicLink(atPath: handMade.path, withDestinationPath: "../../skills/review")
    #expect(try SkillLinks.status(skill, target: .claude, project: project) == .existing)
    try SkillLinks.unlink(skill, target: .claude, project: project)
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: handMade.path) == "../../skills/review")

    try SkillLinks.link(skill, target: .shared, project: project)
    let link = folder.appendingPathComponent(SkillLinks.destination(for: skill, target: .shared))
    #expect(try SkillLinks.status(skill, target: .shared, project: project) == .managed)
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == "../../skills/review")
    try SkillLinks.link(skill, target: .shared, project: project)
    try SkillLinks.unlink(skill, target: .shared, project: project)
    #expect(try SkillLinks.status(skill, target: .shared, project: project) == .unlinked)
    #expect(try String(contentsOf: original, encoding: .utf8) == "# Review\n")

    let protected = folder.appendingPathComponent(".gemini")
    try FileManager.default.createSymbolicLink(at: protected, withDestinationURL: claude)
    #expect(throws: (any Error).self) { try SkillLinks.link(skill, target: .gemini, project: project) }
}
