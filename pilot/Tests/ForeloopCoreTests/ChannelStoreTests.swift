import ForeloopCore
import Foundation
import SQLite3
import Testing

@Test func channelsPersistMembersAssignmentsAndTaskStatesByProject() throws {
    let parent = URL.temporaryDirectory.appendingPathComponent("foreloop-channels-\(UUID())", isDirectory: true)
    let one = parent.appendingPathComponent("One")
    let two = parent.appendingPathComponent("Two")
    for dir in [one, two] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    defer { try? FileManager.default.removeItem(at: parent) }
    var registry = ProjectRegistry()
    let first = registry.register(one)
    let second = registry.register(two)
    let project = try #require(first)
    let other = try #require(second)
    let database = parent.appendingPathComponent("Channels.sqlite")
    let store = ChannelStore(url: database)
    let channel = try store.create(name: "Daily work", for: project)
    _ = try store.create(name: "Daily work", for: other)
    #expect(throws: ChannelStore.StoreError.self) { try store.create(name: "DAILY WORK", for: project) }
    var roster = AgentRoster()
    var draft = AgentProfile()
    draft.name = "Builder"
    let builder = try roster.save(draft)
    draft = AgentProfile()
    draft.name = "Project Reviewer"
    let reviewer = try roster.save(draft)
    try store.setMember(builder.id, in: channel, included: true)
    try store.setMember(reviewer.id, in: channel, included: true)
    try store.claim("Sources", for: builder.id, in: channel)
    #expect(throws: ChannelStore.StoreError.self) {
        try store.claim("sources/Workspace.swift", for: reviewer.id, in: channel)
    }
    #expect(throws: ChannelStore.StoreError.self) {
        try store.claim("../outside", for: reviewer.id, in: channel)
    }
    let claims = try store.fileOwners(in: channel)
    let owner = try #require(claims.first)
    #expect(owner.agentID == builder.id && owner.path == "Sources")
    try store.release(owner, in: channel)
    try store.claim("Sources/Workspace.swift", for: reviewer.id, in: channel)
    try store.post("Deliver the fixture. @Builder Build the view. @Project-Reviewer Review the view.", to: channel, roster: roster)
    let tickets = try store.tickets(in: channel)
    #expect(tickets.map(\.agentID) == [nil, builder.id, reviewer.id])
    #expect(tickets.map(\.text) == ["Deliver the fixture.", "Build the view.", "Review the view."])
    let review = try #require(tickets.last)
    try store.setState(.built, for: review, in: channel)
    try store.setMember(reviewer.id, in: channel, included: false)
    #expect(throws: ChannelStore.StoreError.self) {
        try store.post("@Builder Test again. @Project-Reviewer Review again.", to: channel, roster: roster)
    }
    let reopened = ChannelStore(url: database)
    #expect(try reopened.tickets(in: channel).count == 3)
    #expect(try reopened.tickets(in: channel).last?.state == .built)
    #expect(try reopened.channels(for: project) == [channel])
    #expect(try reopened.members(in: channel) == [builder.id])
    #expect(try reopened.fileOwners(in: channel).first?.agentID == reviewer.id)
}

