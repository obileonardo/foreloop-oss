import SwiftUI
import UniformTypeIdentifiers

struct DiagnosticsView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var report = ""
    @State private var error: String?

    var body: some View {
        SheetFrame("Foreloop Diagnostics", icon: .activity, width: \.sheet, height: SheetHeight.medium, onClose: close) {
            WorkspaceIconButton(icon: .refresh, label: "Refresh Diagnostics") { report = model.diagnosticReport() }
        } content: {
            SheetText(text: report)
        } foot: {
            SheetStatus(error, alert: true)
            WorkspaceButton("Save Report…", role: .primary, action: save).disabled(report.isEmpty)
        }
        .task { report = model.diagnosticReport() }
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

    private func close() { model.closeSheet() }
}
