import ForeloopCore
import SwiftUI

/// The same destinations fit in each layout's existing window band.
struct WorkspaceActions: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    var browsing = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(labels: 3)
            row(labels: 2)
            row(labels: 1)
            row(labels: 0)
        }
        // The parent measures a title bar against this rail's compact width. A fixed minimum
        // let translations of Tools protrude into adjacent controls. The last row now determines
        // the actual minimum, and labels return as the rail gets room.
        .frame(idealWidth: browsing ? nil : 230)
    }

    private func row(labels: Int) -> some View {
        let tools = InterfaceLanguage.text(labels < 2 ? "More" : "Tools")
        return HStack(spacing: 1) {
            if browsing {
                key(.terminal, "Terminal", "terminal", labels > 0) { model.workspaceSheet = nil }
            }
            key(.agents, "Agents", "agents", labels > 0, .agents) { model.showAgents() }
            key(.channels, "Channels", "channels", labels > 0, .channels) { model.showWorkspacePage(.channels) }
            key(.layers, "Work", "project", labels >= 2, .projectWork) { model.showWorkspacePage(.projectWork) }
                .accessibilityLabel(InterfaceLanguage.text("Project Work"))
                .help(InterfaceLanguage.text("Project Work"))
            key(.agentActivity, "Activity", "activity", labels >= 2, .agentActivity) { model.showWorkspacePage(.agentActivity) }
                .help(InterfaceLanguage.text("Agents and subagents across Spaces"))
            if !browsing || !BuildVariant.isDaily { divider }
            if !BuildVariant.isDaily {
                key(.localCall, "Local Call", "call", labels == 3) { model.calls.show(model) }
            }
            if !browsing {
                key(.settings, "Settings", "settings", labels == 3) { model.toggleSettings() }
                Menu {
                    Button(InterfaceLanguage.text("Command Palette") + "…", action: model.openCommandPalette)
                    Button(InterfaceLanguage.text("Search Workspace") + "…", action: model.openWorkspaceSearch)
                    Divider()
                    WorkspaceToolGroups(model: model)
                    Divider()
                    Button(InterfaceLanguage.text("Settings") + "…") { model.openSettings() }
                } label: {
                    Text(verbatim: tools)
                        .accessibilityLabel(Text(verbatim: tools))
                        .font(style.onCRT ? SeveranceFace.font(12) : style.uiFont(size: 12, weight: .semibold))
                        .textCase(style.onCRT || style.layout == .silo ? .uppercase : nil)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text(verbatim: tools))
                .menuStyle(.borderlessButton).controlSize(.small)
                .fixedSize().padding(.horizontal, 4).frame(height: 26)
                .foregroundStyle(style.collaborationFill)
                .accessibilityIdentifier("workspace.tools")
                .help(InterfaceLanguage.text("Tools"))
            }
        }
        .padding(.horizontal, 2)
        .background(style.collaborationFill.opacity(0.055), in: .rect(cornerRadius: style.controlRadius))
        .overlay { RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.collaborationFill.opacity(0.28)) }
        .fixedSize()
    }

    private var divider: some View {
        Rectangle().fill(style.collaborationFill.opacity(0.35)).frame(width: 1, height: 15)
    }

    private func title(_ icon: WorkspaceIcon, _ name: String, _ labeled: Bool) -> some View {
        HStack(spacing: 4) {
            CapsaGlyph(icon: icon, style: style.look.icons, size: 14).accessibilityHidden(true)
            if labeled {
                Text(InterfaceLanguage.text(name))
                    .font(style.onCRT ? SeveranceFace.font(12) : style.uiFont(size: 12, weight: .semibold))
                    .textCase(style.onCRT || style.layout == .silo ? .uppercase : nil)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, labeled ? 6 : 5).frame(height: 26)
        .contentShape(Rectangle())
    }

    private func key(_ icon: WorkspaceIcon, _ name: String, _ id: String, _ labeled: Bool,
                     _ page: WorkspaceSheet? = nil, action: @escaping () -> Void) -> some View {
        let selected = page != nil && model.workspaceSheet == page
        return Button(action: action) { title(icon, name, labeled) }
            .buttonStyle(RailButton(style: style, selected: selected))
            .accessibilityLabel(InterfaceLanguage.text(name))
            .accessibilityIdentifier("workspace." + id)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help(InterfaceLanguage.text(name))
    }

    private struct RailButton: ButtonStyle {
        let style: WorkspaceStyle
        let selected: Bool
        @State private var hovered = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        func makeBody(configuration: Configuration) -> some View {
            let lit = selected || configuration.isPressed
            return configuration.label
                .foregroundStyle(lit ? style.collaborationInk : style.collaborationFill)
                .background(style.collaborationFill.opacity(lit ? 1 : hovered ? 0.13 : 0), in: Rectangle())
                .onHover { hovered = $0 }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
        }
    }
}

