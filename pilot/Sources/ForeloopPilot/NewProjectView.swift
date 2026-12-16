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
        SheetFrame("New Work Method Project", icon: .folder, width: \.sheet, height: SheetHeight.medium, onClose: close) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: Gap.inside) {
                    labelled("Project name") { WorkspaceField("Project name", text: $draft.name) }
                    labelled("Size") {
                        WorkspacePicker(label: "Size", selection: $draft.size, options: WorkMethodProject.Size.allCases.map { .init(value: $0, title: $0.title) }, fills: true)
                    }
                    labelled("Project description") { WorkspaceField("Project description", text: $draft.what) }
                    labelled("Intended outcome") { WorkspaceField("Intended outcome", text: $draft.outcome) }
                    Spacer(minLength: 0)
                    WorkspaceButton("Choose Parent Folder…", fills: true, action: chooseParent)
                    Text(verbatim: parent?.path ?? "").font(style.monoFont(.label))
                        .foregroundStyle(style.secondary).lineLimit(1).truncationMode(.middle).help(parent?.path ?? "")
                }
                .padding(style.gaps.group).frame(width: 280).disabled(busy)
                WorkspaceRule(.frame, vertical: true)
                if let plan {
                    SheetPage {
                        SheetSection("Files to create") {
                            ForEach(plan.documents) { document in
                                Text(verbatim: document.path).font(style.monoFont(.label)).textSelection(.enabled)
                            }
                        }
                    }
                    .background(style.terminal)
                } else {
                    WorkspaceEmpty(icon: .file, title: "Files to create", message: "Preview the Work Method files for this project size.") { EmptyView() }
                        .padding(style.gaps.group)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        } foot: {
            SheetStatus(error, alert: true)
            WorkspaceButton("Preview Files", action: preview)
                .disabled(busy || draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
            WorkspaceButton("Create Project", role: .primary, action: create).disabled(busy || plan == nil || parent == nil)
        }
        .onChange(of: draft.name) { _, _ in plan = nil }
        .onChange(of: draft.size) { _, _ in plan = nil }
        .onChange(of: draft.what) { _, _ in plan = nil }
        .onChange(of: draft.outcome) { _, _ in plan = nil }
    }

    private func labelled(_ name: String, @ViewBuilder _ field: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Gap.tight) {
            FieldLabel(name)
            field()
        }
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

    private func close() { if !busy { model.closeSheet() } }
}
