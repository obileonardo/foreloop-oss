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
        WorkspaceMenuPicker(label: InterfaceLanguage.text("Session summaries"), selection: $mode,
                            options: SessionSummaryMode.allCases.map { .init(value: $0, title: $0.title) },
                            style: style, fillWidth: true)
            .accessibilityIdentifier("summary.mode")
    }
}

struct SessionSummarySettings: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var saveFailed = false

    var body: some View {
        SummaryModePicker(mode: Binding(get: { model.sessionSummaryMode }, set: choose), style: style)
        if saveFailed {
            Text(InterfaceLanguage.text("Couldn’t save the summary preference.")).foregroundStyle(style.alert)
        } else if model.sessionSummaryMode == .onDevice && !SessionSummaryGenerator.localAvailable {
            Text(InterfaceLanguage.text("Apple Intelligence is unavailable on this Mac.")).foregroundStyle(style.secondary)
        }
        if let directory = model.summaryArchiveDirectory, FileManager.default.fileExists(atPath: directory.path) {
            Button(InterfaceLanguage.text("Show Local Summaries")) {
                NSWorkspace.shared.activateFileViewerSelecting([directory])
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
            HStack(spacing: 12) {
                if flow.isFinishingQuit {
                    ProgressView().controlSize(.small)
                    Text(InterfaceLanguage.text("Finishing session summaries…"))
                    Button(InterfaceLanguage.text("Quit Now"), action: flow.stopAutomatic)
                } else if let notice = flow.notice {
                    Text(verbatim: notice).task(id: notice) {
                        do { try await Task.sleep(for: .seconds(6)) } catch { return }
                        flow.notice = nil
                    }
                }
            }
            .font(style.uiFont(size: 12)).foregroundStyle(style.ink)
            .surfaceChrome(style).padding(12)
            .background(style.sidebar, in: .rect(cornerRadius: style.controlRadius))
            .overlay { RoundedRectangle(cornerRadius: style.controlRadius).stroke(style.border) }
        }
    }
}
