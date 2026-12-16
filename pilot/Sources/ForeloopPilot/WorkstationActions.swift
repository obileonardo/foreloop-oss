import ForeloopCore
import SwiftUI

/// The Workspace menu's groups. In the window the same commands are in the palette, which Tools opens.
struct WorkspaceToolGroups: View {
    @ObservedObject var model: PilotModel

    var body: some View {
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
        }
        Button(InterfaceLanguage.text("Approvals") + "…", action: model.showApprovals)
        Toggle(InterfaceLanguage.text("Secure Keyboard Entry"), isOn: $model.secureKeyboardEntry)
    }
}
