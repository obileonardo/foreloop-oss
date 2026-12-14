import ForeloopCore
import SwiftUI

struct CustomSpaceView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var draft = CustomSpace()
    @State private var arguments = ""
    @State private var error: String?
    @Environment(\.severanceProgramSize) private var programSize

    var body: some View {
        VStack(spacing: 0) {
            if !style.onCRT {
                HStack {
                    SurfaceTitle("Add Custom Space", style: style)
                    Spacer()
                    WorkspaceIconButton(icon: .close, label: "Close Custom Space Editor", style: style, size: 27, action: close)
                }
                .padding(.horizontal, 22).frame(height: 54)
                rule
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TextField("Name", text: $draft.name).workspaceField(style)
                    HStack(spacing: 10) {
                        TextField("Executable Path", text: $draft.executable).workspaceField(style)
                        Button("Choose…", action: chooseExecutable)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        instrumentLabel("Launch arguments", style: style)
                        Text("One argument per line. Use the CLI’s sign-in for credentials.")
                            .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                        TextEditor(text: $arguments)
                            .font(.system(size: 12, design: .monospaced)).scrollContentBackground(.hidden)
                            .padding(8)
                            .frame(minHeight: 88)
                            .background(style.terminal, in: .rect(cornerRadius: style.controlRadius))
                            .overlay(RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.border, lineWidth: 1))
                            .accessibilityLabel("Launch arguments, one argument per line")
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
            }
            if style.onCRT {
                SeveranceDossierFooter(status: error ?? "Custom CLI Space") {
                    HStack(spacing: 10) {
                        SeveranceDossierActionButton(title: "Cancel", iconStyle: style.look.icons, action: close)
                        SeveranceDossierActionButton(title: "Add Space", primary: true, iconStyle: style.look.icons, action: save)
                            .disabled(draft.name.isEmpty || draft.executable.isEmpty)
                    }
                }
            } else {
                rule
                HStack(spacing: 10) {
                    if let error { Text(error).font(style.uiFont(size: 11.5)).foregroundStyle(style.alert) }
                    Spacer()
                    Button("Cancel", action: close)
                    Button("Add Space", action: save).disabled(draft.name.isEmpty || draft.executable.isEmpty)
                }
                .padding(.horizontal, 24).frame(height: 52)
            }
        }
        .foregroundStyle(style.ink)
        .background(style.onCRT ? SeveranceDossierPalette.body : style.sidebar)
        .frame(
            width: min(560, max(360, programSize?.width ?? 560)),
            height: min(370, max(240, programSize?.height ?? 370))
        )
        .onExitCommand(perform: close)
    }

    private func chooseExecutable() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.showsHiddenFiles = true
        panel.prompt = "Choose"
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
            else { error = model.settingsError ?? "Couldn’t add the Space." }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func close() { model.workspaceSheet = nil }
    private var rule: some View { SurfaceRule(style: style) }
}