/// Shared by the in-window Tools control and the shorter macOS Workspace menu.
struct WorkspaceToolGroups: View {
    @ObservedObject var model: PilotModel
    var inWindow = true
    @AppStorage("sessions.visible", store: BuildVariant.preferences) private var sessionsVisible = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if inWindow {
            Menu(InterfaceLanguage.text("Terminal")) {
                Button(InterfaceLanguage.text("New Tab"), action: model.newTab)
                Button(InterfaceLanguage.text("Split Right")) { model.splitPane(.right) }
                Button(InterfaceLanguage.text("Split Below")) { model.splitPane(.below) }
                PaneCommands(model: model, space: model.activeSpace)
                Divider()
                Toggle(InterfaceLanguage.text("Sessions Sidebar"), isOn: $sessionsVisible)
                Button(InterfaceLanguage.text("Command History") + "…", action: model.openHistory)
                Button(InterfaceLanguage.text("Command Activity") + "…", action: model.openCommandActivity)
                Button(InterfaceLanguage.text("Find in Terminal") + "…", action: model.openFind)
                Button(InterfaceLanguage.text("Remote Hosts…")) { openWindow(id: "remote-hosts") }
                Button(InterfaceLanguage.text("Quick Terminal"), action: model.toggleQuickTerminal)
                Button(InterfaceLanguage.text("Close Pane") + "…", action: model.closeActivePane)
            }
            Menu(InterfaceLanguage.text("Spaces")) {
                Button(InterfaceLanguage.text("Space Overview"), action: model.toggleSpaceOverview)
                Button(InterfaceLanguage.text("Open Space Beside") + "…", action: model.chooseSpaceBeside)
                    .disabled(!model.canChangeSpacePair)
                if model.spacePair != nil {
                    Button(InterfaceLanguage.text("Swap Spaces"), action: model.swapSpaceSides)
                    Button(InterfaceLanguage.text("Exit Split"), action: model.closeSpacePair)
                }
                Button(InterfaceLanguage.text("Explore Agents") + "…", action: model.showExploreAgents)
                Button(InterfaceLanguage.text("Add Custom Space") + "…", action: model.showCustomSpaceEditor)
                Button(InterfaceLanguage.text("Platform Accounts") + "…", action: model.showPlatformAccounts)
                Picker(InterfaceLanguage.text("Workspace Mode"), selection: Binding(get: { model.workspaceMode }, set: model.setWorkspaceMode)) {
                    ForEach(WorkspaceMode.allCases) { mode in Text(mode.name).tag(mode) }
                }
            }
        }
        Menu(InterfaceLanguage.text("Project")) {
            Button(InterfaceLanguage.text("Find Project") + "…", action: model.openProjects)
            Button(InterfaceLanguage.text("Open Project") + "…") { model.chooseProjectFolder() }
            Button(InterfaceLanguage.text("New Work Method Project") + "…", action: model.showNewProject)
            Divider()
            Group {
                Button(InterfaceLanguage.text("Project Files")) { model.browseProjectFiles() }
                Button(InterfaceLanguage.text("Toggle Project Preview"), action: model.toggleProjectPreview)
                Button(InterfaceLanguage.text("Project Overview") + "…") { model.inspectProject(.projectOverview) }
                Button(InterfaceLanguage.text("Project Timeline") + "…") { model.inspectProject(.projectTimeline) }
                Button(InterfaceLanguage.text("Project Context") + "…") { model.inspectProject(.projectContext) }
                Button(InterfaceLanguage.text("Project Memory") + "…") { model.inspectProject(.projectMemory) }
                Button(InterfaceLanguage.text("Project Transcripts") + "…") { model.inspectProject(.projectTranscripts) }
                Button(InterfaceLanguage.text("Move Project") + "…") { model.showProjectHandoff() }
            }
            .disabled(model.projects.entry(at: model.activeProjectPath) == nil)
        }
        Menu(InterfaceLanguage.text("Instruments")) {
            Button(InterfaceLanguage.text("Usage History") + "…", action: model.openUsageHistory)
            Button(InterfaceLanguage.text("Toggle Instruments")) { model.toggleInstruments() }
            Toggle(InterfaceLanguage.text("Meter Details"), isOn: $model.showInlineMeters)
            Button(InterfaceLanguage.text("Refresh Usage"), action: model.refreshUsage).disabled(!model.canRefreshUsage)
        }
        Menu(InterfaceLanguage.text("Set Up Foreloop")) {
            Button(InterfaceLanguage.text("Set Up Foreloop") + "…", action: model.showSetup)
            Button(InterfaceLanguage.text("Global Rules") + "…", action: model.showGlobalRules)
            Button(InterfaceLanguage.text("Skills Library") + "…", action: model.openSkillLibrary)
            Button(InterfaceLanguage.text("MCP Servers") + "…", action: model.showMCPInventory)
            Button(InterfaceLanguage.text("Export Workspace") + "…", action: model.showWorkspaceExport)
            if inWindow {
                Button(InterfaceLanguage.text("Import or Export Look") + "…", action: model.showLookFileEditor)
                Button(InterfaceLanguage.text("Foreloop Diagnostics") + "…", action: model.showDiagnostics)
            }
        }
        if inWindow, !BuildVariant.isDaily {
            Button(InterfaceLanguage.text("Join Local Call") + "…") { model.calls.show(model, guest: true) }
        }
        Button(InterfaceLanguage.text("Approvals") + "…", action: model.showApprovals)
        Toggle(InterfaceLanguage.text("Secure Keyboard Entry"), isOn: $model.secureKeyboardEntry)
    }
}
