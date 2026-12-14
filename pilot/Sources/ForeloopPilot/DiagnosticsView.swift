import SwiftUI
import UniformTypeIdentifiers

struct DiagnosticsView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var report = ""
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                SurfaceTitle("Foreloop Diagnostics", style: style)
                Spacer()
                WorkspaceIconButton(icon: .refresh, label: "Refresh Diagnostics", style: style, size: 27) {
                    report = model.diagnosticReport()
                }
                WorkspaceIconButton(icon: .close, label: "Close Diagnostics", style: style, size: 27, action: close)
            }
            .padding(.horizontal, 16).frame(height: 52)
            rule
            ScrollView {
                Text(verbatim: report).font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }
            .background(style.terminal)
            rule
            HStack {
                if let error { Text(error).font(style.uiFont(size: 11.5)).foregroundStyle(style.alert) }
                Spacer()
                Button("Save Report…", action: save).disabled(report.isEmpty)
            }
            .padding(.horizontal, 16).frame(height: 44)
        }
        .foregroundStyle(style.ink).background(style.sidebar)
        .frame(width: 660, height: 440)
        .task { report = model.diagnosticReport() }
        .onExitCommand(perform: close)
    }

    private func save() {
        guard let window = NSApp.keyWindow else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Foreloop Diagnostics.txt"
        panel.allowedContentTypes = [.plainText]
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let file = panel.url else { return }
            do {
                try report.write(to: file, atomically: true, encoding: .utf8)
                error = nil
            } catch {
                self.error = "Couldn’t save the diagnostics report."
            }
        }
    }

    private func close() { model.workspaceSheet = nil }
    private var rule: some View { SurfaceRule(style: style) }
}
