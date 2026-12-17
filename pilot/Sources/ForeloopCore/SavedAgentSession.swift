import Foundation

/// One human request, one saved recipient. No channel routing or terminal commands.
package struct SavedAgentSession: Sendable {
    package let agent: AgentProfile
    package let project: RegisteredProject
    private let body: String

    package static func supports(_ agent: AgentProfile) -> Bool {
        agent.archivedAt == nil && ChannelProvider(rawValue: agent.platformID) != nil
            && (agent.model.isEmpty || ChannelProvider.isModelID(agent.model))
            && agent.permissions == AgentProfile.Permissions()
            && agent.budgetPercent.map { (1...100).contains($0) } != false
    }

    package init(agent: AgentProfile, project: RegisteredProject, task: String) throws {
        let text = task.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.supports(agent), project.path != "/", project.path != NSHomeDirectory(),
              !SafetyGuards.isExcludedPath(project.path),
              !text.isEmpty, text.utf8.count <= 24_576, !text.contains("\0"),
              SafetyGuards.redactSecrets(in: text) == text else { throw ChannelStore.StoreError.invalidTask }
        let route = try ChannelStore.delivery(text, members: [agent], lead: agent.id)
        guard route.count == 1, route.first?.text == text else { throw ChannelStore.StoreError.invalidTask }
        self.agent = agent
        self.project = project
        body = text
    }

    package func packet(channel: String, provider: ChannelProvider, rules: String, at date: Date) throws -> ProjectHandoff {
        guard provider.rawValue == agent.platformID,
              ProjectRegistry.existingFolder(URL(fileURLWithPath: project.path))?.path == project.path else {
            throw ChannelCommand.InputError.stale
        }
        let packet = try ProjectHandoff.prepare(project: project, from: channel, to: provider.title,
                                               paths: agent.contextFiles, branch: nil, workingTree: nil,
                                               notes: "", globalRules: rules, now: date)
        guard Set(agent.contextFiles).isSubset(of: Set(packet.sources.map(\.relativePath))) else {
            throw CocoaError(.fileReadNoPermission)
        }
        return packet
    }

    package func save(in store: ChannelStore, roster: AgentRoster, rules: String) throws -> (ChannelStore.Channel, ChannelStore.Ticket) {
        guard roster.profiles.contains(agent), let provider = ChannelProvider(rawValue: agent.platformID) else {
            throw ChannelCommand.InputError.stale
        }
        // Check that no named file would silently drop out before saving the task.
        _ = try packet(channel: agent.name, provider: provider, rules: rules, at: .now)
        var name = agent.name
        while name.utf8.count > 80 { name.removeLast() }
        name += " · " + agent.id.uuidString.prefix(8)
        let channel: ChannelStore.Channel
        if let existing = try store.channels(for: project).first(where: { $0.name == name }) {
            guard try store.members(in: existing) == [agent.id], try store.lead(in: existing) == agent.id,
                  try store.worktrees(in: existing).isEmpty else { throw ChannelCommand.InputError.stale }
            channel = existing
        } else {
            channel = try store.create(name: name, for: project, members: [agent.id], lead: agent.id, roster: roster)
        }
        let preview = try ChannelStore.delivery(body, members: [agent], lead: agent.id)
        guard let ticket = try store.post(body, to: channel, roster: roster, expecting: preview).first else {
            throw ChannelStore.StoreError.invalidTask
        }
        return (channel, ticket)
    }
}
