import ForeloopCore
import Foundation
import Testing

@Test func channelLeadRoutesOnlyUnaddressedTasks() throws {
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    var registry = ProjectRegistry()
    let registered = registry.register(root)
    let project = try #require(registered)
    let path = root.appendingPathComponent("Channels.sqlite")
    let store = ChannelStore(url: path)
    let channel = try store.create(name: "Build", for: project)
    let other = try store.create(name: "Review", for: project)
    var roster = AgentRoster()
    var draft = AgentProfile()
    draft.name = "Builder"
    let builder = try roster.save(draft)
    draft = AgentProfile()
    draft.name = "Reviewer"
    let reviewer = try roster.save(draft)
    #expect(throws: ChannelStore.StoreError.self) { try store.setLead(builder.id, in: channel, roster: roster) }
    try store.setMember(builder.id, in: channel, included: true)
    try store.setMember(reviewer.id, in: channel, included: true)
    try store.setLead(builder.id, in: channel, roster: roster)
    #expect(try ChannelStore(url: path).lead(in: channel) == builder.id)
    #expect(try store.lead(in: other) == nil)
    try store.post("Check the build", to: channel, roster: roster)
    try store.post("@Reviewer Verify", to: channel, roster: roster)
    let tasks = try store.tickets(in: channel)
    #expect(tasks.count == 2)
    #expect(tasks.first { $0.text == "Check the build" }?.agentID == builder.id)
    #expect(tasks.first { $0.text == "Verify" }?.agentID == reviewer.id)
    #expect(try store.inbox(for: builder.id, in: channel).count == 1)
    #expect(try store.inbox(for: reviewer.id, in: channel).count == 1)
    roster.archive(builder.id, archived: true)
    try store.post("Keep unassigned", to: channel, roster: roster)
    let unassigned = try store.tickets(in: channel).filter { $0.text == "Keep unassigned" }
    #expect(unassigned.count == 1)
    #expect(unassigned.first?.agentID == nil)
    try store.setMember(builder.id, in: channel, included: false)
    #expect(try store.lead(in: channel) == nil)
    try store.setLead(reviewer.id, in: channel, roster: roster)
    try store.setLead(nil, in: channel, roster: roster)
    #expect(try store.lead(in: channel) == nil)
    let original = try store.tickets(in: channel).first { $0.text == "Check the build" }
    #expect(original?.agentID == builder.id)
}
