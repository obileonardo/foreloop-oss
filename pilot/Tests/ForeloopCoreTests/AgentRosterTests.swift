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
            head.select(choice, for: layout)
            if !choice.isAnimal { head.person = .bun }
            #expect(head.treatment(for: layout) == choice)
            #expect(head.shown(in: layout).person == (choice.isAnimal ? nil : .bun))
            #expect(head.shape == .hexagon && head.eyes == .arcs && !head.blinks && head.tint == "#63B9F2")
            let restored = try JSONDecoder().decode(AgentProfile.Portrait.self, from: JSONEncoder().encode(head))
            #expect(restored == head)
        }
        head.select(.animal, for: layout)
    }
    head.select(.wireframe, for: .workstation)
    head.person = .beanie
    head.select(.sculpture, for: .silo)
    head.select(.xray, for: .severance)
    head.select(.machine, for: .roadster)
    head.select(.pixel, for: .workstation)
    #expect(head.person == .beanie)
    #expect(WorkspaceLayout.allCases.map { head.treatment(for: $0) } == [.wireframe, .sculpture, .xray, .machine])
    head.select(.pixelAnimal, for: .silo)
    #expect(head.shown(in: .silo).person == nil && head.treatment(for: .silo) == .pixelAnimal)
    // The other layouts keep their own choice, and the hair is there when Silo goes back to a person.
    #expect(head.treatment(for: .workstation) == .wireframe && head.treatment(for: .severance) == .xray && head.treatment(for: .roadster) == .machine)
    head.select(.cartoon, for: .silo)
    #expect(head.shown(in: .silo).person == .beanie)
}

