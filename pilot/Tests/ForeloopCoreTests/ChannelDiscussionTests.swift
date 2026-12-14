import Foundation
import Testing
@testable import ForeloopCore

@Test func channelRepliesAreScopedLocalDataAndNeverDispatch() throws {
    let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    var registry = ProjectRegistry()
    let registered = registry.register(folder)
    let project = try #require(registered)
    let url = folder.appendingPathComponent("Channels.sqlite")
    let store = ChannelStore(url: url)
    let a = try store.create(name: "First", for: project)
    let b = try store.create(name: "Second", for: project)
    var roster = AgentRoster()
    var draft = AgentProfile()
    draft.name = "Builder"
    let agent = try roster.save(draft)
    try store.setMember(agent.id, in: a, included: true)
    try store.post("@Builder Check layout", to: a, roster: roster)
    let task = try #require(store.discussion(in: a).first)
    try store.addNote("!cmd @Builder A note, not a job", replyingTo: task.id, in: a)
    let reply = try #require(store.discussion(in: a).last)
    #expect(reply.kind == .note && reply.parent == task.id && reply.quote == task.text)
    #expect(throws: ChannelStore.StoreError.self) { try store.addNote("Cross", replyingTo: reply.id, in: b) }
    for invalid in ["   ", "API_TOKEN=fixture-only", String(repeating: "好", count: 3000)] {
        #expect(throws: ChannelStore.StoreError.self) { try store.addNote(invalid, replyingTo: nil, in: a) }
    }
    try store.addNote("Continue", replyingTo: reply.id, in: a)
    let restored = ChannelStore(url: url)
    #expect(try restored.discussion(in: b).isEmpty)
    #expect(try restored.discussion(in: a, count: 1).first?.quote == reply.text)
    #expect(try restored.tickets(in: a).count == 1)
    #expect(try restored.commands(in: a).isEmpty)
    #expect(try restored.inbox(for: agent.id, in: a).count == 1)
    let checkout = folder.appendingPathComponent("Checkout", isDirectory: true)
    try FileManager.default.createDirectory(at: checkout, withIntermediateDirectories: true)
    try channelClaimsFixtureCheckout(root: folder, checkout: checkout, branch: "fixture")
    try store.recordWorktree(for: agent.id, folder: checkout, branch: "fixture", in: a)
    let ticket = try #require(store.tickets(in: a).first)
    let tree = try #require(store.worktrees(in: a).first)
    let run = UUID()
    try store.beginRun(run, ticket: ticket, worktree: tree, in: a)
    let answer = ManagedChannelResult(reply: "Checked", usage: .init(inputTokens: 3, cachedInputTokens: 0, outputTokens: 1))
    try store.finishRun(run, in: a, result: answer)
    try store.sendRunResult(run, to: agent.id, in: a)
    let rows = try restored.discussion(in: a)
    #expect(rows.last?.kind == .handoff && rows.last?.quote == "Checked")
    #expect(rows.first(where: { $0.kind == .run })?.quote == task.text)
}
