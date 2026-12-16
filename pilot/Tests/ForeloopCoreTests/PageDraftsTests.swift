import ForeloopCore
import Foundation
import Testing

private func agent(_ name: String) -> AgentProfile {
    var agent = AgentProfile()
    agent.name = name
    agent.contextFiles = ["docs/PRD.md"]
    agent.budgetPercent = 20
    return agent
}

@Test func unsavedAgentEditsSurviveEveryWayOutOfTheEditor() {
    let first = agent("Reviewer"), second = agent("Builder")
    var drafts = AgentDrafts()
    #expect(drafts.last == nil)
    var edit = drafts.open(first)
    #expect(edit == AgentDraft(first) && edit.contextPaths == "docs/PRD.md" && edit.budget == "20")
    edit.profile.instructions = "Read the whole file first."
    edit.budget = "2x"
    drafts.keep(edit, for: first)

    // Another agent, a new agent and the copy Duplicate opens each have their own draft.
    #expect(drafts.open(second) == AgentDraft(second))
    var fresh = drafts.open(nil)
    fresh.profile.name = "Half a name"
    drafts.keep(fresh, for: nil)
    #expect(drafts.last == .some(nil))
    #expect(drafts.open(first) == edit && drafts.last == .some(first.id))
    #expect(drafts.open(nil) == fresh)
    #expect(drafts.draft(second.id) == nil)
}

@Test func aDraftEndsWhenItIsSavedDiscardedOrPutBack() {
    let saved = agent("Reviewer")
    var drafts = AgentDrafts()
    var edit = drafts.open(saved)
    edit.profile.role = "Reads changes"
    drafts.keep(edit, for: saved)
    #expect(drafts.draft(saved.id) == edit)
    edit.profile.role = ""
    drafts.keep(edit, for: saved)
    #expect(drafts.draft(saved.id) == nil)

    edit.profile.role = "Reads changes"
    drafts.keep(edit, for: saved)
    drafts.discard(saved.id)
    #expect(drafts.open(saved) == AgentDraft(saved))

    // Archiving changes the saved agent and is not an edit. Neither is the new ID an empty form starts with.
    var archived = saved
    archived.archivedAt = .now
    #expect(!AgentDraft(saved).differs(from: archived) && !AgentDraft().differs(from: nil))
}

@Test func aChannelForgetsOnlyTheTextItSent() {
    let channel = UUID(), other = UUID()
    var draft = ChannelDraft()
    (draft.creating, draft.name, draft.members, draft.lead) = (true, "Release", [channel], channel)
    draft.tasks = [channel: "Check the build", other: "Later"]
    draft.notes = [channel: "Edited while sending"]
    draft.sent("Check the build", in: channel, asNote: false)
    draft.sent("First wording", in: channel, asNote: true)
    #expect(draft.tasks == [other: "Later"] && draft.notes == [channel: "Edited while sending"])
    draft.clearForm()
    #expect(!draft.creating && draft.name.isEmpty && draft.members.isEmpty && draft.lead == nil && draft.tasks == [other: "Later"])
}

@Test("A dealt face is new to the team and is not an edit until another is chosen")
func dealtFaces() {
    var worn: [AgentProfile.Portrait] = []
    for _ in AgentProfile.Portrait.Shape.allCases {
        let face = AgentProfile.Portrait.dealt(beside: worn)
        #expect(!worn.contains { $0.shape == face.shape })
        worn.append(face)
    }
    var agent = AgentProfile()
    agent.portrait = worn[2]
    var draft = AgentDraft(agent)
    draft.dealt = worn[2]
    #expect(!draft.differs(from: nil))
    draft.profile.portrait?.eyes = .arcs
    #expect(draft.differs(from: nil))
}
