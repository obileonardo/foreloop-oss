import ForeloopCore
import SwiftUI

struct NewProjectView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var draft = WorkMethodProject.Draft()
    @State private var plan: WorkMethodProject.Plan?
    @State private var parent: URL?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                SurfaceTitle("New Work Method Project", style: style)
                Spacer()
                WorkspaceIconButton(icon: .close, label: "Close New Project", style: style, size: 27, action: close)
            }
            .padding(.horizontal, 16).frame(height: 52)
            rule
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Project name", text: $draft.name).workspaceField(style)
                    WorkspaceMenuPicker(label: "Size", selection: $draft.size,
                                        options: WorkMethodProject.Size.allCases.map { .init(value: $0, title: $0.title) },
                                        style: style, fillWidth: true)
                    TextField("Project description", text: $draft.what).workspaceField(style)
                    TextField("Intended outcome", text: $draft.outcome).workspaceField(style)
                    Button("Choose Parent Folder…", action: chooseParent)
                    if let parent {
                        Text(parent.path).font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(style.secondary).lineLimit(2).truncationMode(.middle)
                    }
                    Spacer(minLength: 0)
                }
                .padding(16).frame(width: 267).disabled(busy)
                Rectangle().fill(style.border).frame(width: 1)
                if let plan {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            instrumentLabel("Files to create", style: style)
                            ForEach(plan.documents) { document in
                                Text(document.path).font(.system(size: 11.5, design: .monospaced))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                    }
                    .background(style.terminal)
                } else {
                    Text("Preview the Work Method files for this project size.")
                        .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            rule
            HStack {
                if let error { Text(error).font(style.uiFont(size: 11.5)).foregroundStyle(style.alert).lineLimit(2) }
                Spacer()
                Button("Preview Files", action: preview)
                    .disabled(busy || draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Create Project", action: create).disabled(busy || plan == nil || parent == nil)
            }
            .padding(.horizontal, 16).frame(height: 44)
        }
        .foregroundStyle(style.ink).background(style.sidebar)
        .frame(width: 700, height: 404)
        .onChange(of: draft.name) { _, _ in plan = nil }
        .onChange(of: draft.size) { _, _ in plan = nil }
        .onChange(of: draft.what) { _, _ in plan = nil }
        .onChange(of: draft.outcome) { _, _ in plan = nil }
        .onExitCommand(perform: close)
    }

    private func chooseParent() {
        guard let window = NSApp.keyWindow else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.beginSheetModal(for: window) { response in
            if response == .OK { parent = panel.url }
        }
    }

    private func preview() {
        var snapshot = draft
        snapshot.rules = model.globalRules
        let input = snapshot
        let templates = model.workMethodTemplates
        error = nil
        busy = true
        Task {
            defer { busy = false }
            do {
                plan = try await Task.detached { try WorkMethodProject.prepare(input, templates: templates) }.value
            } catch WorkMethodProject.TemplateError.invalidName {
                error = "Enter a project name that can be used for a folder."
            } catch {
                self.error = "Couldn’t read the installed Work Method templates."
            }
        }
    }

    private func create() {
        guard let plan, let parent else { return }
        error = nil
        busy = true
        Task {
            defer { busy = false }
            do {
                let folder = try await Task.detached { try WorkMethodProject.create(plan, in: parent) }.value
                model.workspaceSheet = nil
                model.openProject(folder, in: "shell")
            } catch WorkMethodProject.TemplateError.existingFolder {
                error = "That folder already exists. Choose a different name or location."
            } catch {
                self.error = "Couldn’t create the project folder."
            }
        }
    }

    private func close() { if !busy { model.workspaceSheet = nil } }
    private var rule: some View { SurfaceRule(style: style) }
}
