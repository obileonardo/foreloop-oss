import ForeloopCore
import Foundation
import Testing

@Test func workMethodProjectPlansBySizeAndPreservesAnExistingFolder() throws {
    let parent = URL.temporaryDirectory.appendingPathComponent("foreloop-work-method-\(UUID())", isDirectory: true)
    let method = parent.appendingPathComponent("templates", isDirectory: true)
    let templates = method.appendingPathComponent("core/templates", isDirectory: true)
    try FileManager.default.createDirectory(at: templates, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: parent) }
    try #"""
    {"sizes":["tiny","large"],"stages":[{"id":"01-ground","sizes":["tiny","large"]},{"id":"04-taste","sizes":["large"]}],
    "files":{"PROJECT.md":"tiny","docs/canon.md":"large"},"conditional":{}}
    """#.write(to: method.appendingPathComponent("core/stages.json"), atomically: true, encoding: .utf8)
    try "# {{name}}\n{{outcome}}\n{{stage_rows}}\n".write(to: templates.appendingPathComponent("PROJECT.md"), atomically: true, encoding: .utf8)
    try "# Design for {{name}}\n".write(to: templates.appendingPathComponent("canon.md"), atomically: true, encoding: .utf8)
    var draft = WorkMethodProject.Draft()
    draft.name = "Fixture Project"
    draft.outcome = "Use a local template."
    draft.size = .tiny
    let tiny = try WorkMethodProject.prepare(draft, templates: method)
    #expect(tiny.documents.map(\.path) == ["PROJECT.md"])
    #expect(tiny.documents.first?.text.contains("| 04 | taste | no | skipped |") == true)
    draft.size = .large
    let plan = try WorkMethodProject.prepare(draft, templates: method)
    #expect(plan.documents.map(\.path) == ["PROJECT.md", "docs/canon.md"])
    let created = try WorkMethodProject.create(plan, in: parent)
    #expect(try String(contentsOf: created.appendingPathComponent("docs/canon.md"), encoding: .utf8) == "# Design for Fixture Project\n")
    #expect(throws: WorkMethodProject.TemplateError.existingFolder) { try WorkMethodProject.create(tiny, in: parent) }
    #expect(FileManager.default.fileExists(atPath: created.appendingPathComponent("docs/canon.md").path))
    let seats = method.appendingPathComponent("core/seats", isDirectory: true)
    try FileManager.default.createDirectory(at: seats, withIntermediateDirectories: true)
    try "# QA engineer\n\nVerify the local fixture.\n".write(to: seats.appendingPathComponent("qa-engineer.md"),
                                                               atomically: true, encoding: .utf8)
    let listed = try WorkMethodProject.seats(in: method)
    #expect(listed.count == 1)
    #expect(listed.first?.draft.instructions.contains("Verify the local fixture.") == true)
    #expect(listed.first?.draft.avatar == .review)
    #expect(listed.first?.draft.permissions.network == false)
}
