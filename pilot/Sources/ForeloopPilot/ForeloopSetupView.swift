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
        VStack(spacing: 0) {
            HStack {
                SurfaceTitle("Set Up Foreloop", style: style)
                Spacer()
                WorkspaceIconButton(icon: .close, label: "Close Setup", style: style, size: 27) { finish(imports: []) }
                    .disabled(reading)
            }
            .padding(.horizontal, 16).frame(height: 52)
            rule
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    WorkspaceSegmentedPicker(label: "Look",
                                             selection: Binding(get: { model.look.preset }, set: model.selectLook),
                                             options: LookPreset.allCases.map { .init(value: $0, title: $0.name) },
                                             style: style, showsLabel: true)
                    rule
                    HStack {
                        instrumentLabel("Shell profiles", style: style)
                        Spacer()
                        Button(reading ? "Reading…" : "Choose Export…", action: choose).disabled(reading)
                    }
                    if imports.isEmpty {
                        Text("Choose a Terminal.app profile or an iTerm2 profile export.").font(style.uiFont(size: 12))
                            .foregroundStyle(style.secondary)
                    } else {
                        ForEach(imports) { item in
                            Toggle(item.profile.name, isOn: Binding(get: { selected.contains(item.id) }, set: { on in
                                if on { selected.insert(item.id) } else { selected.remove(item.id) }
                                if fontSource == item.id && !on { fontSource = nil }
                            }))
                        }
                        if imports.contains(where: { $0.font != nil && selected.contains($0.id) }) {
                            WorkspaceMenuPicker(label: "Workspace font", selection: $fontSource,
                                                options: [.init(value: nil, title: "Keep current font")]
                                                    + imports.filter { selected.contains($0.id) }.compactMap { item in
                                                        item.font.map { .init(value: Optional(item.id), title: "\(item.profile.name) · \($0.family)") }
                                                    }, style: style)
                        }
                    }
                    rule
                    VStack(alignment: .leading, spacing: 6) {
                        instrumentLabel("Detected agent CLIs", style: style)
                        Text(detected.isEmpty ? "No agent CLI detected" : detected.map(\.definition.name).joined(separator: ", "))
                            .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                    }
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
            rule
            HStack(spacing: 10) {
                if let error = error ?? model.settingsError {
                    Text(error).font(style.uiFont(size: 11.5)).foregroundStyle(style.alert).lineLimit(2)
                }
                Spacer()
                Button("Continue") { finish(imports: imports.filter { selected.contains($0.id) }) }
                    .keyboardShortcut(.defaultAction).disabled(reading)
            }
            .padding(.horizontal, 16).frame(height: 44)
        }
        .foregroundStyle(style.ink).background(style.sidebar).frame(width: 620, height: 410)
        .onExitCommand { if !reading { finish(imports: []) } }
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

    private var rule: some View { SurfaceRule(style: style) }
}