@Test func portraitsSavedBeforeLayoutsHadTheirOwnKeepTheirLook() throws {
    func saved(_ person: String?, _ treatments: String) throws -> AgentProfile.Portrait {
        let person = person.map { ",\"person\":\"\($0)\"" } ?? ""
        let text = #"{"shape":"star","eyes":"dots","blinks":true,"treatments":{\#(treatments)}\#(person)}"#
        return try JSONDecoder().decode(AgentProfile.Portrait.self, from: Data(text.utf8))
    }
    // A person with an animal style left over from an earlier choice, and an animal with a person's style left over.
    var person = try saved("curls", #""workstation":"wireframe","silo":"pixelAnimal""#)
    let animal = try saved(nil, #""workstation":"wireframe","silo":"pixelAnimal""#)
    #expect(WorkspaceLayout.allCases.map { person.treatment(for: $0).isAnimal } == [false, false, false, false])
    #expect(person.treatment(for: .workstation) == .wireframe && person.treatment(for: .silo) == .cartoon)
    #expect(WorkspaceLayout.allCases.allSatisfy { animal.treatment(for: $0).isAnimal && animal.shown(in: $0).person == nil })
    #expect(animal.treatment(for: .silo) == .pixelAnimal)

    let before = WorkspaceLayout.allCases.map { person.treatment(for: $0) }
    person.select(.animal, for: .workstation)
    for (layout, style) in zip(WorkspaceLayout.allCases, before) where layout != .workstation {
        #expect(person.treatment(for: layout) == style && person.shown(in: layout).person == .curls)
    }
    person.select(.blueprint, for: .workstation)
    #expect(person.shown(in: .workstation).person == .curls)
}

@Test func oneDamagedAgentDoesNotHideTheOthersOrLoseItsEntry() throws {
    let folder = URL.temporaryDirectory.appendingPathComponent("foreloop-agents-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("Agents.json")
    var roster = AgentRoster()
    for name in ["Aster", "Iris", "Kit", "Rio"] {
        var agent = AgentProfile()
        agent.name = name
        _ = try roster.save(agent)
    }
    try roster.write(to: url)
    func entries() throws -> [NSDictionary] {
        let file = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        return try #require(file?["profiles"] as? [NSDictionary])
    }
    // A value a newer version could add, a field that is missing, and a name that is used twice.
    var saved = try entries().map { try #require($0 as? [String: Any]) }
    saved[0]["avatar"] = "architect"
    saved[0]["notes"] = ["kept": true]
    saved[1]["permissions"] = nil
    saved[1]["name"] = nil
    saved[3]["name"] = "kit"
    try JSONSerialization.data(withJSONObject: ["profiles": saved]).write(to: url)

    var read = try AgentRoster.read(from: url)
    #expect(read.profiles.map(\.name) == ["Kit"])
    #expect(read.damaged.map(\.name) == ["Aster", "#2", "kit"])
    var nova = AgentProfile()
    nova.name = "Nova"
    _ = try read.save(nova)
    try read.write(to: url)
    let after = try entries()
    #expect(after.count == 5)
    for index in [0, 1, 3] { #expect(after[index] == saved[index] as NSDictionary) }
    let again = try AgentRoster.read(from: url)
    #expect(again == read && again.profiles.map(\.name) == ["Kit", "Nova"])

    try Data("{\"profiles\": [".utf8).write(to: url)
    #expect(throws: (any Error).self) { try AgentRoster.read(from: url) }
}

@Test func aLongNameIsCountedInLettersAndSaysSo() throws {
    var roster = AgentRoster()
    var agent = AgentProfile()
    agent.name = String(repeating: "設", count: 60)
    agent.role = String(repeating: "計", count: 60)
    let saved = try roster.save(agent)
    let copy = try #require(try roster.duplicate(saved.id))
    #expect(copy.name == agent.name + " Copy")
    agent.name = String(repeating: "設", count: 129)
    #expect(throws: AgentRoster.ValidationError.nameTooLong) { try roster.save(agent) }
    agent.name = "Designer"
    agent.role = String(repeating: "計", count: 129)
    #expect(throws: AgentRoster.ValidationError.roleTooLong) { try roster.save(agent) }
    #expect(AgentRoster.ValidationError.nameTooLong.localizedDescription.contains("too long"))
}

@Test func contextFilesMissingFromTheProjectAreNamed() throws {
    let folder = URL.temporaryDirectory.appendingPathComponent("foreloop-context-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: folder.appendingPathComponent("docs"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try Data().write(to: folder.appendingPathComponent("docs/PRD.md"))
    #expect(AgentProfile.missing(["docs/PRD.md", "docs", "", "Docs2/Missing.md"], in: folder) == ["Docs2/Missing.md"])
}

@Test("A face's own colour stays visible on its plate in every theme")
func portraitTintStaysVisible() throws {
    for tint in ["#000000", "#10204A", "#615FF1", "#888888", "#76D790", "#FFFFFF"] {
        let face = AgentProfile.Portrait(tint: tint)
        let dark = try #require(face.visibleTint(onDark: true)), light = try #require(face.visibleTint(onDark: false))
        #expect(try #require(ContrastChecker.relativeLuminance(hex: dark)) >= 0.14, "\(tint)")
        #expect(try #require(ContrastChecker.relativeLuminance(hex: light)) <= 0.451, "\(tint)")
    }
    #expect(AgentProfile.Portrait(tint: "#76D790").visibleTint(onDark: true) == "#76D790")
    // Colours that all needed help still differ from each other.
    for dark in [true, false] {
        let steps = ["#000000", "#888888", "#FFFFFF"].compactMap {
            AgentProfile.Portrait(tint: $0).visibleTint(onDark: dark).flatMap(ContrastChecker.relativeLuminance(hex:))
        }
        try #require(steps.count == 3)
        #expect(steps[1] > steps[0] * 1.5 && steps[2] > steps[1] * 1.5, "\(steps)")
    }
    #expect(AgentProfile.Portrait().visibleTint(onDark: true) == nil)
}

@Test("A tab takes its name from the program, never from a folder, a host, the CLI itself or a secret")
func tabProgramNames() {
    func name(_ title: String) -> String? { TerminalTab.program(inTitle: title, ignoring: ["Claude Code", "claude"]) }
    #expect(name("npm run dev") == "npm run dev")
    #expect(name("\u{2733} Fix the sign-in page") == "Fix the sign-in page")
    #expect(name("NODE_ENV=test PORT=3 vitest --run") == "vitest --run")
    for title in ["", "  ", "~/Projects/Foreloop", "/usr/local", "\u{2026}/a/b", "elvis@studio: ~", "\u{2733} Claude Code", "claude"] {
        #expect(name(title) == nil, "\(title)")
    }
    #expect(name("curl -H 'Authorization: Bearer sk-ant-api03-abcdefghijklmnopqrstuvwxyz0123456789'") == nil)
}
