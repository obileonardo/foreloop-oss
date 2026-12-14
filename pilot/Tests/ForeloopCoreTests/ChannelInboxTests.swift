import ForeloopCore
import Foundation
import SQLite3
import Testing

@Test func addressedInboxPersistsWaitsAndAcknowledgesOnlyForItsMember() async throws {
    let folder = URL.temporaryDirectory.appendingPathComponent("channels-inbox-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let database = folder.appendingPathComponent("Channels.sqlite3")
    let store = ChannelStore(url: database)
    var registry = ProjectRegistry(), roster = AgentRoster()
    let registered = registry.register(folder)
    let project = try #require(registered)
    let channel = try store.create(name: "Coordination", for: project)
    var draft = AgentProfile(); draft.name = "Builder"
    let builder = try roster.save(draft)
    draft = AgentProfile(); draft.name = "Reviewer"
    let reviewer = try roster.save(draft)
    for member in [builder, reviewer] { try store.setMember(member.id, in: channel, included: true) }

    try store.post("General note", to: channel, roster: roster)
    try store.post("@Builder Build it", to: channel, roster: roster)
    #expect(try store.inbox(for: reviewer.id, in: channel).isEmpty)
    let reader = Task { try await store.waitForInbox(for: reviewer.id, in: channel) }
    defer { reader.cancel() }
    try store.post("@Reviewer Review it", to: channel, roster: roster)
    let delivered = try await reader.value
    let entry = try #require(delivered.first)
    #expect(delivered.count == 1 && entry.text == "Review it" && entry.kind == .assignment)
    #expect(throws: (any Error).self) { try store.acknowledgeInbox(entry.id, for: builder.id, in: channel) }
    let reopened = ChannelStore(url: database)
    #expect(try reopened.inbox(for: reviewer.id, in: channel) == [entry])
    try reopened.acknowledgeInbox(entry.id, for: reviewer.id, in: channel)
    try reopened.acknowledgeInbox(entry.id, for: reviewer.id, in: channel)
    #expect(try store.inbox(for: reviewer.id, in: channel).isEmpty)
    #expect(try store.inbox(for: reviewer.id, in: channel, unreadOnly: false).first?.acknowledged == true)
    try store.setMember(reviewer.id, in: channel, included: false)
    #expect(try store.inbox(for: reviewer.id, in: channel, unreadOnly: false).isEmpty)
    await #expect(throws: (any Error).self) { try await store.waitForInbox(for: reviewer.id, in: channel) }

    // Simulate a pre-inbox database. Existing open tickets backfill once and an acknowledged row stays read.
    var handle: OpaquePointer?
    #expect(sqlite3_open(database.path, &handle) == SQLITE_OK)
    #expect(sqlite3_exec(handle, "DROP TABLE channel_inbox", nil, nil, nil) == SQLITE_OK)
    sqlite3_close(handle)
    let old = try #require(store.inbox(for: builder.id, in: channel).first)
    #expect(old.text == "Build it")
    try store.acknowledgeInbox(old.id, for: builder.id, in: channel)
    #expect(try reopened.inbox(for: builder.id, in: channel).isEmpty)
}
