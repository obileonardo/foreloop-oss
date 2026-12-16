import ForeloopCore
import SwiftUI

/// Full window pages share a navigation bar. Retain editor drafts while switching pages.
struct WorkspacePages: View {
    @ObservedObject var model: PilotModel
    let page: WorkspaceSheet
    let style: WorkspaceStyle
    @State private var visited: Set<WorkspaceSheet> = []

    var body: some View {
        ZStack {
            if page == .agents || visited.contains(.agents) {
                AgentRosterView(model: model, style: style)
                    .pageVisible(page == .agents)
            }
            if page == .channels || visited.contains(.channels) {
                if let project = model.inspectedProject {
                    ChannelsView(model: model, project: project, style: style)
                        .id(project.id)
                        .pageVisible(page == .channels)
                } else if page == .channels {
                    projectNeeded(.channels, title: "Channels", message: "Open a project to create or view its Channels.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onExitCommand { model.workspaceSheet = nil }
                }
            }
            if page == .projectWork || visited.contains(.projectWork) {
                if let project = model.inspectedProject, project.path != "/", project.path != NSHomeDirectory() {
                    ProjectWorkView(model: model, tracker: model.projectWork, project: project, style: style)
                        .id(project.id).pageVisible(page == .projectWork)
                } else if page == .projectWork {
                    projectNeeded(.layers, title: "Work", message: "Open a project folder to see its tasks and versions.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onExitCommand { model.workspaceSheet = nil }
                }
            }
            if page == .agentActivity {
                AgentActivityPage(model: model, style: style)
            }
        }
        .onChange(of: page, initial: true) { _, current in
            visited.insert(current)
            if current != .channels { model.channelVoice.discard() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(WorkspacePageFrame(model: model, style: style))
    }

    private func projectNeeded(_ icon: WorkspaceIcon, title: String, message: String) -> some View {
        WorkspaceEmpty(icon: icon, title: title, message: message) {
            WorkspaceButton("Open Project…", icon: .folder, role: .primary) {
                model.workspaceSheet = nil
                model.chooseProjectFolder()
            }
        }
    }
}

private extension View {
    func pageVisible(_ visible: Bool) -> some View {
        opacity(visible ? 1 : 0).allowsHitTesting(visible).behindWorkspaceModal(!visible)
    }
}
