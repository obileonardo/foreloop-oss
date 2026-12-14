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
        VStack(spacing: 0) {
            HStack {
                SurfaceTitle("Export Workspace", style: style)
                Spacer()
                WorkspaceIconButton(icon: .close, label: "Close Workspace Export", style: style, size: 27, action: close)
                    .disabled(busy)
            }
            .padding(.horizontal, 16).frame(height: 52)
            rule
            VStack(alignment: .leading, spacing: 11) {
                Text("Projects, terminal settings, and the current Look")
                    .font(style.uiFont(size: 13, weight: .semibold))
                Toggle("Include project memory notes", isOn: $includeMemory)
                HStack {
                    Button("Choose Export Folder…", action: choose)
                    if let destination {
                        Text(destination.path).font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(style.secondary).lineLimit(1).truncationMode(.middle)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(16).disabled(busy)
            rule
            HStack {
                if let error {
                    Text(error).font(style.uiFont(size: 11.5)).foregroundStyle(style.alert).lineLimit(2)
                } else if let result {
                    Text(result.lastPathComponent).font(style.uiFont(size: 11.5)).foregroundStyle(style.secondary)
                }
                Spacer()
                if let result {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([result]) }
                }
                Button(busy ? "Exporting…" : "Export", action: export).disabled(destination == nil || busy)
            }
            .padding(.horizontal, 16).frame(height: 44)
        }
        .foregroundStyle(style.ink).background(style.sidebar)
        .frame(width: 570, height: 233)
        .onExitCommand(perform: close)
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

    private func close() { if !busy { model.workspaceSheet = nil } }
    private var rule: some View { SurfaceRule(style: style) }
}
