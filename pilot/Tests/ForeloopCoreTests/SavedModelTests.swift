import Testing
@testable import ForeloopCore

@Test func savedModelDirectoryRespectsProviderArchiveAndSearch() {
    var a = AgentProfile()
    a.name = "Writer"
    a.model = " Local 10 "
    var b = a
    b.name = "Reviewer"
    b.model = "Local 10"
    var archived = a
    archived.archivedAt = .now
    archived.model = "Old"
    var other = a
    other.platformID = "claude"
    other.model = "Other"
    var small = a
    small.model = "Local 2"
    let profiles = [b, other, archived, a, AgentProfile(), small]
    let options = SavedModel.list(profiles, platform: "codex", matching: "")
    #expect(options.map(\.name) == ["Local 2", "Local 10"])
    #expect(options.last?.agents == ["Reviewer", "Writer"])
    #expect(SavedModel.list(profiles, platform: "codex", matching: " review ").map(\.name) == ["Local 10"])
    #expect(SavedModel.list(profiles, platform: "claude", matching: "local").isEmpty)
    #expect(SavedModel.list(profiles, platform: "claude", matching: "other").count == 1)
}