@Test func channelRunHistoryKeepsRetriesAndPaginatesWithinTheChannel() throws {
    let root = URL.temporaryDirectory.appendingPathComponent("foreloop-run-history-\(UUID())", isDirectory: true)
    let checkout = root.appendingPathComponent("Checkout", isDirectory: true)
    try FileManager.default.createDirectory(at: checkout, withIntermediateDirectories: true)
    try channelClaimsFixtureCheckout(root: root, checkout: checkout, branch: "review")
    defer { try? FileManager.default.removeItem(at: root) }
    var registry = ProjectRegistry()
    let registered = registry.register(root)
    let project = try #require(registered)
    let sibling = root.appendingPathComponent("Another project", isDirectory: true)
    try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: false)
    let registeredSibling = registry.register(sibling)
    let otherProject = try #require(registeredSibling)
    let database = root.appendingPathComponent("Channels.sqlite")
    let store = ChannelStore(url: database)
    let channel = try store.create(name: "Review", for: project)
    let other = try store.create(name: "Other work", for: project)
    var roster = AgentRoster()
    var draft = AgentProfile()
    draft.name = "Reviewer"
    let agent = try roster.save(draft)
    try store.setMember(agent.id, in: channel, included: true)
    try store.post("@Reviewer Check the fixture.", to: channel, roster: roster)
    try store.recordWorktree(for: agent.id, folder: checkout, branch: "review", in: channel)
    let ticket = try #require(store.tickets(in: channel).first)
    let worktree = try #require(store.worktrees(in: channel).first)
    let events = Data("""
        {"type":"item.completed","item":{"type":"agent_message","text":"Earlier result."}}
        {"type":"turn.completed","usage":{"input_tokens":9007199254740993,"cached_input_tokens":10,"output_tokens":23}}
        """.utf8)
    let result = try #require(ManagedChannelResult.decodeCodexEvents(events))

    let unrelated = try store.create(name: "Other activity", for: project)
    #expect(try store.lastResults(in: channel).isEmpty)
    let attempts = (0..<22).map { _ in UUID() }
    for (index, id) in attempts.enumerated() {
        try store.beginRun(id, ticket: ticket, worktree: worktree, in: channel)
        if index == 0 {
            #expect(throws: ChannelStore.StoreError.self) { try store.beginRun(UUID(), ticket: ticket, worktree: worktree, in: channel) }
        }
        try store.finishRun(id, in: channel, result: index == 0 ? result : nil)
    }
    let reopened = ChannelStore(url: database)
    let latest = try reopened.latestRuns(in: channel)
    #expect(latest[ticket.id]?.id == attempts.last && latest[ticket.id]?.state == .failed)
    let firstPage = try reopened.runHistory(in: channel)
    #expect(firstPage.runs.map(\.id) == Array(attempts.reversed().prefix(20)))
    let cursor = try #require(firstPage.nextCursor)
    let successful = try #require(store.lastResults(in: channel)[agent.id])
    #expect(successful.id == attempts.first)
    #expect(successful.reply == result.reply)
    #expect(successful.usage == result.usage)
    #expect(try store.lastResults(in: unrelated).isEmpty)
    let newAttempt = UUID()
    try store.beginRun(newAttempt, ticket: ticket, worktree: worktree, in: channel)
    #expect(try store.lastResults(in: channel)[agent.id]?.id == successful.id)
    let olderPage = try reopened.runHistory(in: channel, before: cursor)
    #expect(olderPage.runs.map(\.id) == Array(attempts.prefix(2).reversed()))
    #expect(olderPage.nextCursor == nil)
    #expect(olderPage.runs.last?.reply == "Earlier result.")
    #expect(olderPage.runs.last?.usage == result.usage)
    #expect(try reopened.runHistory(in: other).runs.isEmpty)
    #expect(try reopened.runHistory(in: other, before: cursor).runs.isEmpty)
    try store.finishRun(newAttempt, in: channel, result: nil)
    let projectRuns = try reopened.recentRuns(for: project)
    #expect(projectRuns.count == 23 && projectRuns.first?.agentID == agent.id && projectRuns.first?.task == ticket.text)
    #expect(try reopened.recentRuns(for: otherProject).isEmpty)

    var reviewerDraft = AgentProfile()
    reviewerDraft.name = "Second reviewer"
    let reviewer = try roster.save(reviewerDraft)
    try store.setMember(reviewer.id, in: channel, included: true)
    try store.claim("Checkout", for: reviewer.id, in: channel)
    var applied = false
    #expect(throws: ChannelStore.StoreError.self) {
        try store.withEditAssignment(ticket, worktree: worktree, in: channel, paths: ["Checkout/File.txt"]) { applied = true }
    }
    #expect(!applied)
    try store.setMember(agent.id, in: channel, included: false)
    #expect(throws: ChannelStore.StoreError.self) {
        try store.withEditAssignment(ticket, worktree: worktree, in: channel, paths: ["File.txt"]) { applied = true }
    }
    #expect(!applied)
}

