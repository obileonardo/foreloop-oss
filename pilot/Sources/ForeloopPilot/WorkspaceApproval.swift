import ForeloopCore
import Foundation

struct WorkspaceApproval: Identifiable {
    enum Action {
        case paste
        case trash(ProjectFiles.Entry, RegisteredProject)
        case worktree(AgentWorktree, ChannelStore.Channel)
        case install(CLIInstallPlan)
        case projectGit(ProjectGitAction)
        case mcpLogin(MCPLoginPlan)
        case channelCommand(ChannelCommandPlan)
        case managedRun(ManagedChannelRun)
        case managedEdit(ManagedChannelEdit)
    }

    enum State: String {
        case pending = "Pending"
        case waiting = "Waiting"
        case running = "In progress"
        case approved = "Approved"
        case declined = "Declined"
        case failed = "Couldn’t complete"
        case unconfirmed = "Result unconfirmed"
    }

    var allowLabel: String {
        if case .managedRun(let plan) = action, plan.budget.reason != nil { return "Allow One Run" }
        if case .managedRun = action { return "Run Once" }
        if case .managedEdit = action { return "Apply edit" }
        return "Approve"
    }

    let id: UUID
    let title: String
    let target: String
    let action: Action
    let requested = Date.now
    var state = State.pending
    var statusDetail: String?
}
