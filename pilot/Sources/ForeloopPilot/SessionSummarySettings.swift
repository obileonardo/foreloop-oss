import AppKit
import ForeloopCore
import SwiftUI

extension SessionSummaryMode {
    var title: String {
        switch self {
        case .ask: InterfaceLanguage.text("Ask every time")
        case .onDevice: InterfaceLanguage.text("Automatic on this Mac")
        case .agentPlan: InterfaceLanguage.text("Automatic with the agent’s plan")
        case .off: InterfaceLanguage.text("Off")
        }
    }

    var disclosure: String {
        let storage = InterfaceLanguage.text("Summaries are saved without review to project memory and NOW.md, or to a local folder outside projects.")
        switch self {
        case .ask: return ""
        case .onDevice:
            return InterfaceLanguage.text("Apple Intelligence summarizes each session on this Mac.") + " " + storage
        case .agentPlan:
            return InterfaceLanguage.text("Each Codex or Claude session sends a redacted excerpt to its own provider and uses a plan turn. Redaction can miss private text. Other agents are skipped.") + " " + storage
        case .off: return InterfaceLanguage.text("Close this and future sessions without saving summaries.")
        }
    }
}

struct SummaryModePicker: View {
    @Binding var mode: SessionSummaryMode
    let style: WorkspaceStyle

    var body: some View {
        WorkspacePicker(label: InterfaceLanguage.text("Session summaries"), selection: $mode, options: SessionSummaryMode.allCases.map { .init(value: $0, title: $0.title) }, fills: true)
            .accessibilityIdentifier("summary.mode")
    }
}

struct SessionSummarySettings: View {
    @ObservedObject var model: PilotModel
    let width: CGFloat
    @State private var saveFailed = false
    @Environment(\.workspaceStyle) private var style

    private var note: String {
        if saveFailed { return InterfaceLanguage.text("Couldn’t save the summary preference.") }
        if model.sessionSummaryMode == .onDevice, !SessionSummaryGenerator.localAvailable {
            return InterfaceLanguage.text("Apple Intelligence is unavailable on this Mac.")
        }
        return InterfaceLanguage.text("Saved to project memory and NOW.md, or to a local folder outside projects.")
    }

    var body: some View {
        SettingRow(InterfaceLanguage.text("Session summaries"), note: note) {
            SummaryModePicker(mode: Binding(get: { model.sessionSummaryMode }, set: choose), style: style).frame(width: width)
        }
        if let directory = model.summaryArchiveDirectory, FileManager.default.fileExists(atPath: directory.path) {
            SettingRow(InterfaceLanguage.text("Summaries outside projects")) {
                WorkspaceButton("Show in Finder", icon: .externalLink) { NSWorkspace.shared.activateFileViewerSelecting([directory]) }
            }
        }
    }

    private func choose(_ mode: SessionSummaryMode) {
        guard mode != model.sessionSummaryMode else { return }
        let save = { saveFailed = !model.setSessionSummaryMode(mode) }
        if mode == .onDevice || mode == .agentPlan {
            model.ask(WorkspaceConfirmation(title: "Save summaries automatically?", message: mode.disclosure,
                                            confirmTitle: "Enable", confirm: save))
        } else { save() }
    }
}

struct SessionSummaryStatus: View {
    @ObservedObject var flow: SessionSummaryFlow
    let style: WorkspaceStyle
    let modalOpen: Bool

    var body: some View {
        if flow.isFinishingQuit || (flow.notice != nil && !modalOpen) {
            Group {
                if flow.isFinishingQuit {
                    HStack(spacing: Gap.inside) {
                        WorkspaceProgress(label: "Finishing session summaries…")
                        WorkspaceButton("Quit Now", size: .small, action: flow.stopAutomatic)
                    }
                    .padding(Gap.inside).background { CardFace(list: true) }
                } else if let notice = flow.notice {
                    WorkspaceNotice(text: notice, onClose: { flow.notice = nil }) { EmptyView() }
                        .task(id: notice) {
                            do { try await Task.sleep(for: .seconds(6)) } catch { return }
                            flow.notice = nil
                        }
                        .arrives(.notice).transition(.surface)
                }
            }
            .surfaceChrome(style)
        }
    }
}
