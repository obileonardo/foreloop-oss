import ForeloopCore
import Foundation
import Testing

@Test func agentRosterPersistsProfilesAndPreservesIdentityThroughChanges() throws {
    let folder = URL.temporaryDirectory.appendingPathComponent("foreloop-agents-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    var roster = AgentRoster()
    var draft = AgentProfile()
    draft.name = "Reviewer"
    draft.role = "Review changes"
    draft.avatar = .review
    draft.contextFiles = ["docs/PRD.md"]
    draft.permissions.writeFolders = ["docs/reviews"]
    draft.budgetPercent = 20
    let agent = try roster.save(draft)
    #expect(!agent.permissions.network && !agent.permissions.commit && !agent.permissions.push)
    let duplicated = try roster.duplicate(agent.id)
    let copy = try #require(duplicated)
    #expect(copy.id != agent.id && copy.name == "Reviewer Copy" && copy.permissions == agent.permissions)
    var update = agent
    update.name = "Project Reviewer"
    let edited = try roster.save(update)
    #expect(edited.id == agent.id && roster.profiles.count == 2)
    roster.archive(agent.id, archived: true)
    let url = folder.appendingPathComponent("Agents.json")
    try roster.write(to: url)
    let persisted = try AgentRoster.read(from: url)
    #expect(persisted == roster)
    #expect(persisted.profiles.first?.archivedAt != nil)
    roster.archive(agent.id, archived: false)
    #expect(roster.profiles.first?.archivedAt == nil)
}

@Test func agentRosterRejectsSecretsAndPathsOutsideTheProject() throws {
    var roster = AgentRoster()
    var draft = AgentProfile()
    draft.name = "Builder"
    draft.instructions = "FIXTURE_TOKEN=private-agent-value"
    #expect(throws: AgentRoster.ValidationError.self) { try roster.save(draft) }
    draft.instructions = "Keep the change local."
    draft.permissions.writeFolders = ["../Outside"]
    #expect(throws: AgentRoster.ValidationError.self) { try roster.save(draft) }
    #expect(roster.profiles.isEmpty)
}

@Test func legacyProfilesGainEditablePortraitsWithoutChangingTheirPermissions() throws {
    var agent = AgentProfile()
    agent.name = "Mira"
    agent.avatar = .review
    let old = try JSONEncoder().encode(agent)
    #expect(!String(decoding: old, as: UTF8.self).contains("portrait"))
    let legacy = try JSONDecoder().decode(AgentProfile.self, from: old)
    #expect(legacy.displayedPortrait.shape == .diamond)
    var roster = AgentRoster()
    agent.portrait = .init(shape: .star, eyes: .arcs, tint: "5dcaa1", blinks: false)
    let saved = try roster.save(agent)
    #expect(saved.portrait?.tint == "#5DCAA1")
    #expect(saved.permissions == legacy.permissions)
    let duplicate = try roster.duplicate(saved.id)
    let copy = try #require(duplicate)
    #expect(copy.displayedPortrait == saved.displayedPortrait)
    let data = try JSONEncoder().encode(roster)
    #expect(try JSONDecoder().decode(AgentRoster.self, from: data) == roster)
    agent.portrait?.tint = "invalid"
    #expect(throws: AgentRoster.ValidationError.self) { try roster.save(agent) }
}

@Test func bothPortraitGroupsRoundTripWithExistingProfiles() throws {
    let legacy = Data(##"{"shape":"diamond","eyes":"dots","tint":"#5DCAA1","blinks":false}"##.utf8)
    var portrait = try JSONDecoder().decode(AgentProfile.Portrait.self, from: legacy)
    #expect(portrait.person == nil)
    var agent = AgentProfile()
    agent.name = "Mira"
    agent.budgetPercent = 35
    agent.permissions.shell = true
    var roster = AgentRoster()
    for person in AgentProfile.Portrait.Person.allCases {
        portrait.person = person
        agent.portrait = portrait
        _ = try roster.save(agent)
        let data = try JSONEncoder().encode(roster)
        let restored = try JSONDecoder().decode(AgentRoster.self, from: data)
        #expect(restored.profiles == [agent])
    }
    portrait.person = nil
    #expect(portrait == AgentProfile.Portrait(shape: .diamond, eyes: .dots, tint: "#5DCAA1", blinks: false))
}

@Test func portraitStylesPreserveIdentityAndRoundTripByLayout() throws {
    var head = AgentProfile.Portrait(shape: .hexagon, eyes: .arcs, tint: "#63B9F2", blinks: false)
    for layout in WorkspaceLayout.allCases {
        #expect(head.treatment(for: layout) == .animal)
        let choices = AgentProfile.Portrait.Treatment.choices(for: layout)
        #expect(choices.count == 5 && Set(choices).count == 5)
        for choice in choices {
            head.select(choice, for: layout, preferredPerson: .bun)
            #expect(head.treatment(for: layout) == choice)
            #expect(head.person == (choice.isAnimal ? nil : .bun))
            #expect(head.shape == .hexagon && head.eyes == .arcs && !head.blinks && head.tint == "#63B9F2")
            let restored = try JSONDecoder().decode(AgentProfile.Portrait.self, from: JSONEncoder().encode(head))
            #expect(restored == head)
        }
        head.select(.animal, for: layout)
    }
    head.select(.wireframe, for: .workstation, preferredPerson: .beanie)
    head.select(.sculpture, for: .silo)
    head.select(.xray, for: .severance)
    head.select(.machine, for: .roadster)
    head.select(.pixel, for: .workstation)
    #expect(head.person == .beanie)
    #expect(WorkspaceLayout.allCases.map { head.treatment(for: $0) } == [.wireframe, .sculpture, .xray, .machine])
    head.select(.pixelAnimal, for: .silo)
    #expect(head.person == nil && head.treatment(for: .silo) == .pixelAnimal)
    #expect(head.treatment(for: .workstation) == .animal)
}
