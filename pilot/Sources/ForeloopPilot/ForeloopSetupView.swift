import ForeloopCore
import SwiftUI
import UniformTypeIdentifiers

struct ForeloopSetupView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var imports: [ImportedShellProfile] = []
    @State private var selected = Set<UUID>()
    @State private var fontSource: UUID?
    @State private var error: String?
    @State private var reading = false

    private var detected: [SpaceRuntime] {
        model.spaces.filter { $0.id != "shell" && $0.resolution.isInstalled }
    }

    var body: some View {
        SheetFrame("Set Up Foreloop", icon: .settings, width: \.sheet, height: SheetHeight.medium, onClose: { if !reading { finish(imports: []) } }) {
            SheetPage {
                SheetSection("Look") {
                    WorkspaceSegmentedPicker(label: "Look", selection: Binding(get: { model.look.preset }, set: model.selectLook),
                                             options: LookPreset.allCases.map { .init(value: $0, title: $0.name) })
                }
                SheetSection("Shell profiles") {
                    if imports.isEmpty {
                        SheetNote("Choose a Terminal.app profile or an iTerm2 profile export.")
                    } else {
                        ForEach(imports) { item in
                            Toggle(isOn: Binding(get: { selected.contains(item.id) }, set: { on in
                                if on { selected.insert(item.id) } else { selected.remove(item.id) }
                                if fontSource == item.id && !on { fontSource = nil }
                            })) { Text(verbatim: item.profile.name) }
                        }
                        if imports.contains(where: { $0.font != nil && selected.contains($0.id) }) {
                            WorkspacePicker(label: "Workspace font", selection: $fontSource, options: [.init(value: nil, title: InterfaceLanguage.text("Keep current font"))]
                                                    + imports.filter { selected.contains($0.id) }.compactMap { item in
                                                        item.font.map { .init(value: Optional(item.id), title: "\(item.profile.name) · \($0.family)") }
                                                    }, showsLabel: true)
                        }
                    }
                    WorkspaceButton(reading ? "Reading…" : "Choose Export…", action: choose).disabled(reading)
                }
                SheetSection("Detected agent CLIs") {
                    SheetNote(detected.isEmpty ? "No agent CLI detected" : detected.map(\.definition.name).joined(separator: ", "))
                }
            }
        } foot: {
            SheetStatus(error ?? model.settingsError, alert: true)
            WorkspaceButton("Continue", role: .primary) { finish(imports: imports.filter { selected.contains($0.id) }) }
                .keyboardShortcut(.defaultAction).disabled(reading)
        }
    }

    private func choose() {
        guard let window = NSApp.keyWindow else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [UTType(filenameExtension: "terminal"), .json, .propertyList].compactMap { $0 }
        panel.prompt = "Preview"
        panel.beginSheetModal(for: window) { result in
            guard result == .OK else { return }
            let sources = Array(panel.urls.prefix(10))
            reading = true
            error = nil
            Task {
                let groups = await Task.detached { sources.map { try? ImportedShellProfile.read($0) } }.value
                var names = Set(model.terminalSettings.profiles.map { $0.name.lowercased() })
                imports = groups.compactMap { $0 }.flatMap { $0 }.filter { names.insert($0.profile.name.lowercased()).inserted }
                selected = Set(imports.map(\.id))
                fontSource = nil
                reading = false
                if groups.contains(where: { $0 == nil }) { error = "Some files couldn’t be read as shell profile exports." }
                else if imports.isEmpty { error = "These profiles are already in Foreloop." }
            }
        }
    }

    private func finish(imports: [ImportedShellProfile]) {
        let font = imports.first(where: { $0.id == fontSource })?.font
        if model.finishSetup(profiles: imports.map(\.profile), font: font) {
            model.workspaceSheet = nil
        }
    }
}
