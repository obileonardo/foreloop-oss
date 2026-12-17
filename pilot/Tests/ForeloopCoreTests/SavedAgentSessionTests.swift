@testable import ForeloopCore
import Foundation
import Testing

struct SavedAgentSessionTests {
    @Test(arguments: ChannelProvider.allCases)
    func acceptsOnlySupportedProfiles(_ provider: ChannelProvider) {
        var agent = AgentProfile()
        agent.platformID = provider.rawValue
        agent.name = "Reviewer"
        agent.budgetPercent = 25
        #expect(SavedAgentSession.supports(agent))
        for permission in [\AgentProfile.Permissions.shell, \.network, \.computerUse, \.commit, \.push] {
            var restricted = agent
            restricted.permissions[keyPath: permission] = true
            #expect(!SavedAgentSession.supports(restricted))
        }
        agent.permissions.writeFolders = ["Docs"]
        #expect(!SavedAgentSession.supports(agent))
        agent.permissions.writeFolders = []
        agent.model = "--unexpected"
        #expect(!SavedAgentSession.supports(agent))
        agent.model = "review-1"
        agent.archivedAt = .now
        #expect(!SavedAgentSession.supports(agent))
        agent.archivedAt = nil
        for budget in [-1, 0, 101] {
            agent.budgetPercent = budget
            #expect(!SavedAgentSession.supports(agent))
        }
        agent.budgetPercent = 25
        agent.platformID = "unknown"
        #expect(!SavedAgentSession.supports(agent))
    }

    @Test func requestCannotChangeRecipientOrRunCommands() throws {
        var agent = AgentProfile()
        agent.name = "Reviewer"
        let project = RegisteredProject(path: URL.temporaryDirectory.path)
        for input in ["", " !echo test", "/use shell", "@Builder Review", "@Reviewer A @Reviewer B", "bad\0text", String(repeating: "A", count: 24_577)] {
            #expect(throws: (any Error).self) { try SavedAgentSession(agent: agent, project: project, task: input) }
        }
    }

    @Test func singleRecipientHistoryIsBoundToTheProjectAndSavedContext() throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ChannelStore(url: root.appendingPathComponent("Channels.sqlite"))
        var registry = ProjectRegistry()
        let entry = registry.register(root)
        let project = try #require(entry)
        var roster = AgentRoster()
        var draft = AgentProfile()
        draft.name = "Reviewer"
        draft.contextFiles = ["Notes.md"]
        let agent = try roster.save(draft)
        let request = try SavedAgentSession(agent: agent, project: project, task: "Review")
        #expect(throws: (any Error).self) { try request.save(in: store, roster: roster, rules: "") }
        #expect(try store.channels(for: project).isEmpty)
        try "Review this".write(to: root.appendingPathComponent("Notes.md"), atomically: true, encoding: .utf8)
        try "Unrelated".write(to: root.appendingPathComponent("PROJECT.md"), atomically: true, encoding: .utf8)
        let packet = try request.packet(channel: "Review", provider: .codex, rules: "", at: .now)
        #expect(throws: ChannelCommand.InputError.stale) {
            try request.packet(channel: "Review", provider: .claude, rules: "", at: .now)
        }
        #expect(packet.sources.map(\.relativePath) == ["Notes.md"])
        let (channel, ticket) = try request.save(in: store, roster: roster, rules: "")
        #expect(ticket.agentID == agent.id && ticket.text == "Review")
        let (second, _) = try request.save(in: store, roster: roster, rules: "")
        #expect(second == channel)
        #expect(try store.tickets(in: channel).count == 2)
        #expect(try store.runHistory(in: channel).runs.isEmpty)
        try store.setMember(UUID(), in: channel, included: true)
        #expect(throws: (any Error).self) { try request.save(in: store, roster: roster, rules: "") }
        #expect(try store.tickets(in: channel).count == 2)
        draft.role = "changed"
        _ = try roster.save(draft)
        #expect(throws: (any Error).self) { try request.save(in: store, roster: roster, rules: "") }
    }

    @Test func savedRequestRejectsAReplacedProjectBeforeReadingOrPosting() throws {
        let files = FileManager.default
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent("Project")
        let other = root.appendingPathComponent("Other")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        try files.createDirectory(at: other, withIntermediateDirectories: false)
        var registry = ProjectRegistry()
        let registered = registry.register(folder)
        let project = try #require(registered)
        var roster = AgentRoster()
        var draft = AgentProfile()
        draft.name = "Reviewer"
        draft.contextFiles = ["Notes.md"]
        let agent = try roster.save(draft)
        let store = ChannelStore(url: root.appendingPathComponent("Channels.sqlite"))
        let request = try SavedAgentSession(agent: agent, project: project, task: "Review")
        try "Other project".write(to: other.appendingPathComponent("Notes.md"), atomically: true, encoding: .utf8)
        try files.moveItem(at: folder, to: root.appendingPathComponent("Offline"))
        #expect(throws: (any Error).self) { try request.save(in: store, roster: roster, rules: "") }
        try files.createSymbolicLink(at: folder, withDestinationURL: other)
        #expect(throws: (any Error).self) { try request.packet(channel: "Review", provider: .codex, rules: "", at: .now) }
        #expect(throws: (any Error).self) { try request.save(in: store, roster: roster, rules: "") }
        #expect(try store.channels(for: project).isEmpty)
    }
}
