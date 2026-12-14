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
                    VStack(spacing: 18) {
                        SurfaceTitle(InterfaceLanguage.text("Channels"), style: style, icon: .channels)
                        Text(InterfaceLanguage.text("Open a project to create or view its Channels."))
                        Button(InterfaceLanguage.text("Open Project") + "…") {
                            model.workspaceSheet = nil
                            model.chooseProjectFolder()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onExitCommand { model.workspaceSheet = nil }
                }
            }
            if page == .projectWork || visited.contains(.projectWork) {
                if let project = model.inspectedProject, project.path != "/", project.path != NSHomeDirectory() {
                    ProjectWorkView(model: model, tracker: model.projectWork, project: project, style: style)
                        .id(project.id).pageVisible(page == .projectWork)
                } else if page == .projectWork {
                    VStack(spacing: 18) {
                        WorkspaceIllustration(style: style, agents: [], icon: .layers)
                        SurfaceTitle(InterfaceLanguage.text("Project Work"), style: style, icon: .layers)
                            .frame(maxWidth: 320)
                        Text(InterfaceLanguage.text("Open a project folder to see its tasks and versions."))
                        Button(InterfaceLanguage.text("Open Project") + "…") {
                            model.workspaceSheet = nil
                            model.chooseProjectFolder()
                        }
                    }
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
}

private extension View {
    func pageVisible(_ visible: Bool) -> some View {
        opacity(visible ? 1 : 0).allowsHitTesting(visible).behindWorkspaceModal(!visible)
    }
}