@Test func managedEditStateIsRecordedAndAppliedOnlyFromAPendingProposal() throws {
    let root = URL.temporaryDirectory.appendingPathComponent("foreloop-edit-state-\(UUID())", isDirectory: true)
    let checkout = root.appendingPathComponent("Checkout", isDirectory: true)
    try FileManager.default.createDirectory(at: checkout, withIntermediateDirectories: true)
    try channelClaimsFixtureCheckout(root: root, checkout: checkout, branch: "builder")
    defer { try? FileManager.default.removeItem(at: root) }
    var registry = ProjectRegistry()
    let registered = registry.register(root)
    let project = try #require(registered)
    let database = root.appendingPathComponent("Channels.sqlite")

    // A database written before edit states existed keeps its runs and gains the new columns.
    var legacy: OpaquePointer?
    #expect(sqlite3_open(database.path, &legacy) == SQLITE_OK)
    #expect(sqlite3_exec(legacy, """
        CREATE TABLE channel_runs (
            id TEXT PRIMARY KEY, channel TEXT NOT NULL, ticket TEXT NOT NULL, agent TEXT NOT NULL, owner_pid INTEGER NOT NULL,
            started REAL NOT NULL, state TEXT NOT NULL, reply TEXT, input_tokens INTEGER, cached_tokens INTEGER,
            output_tokens INTEGER)
        """, nil, nil, nil) == SQLITE_OK)
    sqlite3_close(legacy)

    let store = ChannelStore(url: database)
    let channel = try store.create(name: "Edits", for: project)
    var roster = AgentRoster()
    var draft = AgentProfile()
    draft.name = "Builder"
    let agent = try roster.save(draft)
    try store.setMember(agent.id, in: channel, included: true)
    try store.post("@Builder Revise the fixture.", to: channel, roster: roster)
    try store.recordWorktree(for: agent.id, folder: checkout, branch: "builder", in: channel)
    let ticket = try #require(store.tickets(in: channel).first)
    let worktree = try #require(store.worktrees(in: channel).first)
    let result = try #require(ManagedChannelResult.decodeCodexEvents(Data("""
        {"type":"item.completed","item":{"type":"agent_message","text":"Updated the file."}}
        {"type":"turn.completed","usage":{"input_tokens":12,"cached_input_tokens":0,"output_tokens":5}}
        """.utf8)))
    let path = "Sources/Edit.txt"

    func run(_ edit: ChannelStore.Run.EditState?, result: ManagedChannelResult? = result) throws -> UUID {
        let id = UUID()
        try store.beginRun(id, ticket: ticket, worktree: worktree, in: channel, paths: edit == nil ? [] : [path])
        try store.finishRun(id, in: channel, result: result, edit: edit.map { .init(path: path, state: $0) })
        return id
    }
    func edit(_ id: UUID) throws -> ChannelStore.Run.Edit? {
        let history = try store.runHistory(in: channel)
        return history.runs.first { $0.id == id }?.edit
    }

    // Finishing a run can only record a proposal or no change, never an applied edit.
    let early = UUID()
    try store.beginRun(early, ticket: ticket, worktree: worktree, in: channel)
    #expect(throws: ChannelStore.StoreError.self) {
        try store.finishRun(early, in: channel, result: result, edit: .init(path: path, state: .applied))
    }
    try store.finishRun(early, in: channel, result: result)
    #expect(try edit(early) == nil)

    // A failed run records no edit, and a run without a proposal can't be applied.
    #expect(try edit(run(.proposed, result: nil)) == nil)
    let unchanged = try run(.unchanged)
    var writes = 0
    #expect(throws: ChannelStore.StoreError.self) {
        try store.applyEdit(unchanged, ticket: ticket, worktree: worktree, in: channel, paths: [path]) { writes += 1 }
    }
    let unchangedState = try edit(unchanged)?.state
    #expect(writes == 0 && unchangedState == .unchanged)

    // A proposal stays pending until applied, and only once.
    let proposed = try run(.proposed)
    #expect(try edit(proposed) == .init(path: path, state: .proposed))
    #expect(try store.lastResults(in: channel)[agent.id]?.edit == .init(path: path, state: .proposed))
    #expect(try store.recentRuns(for: project).first { $0.id == proposed }?.edit?.state == .proposed)
    #expect(throws: ChannelStore.StoreError.self) {
        try store.applyEdit(proposed, ticket: ticket, worktree: worktree, in: channel, paths: ["Sources/Other.txt"]) { writes += 1 }
    }
    struct WriteFailed: Error {}
    #expect(throws: WriteFailed.self) {
        try store.applyEdit(proposed, ticket: ticket, worktree: worktree, in: channel, paths: [path]) { throw WriteFailed() }
    }
    #expect(try edit(proposed)?.state == .proposed)
    try store.applyEdit(proposed, ticket: ticket, worktree: worktree, in: channel, paths: [path]) { writes += 1 }
    let appliedState = try edit(proposed)?.state
    #expect(writes == 1 && appliedState == .applied)
    #expect(try store.lastResults(in: channel)[agent.id]?.edit == .init(path: path, state: .applied))
    #expect(throws: ChannelStore.StoreError.self) {
        try store.applyEdit(proposed, ticket: ticket, worktree: worktree, in: channel, paths: [path]) { writes += 1 }
    }
    #expect(throws: ChannelStore.StoreError.self) { try store.resolveEdit(proposed, in: channel, as: .declined) }
    let stillApplied = try edit(proposed)?.state
    #expect(writes == 1 && stillApplied == .applied)

    // Decline and failure are recorded once, and an applied state can't be set through resolution.
    let declined = try run(.proposed)
    #expect(throws: ChannelStore.StoreError.self) { try store.resolveEdit(declined, in: channel, as: .applied) }
    try store.resolveEdit(declined, in: channel, as: .declined)
    #expect(try edit(declined)?.state == .declined)
    let failed = try run(.proposed)
    try store.resolveEdit(failed, in: channel, as: .notApplied)
    #expect(try edit(failed)?.state == .notApplied)

    // Another agent's overlapping claim blocks the write.
    let blocked = try run(.proposed)
    var otherDraft = AgentProfile()
    otherDraft.name = "Reviewer"
    let other = try roster.save(otherDraft)
    try store.setMember(other.id, in: channel, included: true)
    try store.claim("Sources", for: other.id, in: channel)
    #expect(throws: ChannelStore.StoreError.self) {
        try store.applyEdit(blocked, ticket: ticket, worktree: worktree, in: channel, paths: [path]) { writes += 1 }
    }
    let blockedState = try edit(blocked)?.state
    #expect(writes == 1 && blockedState == .proposed)

    // A proposal from a session that has ended can no longer be applied and reads as expired.
    let exited = Process()
    exited.executableURL = URL(fileURLWithPath: "/usr/bin/true")
    try exited.run()
    exited.waitUntilExit()
    var handle: OpaquePointer?
    #expect(sqlite3_open(database.path, &handle) == SQLITE_OK)
    #expect(sqlite3_exec(handle, "UPDATE channel_runs SET owner_pid = \(exited.processIdentifier) WHERE id = '\(blocked.uuidString)'",
                         nil, nil, nil) == SQLITE_OK)
    sqlite3_close(handle)
    #expect(try store.recentRuns(for: project).first { $0.id == blocked }?.edit?.state == .expired)
    #expect(try edit(blocked)?.state == .expired)
    #expect(throws: ChannelStore.StoreError.self) { try store.resolveEdit(blocked, in: channel, as: .declined) }

    // A multi-file proposal round-trips its paths in order and applies only with the same set.
    for owner in try store.fileOwners(in: channel) where owner.agentID == other.id { try store.release(owner, in: channel) }
    let pair = ["Sources/A.txt", "Docs/B.txt"]
    let multi = UUID()
    try store.beginRun(multi, ticket: ticket, worktree: worktree, in: channel, paths: pair)
    try store.finishRun(multi, in: channel, result: result, edit: .init(paths: pair, state: .proposed))
    let stored = try edit(multi)
    #expect(stored == .init(paths: pair, state: .proposed) && stored?.label == "2 files: Sources/A.txt, Docs/B.txt")
    #expect(throws: ChannelStore.StoreError.self) {
        try store.applyEdit(multi, ticket: ticket, worktree: worktree, in: channel, paths: [pair[0]]) { writes += 1 }
    }
    try store.applyEdit(multi, ticket: ticket, worktree: worktree, in: channel, paths: pair) { writes += 1 }
    let multiState = try edit(multi)?.state
    #expect(writes == 2 && multiState == .applied)
}

@Test func createChannelWithSelectedTeamAndOptionalLead() throws {
    let root = URL.temporaryDirectory.appendingPathComponent("team-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    var registry = ProjectRegistry()
    let registered = registry.register(root)
    let project = try #require(registered)
    let store = ChannelStore(url: root.appendingPathComponent("team.sqlite"))
    var roster = AgentRoster()
    let team = try (1...4).map { index in
        var profile = AgentProfile()
        profile.name = "Member\(index)"
        return try roster.save(profile)
    }
    let ids = Set(team.map(\.id))
    let lead = team[0].id
    #expect(throws: ChannelStore.StoreError.self) {
        try store.create(name: "No lead", for: project, members: ids.subtracting([lead]), lead: lead, roster: roster)
    }
    let group = try store.create(name: "Project", for: project, members: ids, lead: lead, roster: roster)
    #expect(try Set(store.members(in: group)) == ids)
    #expect(try store.lead(in: group) == lead)
    #expect(try store.tickets(in: group).isEmpty)
    try store.post("General task", to: group, roster: roster)
    try store.post("@Member4 Direct task", to: group, roster: roster)
    #expect(try Set(store.tickets(in: group).compactMap(\.agentID)) == [lead, team[3].id])
    roster.archive(team[2].id, archived: true)
    #expect(throws: ChannelStore.StoreError.self) {
        try store.create(name: "Stale", for: project, members: ids, roster: roster)
    }
    #expect(try store.channels(for: project) == [group])
}

@Test func localReviewsSurviveReopeningWithoutRunningTasks() throws {
    let parent = URL.temporaryDirectory.appendingPathComponent("foreloop-review-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: parent) }
    var registry = ProjectRegistry()
    let registered = registry.register(parent)
    let project = try #require(registered)
    let url = parent.appendingPathComponent("Channels.sqlite")
    let store = ChannelStore(url: url)
    let channel = try store.create(name: "Queue", for: project)
    let other = try store.create(name: "Other", for: project)
    var roster = AgentRoster()
    var draft = AgentProfile()
    draft.name = "Builder"
    let agent = try roster.save(draft)
    try store.setMember(agent.id, in: channel, included: true)
    try store.post("@Builder First", to: channel, roster: roster)
    let source = try #require(store.tickets(in: channel).first)
    try store.post("@Builder Second", to: channel, roster: roster)
    let target = try #require(store.tickets(in: channel).first { $0.id != source.id })
    let date = Date(timeIntervalSince1970: 2000)
    try store.queueReview(.hour, for: target, in: channel, now: date)
    let timed = try #require(ChannelStore(url: url).queuedReviews(in: channel)[target.id])
    #expect(!timed.isDue(at: date.addingTimeInterval(3599), ticket: target.id, states: [:]))
    #expect(timed.isDue(at: date.addingTimeInterval(3600), ticket: target.id, states: [:]))
    try store.queueReview(.retry, for: target, in: channel)
    let retry = try #require(store.queuedReviews(in: channel)[target.id])
    #expect(!retry.isDue(at: date, ticket: target.id, states: [target.id: .unconfirmed]))
    #expect(retry.isDue(at: date, ticket: target.id, states: [target.id: .failed]))
    #expect(throws: ChannelStore.StoreError.self) { try store.queueReview(.after(target.id), for: target, in: channel) }
    #expect(throws: ChannelStore.StoreError.self) { try store.queueReview(.after(source.id), for: target, in: other) }
    try store.queueReview(.after(source.id), for: target, in: channel)
    let chain = try #require(store.queuedReviews(in: channel)[target.id])
    #expect(!chain.isDue(at: date, ticket: target.id, states: [target.id: .completed]))
    #expect(chain.isDue(at: date, ticket: target.id, states: [source.id: .completed]))
    try store.post("@Builder Third", to: channel, roster: roster)
    let third = try #require(store.tickets(in: channel).first { $0.id != target.id && $0.id != source.id })
    try store.queueReview(.hour, for: source, in: channel, now: date)
    try store.queueReview(.after(target.id), for: third, in: channel)
    for id in [target.id, third.id] {
        #expect(throws: ChannelStore.StoreError.self) { try store.queueReview(.after(id), for: source, in: channel) }
        #expect(try ChannelStore(url: url).queuedReviews(in: channel)[source.id] == timed)
    }
    try store.queueReview(nil, for: target, in: channel)
    try store.queueReview(.after(third.id), for: source, in: channel)
    try store.queueReview(nil, for: third, in: channel)
    try store.queueReview(nil, for: source, in: channel)
    #expect(try store.queuedReviews(in: channel).isEmpty)
    #expect(try store.latestRuns(in: channel).isEmpty)
}
