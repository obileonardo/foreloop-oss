import ForeloopCore
import Foundation

struct AgentWorktree: Sendable {
    enum PlanningError: LocalizedError {
        case unsupported, occupied, creationFailed

        var errorDescription: String? {
            switch self {
            case .unsupported: "The project needs a local Git commit and a supported checkout configuration."
            case .occupied: "That worktree path or branch already exists."
            case .creationFailed: "Git couldn’t prepare the agent worktree."
            }
        }
    }

    let project: RegisteredProject
    let agentID: UUID
    let destination: URL
    let branch: String
    let baseCommit: String

    var command: String {
        let parts = ["/usr/bin/git", "--no-optional-locks", "-C", project.path, "-c", "core.fsmonitor=false"] + arguments
        return parts.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
    }

    private var arguments: [String] {
        ["-c", "core.hooksPath=/dev/null", "-c", "submodule.recurse=false", "-c", "protocol.allow=never",
         "worktree", "add", "-b", branch, "--", destination.path, baseCommit]
    }

    static func prepare(project: RegisteredProject, agent: AgentProfile, channel: ChannelStore.Channel,
                        parent: URL) throws -> Self {
        guard channel.projectPath == project.path, agent.archivedAt == nil, supportsLocalCheckout(project),
              let base = ProjectGitChanges.git(["rev-parse", "--verify", "HEAD^{commit}"], at: project.path),
              let revision = String(data: base, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              revision.range(of: #"^(?:[a-f0-9]{40}|[a-f0-9]{64})$"#, options: .regularExpression) != nil,
              let parent = ProjectRegistry.existingFolder(parent) else { throw PlanningError.unsupported }

        let token = String(agent.id.uuidString.lowercased().prefix(8)) + "-" + channel.id.uuidString.lowercased().prefix(8)
        let slug = agent.name.lowercased().components(separatedBy: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789").inverted)
            .filter { !$0.isEmpty }.joined(separator: "-")
        let label = slug.isEmpty ? "agent" : String(slug.prefix(36))
        let branch = "foreloop/" + label + "-" + token
        let destination = parent.appendingPathComponent(project.name + " " + label + "-" + token, isDirectory: true)
        let plan = Self(project: project, agentID: agent.id, destination: destination, branch: branch, baseCommit: revision)
        if !plan.matchingWorktree { try plan.checkDestination() }
        return plan
    }

    func execute() throws {
        if matchingWorktree { return }
        try checkDestination()
        guard Self.supportsLocalCheckout(project),
              ProjectGitChanges.git(arguments, at: project.path, deadline: 60) != nil, matchingWorktree else {
            throw PlanningError.creationFailed
        }
    }

    private var matchingWorktree: Bool {
        ProjectGitChanges.worktrees(project)?.contains {
            URL(fileURLWithPath: $0.path).resolvingSymlinksInPath().path == destination.resolvingSymlinksInPath().path
                && $0.branch == branch
        } == true
    }

    private func checkDestination() throws {
        guard let parent = ProjectRegistry.existingFolder(destination.deletingLastPathComponent()),
              !parent.pathComponents.starts(with: URL(fileURLWithPath: project.path).pathComponents) else {
            throw PlanningError.unsupported
        }
        if FileManager.default.fileExists(atPath: destination.path)
            || (try? FileManager.default.destinationOfSymbolicLink(atPath: destination.path)) != nil {
            throw PlanningError.occupied
        }
    }

    private static func supportsLocalCheckout(_ project: RegisteredProject) -> Bool {
        guard ProjectRegistry.existingFolder(URL(fileURLWithPath: project.path)) != nil,
              let config = ProjectGitChanges.git(["config", "--no-includes", "--get-regexp", "^(filter|include|includeif)\\."],
                                                 at: project.path, exitCodes: [0, 1]) else { return false }
        return config.isEmpty
    }
}
