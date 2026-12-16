import ForeloopCore
import SwiftUI

struct WorkspaceExportView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var includeMemory = false
    @State private var destination: URL?
    @State private var result: URL?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        SheetFrame("Export Workspace", icon: .externalLink, width: \.form, height: 280, onClose: close) {
            VStack(alignment: .leading, spacing: style.gaps.group) {
                SheetNote("Projects, terminal settings, and the current Look")
                Toggle(isOn: $includeMemory) { Text(verbatim: InterfaceLanguage.text("Include project memory notes")) }
                VStack(alignment: .leading, spacing: Gap.close) {
                    FieldLabel("Folder")
                    HStack(spacing: Gap.inside) {
                        WorkspaceButton("Choose Export Folder…", action: choose).fixedSize()
                        Text(verbatim: destination?.path ?? "").font(style.monoFont(.label))
                            .foregroundStyle(style.secondary).lineLimit(1).truncationMode(.middle).help(destination?.path ?? "")
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(style.gaps.group).disabled(busy)
        } foot: {
            SheetStatus(error ?? result?.lastPathComponent, alert: error != nil)
            if let result {
                WorkspaceButton("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([result]) }
            }
            WorkspaceButton(busy ? "Exporting…" : "Export", role: .primary, action: export).disabled(destination == nil || busy)
        }
    }

    private func choose() {
        guard let window = NSApp.keyWindow else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.beginSheetModal(for: window) { response in
            if response == .OK { destination = panel.url }
        }
    }

    private func export() {
        guard let destination else { return }
        let snapshot = WorkspaceExport(projects: model.projects, settings: model.terminalSettings, look: model.look)
        let includeMemory = includeMemory
        busy = true
        error = nil
        result = nil
        Task {
            defer { busy = false }
            do {
                result = try await Task.detached { try snapshot.write(in: destination, includeMemory: includeMemory) }.value
            } catch {
                self.error = "Couldn’t export the workspace to the selected folder."
            }
        }
    }

    private func close() { if !busy { model.closeSheet() } }
}
