import ForeloopCore
import SwiftUI

struct CustomSpaceView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var draft = CustomSpace()
    @State private var arguments = ""
    @State private var error: String?

    var body: some View {
        WorkspaceDialog(title: InterfaceLanguage.text("Add Custom Space"), icon: .terminal, width: style.grid.form, onClose: close) {
            field("Name") { WorkspaceField("", text: $draft.name, name: "Name") }
            field("Executable path") {
                HStack(spacing: Gap.close) {
                    WorkspaceField("", text: $draft.executable, name: "Executable path")
                    WorkspaceButton("Choose…", action: chooseExecutable)
                }
            }
            field("Launch arguments", note: "One argument per line. Use the CLI’s sign-in for credentials.") {
                WorkspaceEditor("Launch arguments", text: $arguments, code: true).frame(height: 96)
            }
            if let error { Text(verbatim: error).foregroundStyle(style.alert).fixedSize(horizontal: false, vertical: true) }
        } answers: {
            WorkspaceButton("Cancel", action: close)
            WorkspaceButton("Add Space", role: .primary, action: save).disabled(draft.name.isEmpty || draft.executable.isEmpty)
        }
        .background(style.onCRT ? SeveranceDossierPalette.body : style.sidebar)
        .onExitCommand(perform: close)
    }

    private func field(_ label: String, note: String? = nil, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Gap.tight) {
            FieldLabel(label)
            content()
            if let note { Text(InterfaceLanguage.text(note)).font(style.uiFont(.label)).foregroundStyle(style.secondary) }
        }
    }

    private func chooseExecutable() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.showsHiddenFiles = true
        panel.prompt = InterfaceLanguage.text("Choose")
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window) { response in
                if response == .OK, let url = panel.url { draft.executable = url.path }
            }
        }
    }

    private func save() {
        draft.arguments = arguments.split(whereSeparator: \.isNewline).map(String.init)
        do {
            if try model.addCustomSpace(draft) != nil { close() }
            else { error = model.settingsError ?? InterfaceLanguage.text("Couldn’t add the Space.") }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func close() { model.closeSheet() }
}
