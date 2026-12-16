import ForeloopCore
import SwiftUI

struct ProjectMemoryView: View {
    @ObservedObject var model: PilotModel
    let project: RegisteredProject
    let style: WorkspaceStyle
    @State private var notes: [ProjectMemory.Note] = []
    @State private var selectedID: String?
    @State private var query = ""
    @State private var title = ""
    @State private var draft = ""
    @State private var composing = false
    @State private var loading = false
    @State private var saving = false
    @State private var error: String?
    @FocusState private var titleFocused: Bool

    private var folder: URL { URL(fileURLWithPath: project.path, isDirectory: true) }
    private var selected: ProjectMemory.Note? { notes.first { $0.id == selectedID } }
    private var context: [String] { model.projects.entry(at: project.path)?.contextFiles ?? ProjectHandoff.defaultContext }
    private var results: [ProjectMemory.Note] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return notes }
        return notes.filter { $0.title.localizedStandardContains(query) || $0.markdown.localizedStandardContains(query) }
    }

    var body: some View {
        SheetFrame("Project Memory", icon: .memory, detail: project.name, onClose: close) {
            WorkspaceButton("New Note", icon: .plus) {
                error = nil
                composing = true
                titleFocused = true
            }
            .disabled(composing)
        } side: {
            SheetList("Search notes", query: $query) {
                ForEach(results) { note in
                    SheetRow(title: note.title, detail: note.modified.formatted(.dateTime.day().month().year()),
                             selected: !composing && selectedID == note.id) { selectedID = note.id }
                }
                if results.isEmpty {
                    SheetNote(query.isEmpty ? "No notes yet" : "No matching notes")
                        .frame(maxWidth: .infinity, alignment: .leading).padding(Gap.inside)
                }
            }
            .disabled(composing)
        } content: {
            detail
        } foot: {
            SheetStatus(error ?? ".foreloop/memory/", alert: error != nil)
            if composing {
                WorkspaceButton("Cancel", action: discardDraft).disabled(saving)
                WorkspaceButton("Save Note", role: .primary, action: save)
                    .disabled(saving || title.trimmingCharacters(in: .whitespaces).isEmpty
                              || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else if let selected {
                WorkspaceButton(context.contains(selected.relativePath) ? "Included in Handoff" : "Include in Handoff") {
                    if !model.saveProjectContextPaths(context + [selected.relativePath], for: project) {
                        error = "Couldn’t update the handoff file list."
                    }
                }
                .disabled(context.contains(selected.relativePath) || context.count >= 40)
            }
        }
        .task { await reload() }
    }

    @ViewBuilder private var detail: some View {
        if composing {
            VStack(alignment: .leading, spacing: Gap.inside) {
                WorkspaceField("Note title", text: $title).focused($titleFocused)
                WorkspaceEditor("Note Markdown", text: $draft, code: true)
            }
            .padding(style.gaps.group)
        } else if let selected {
            SheetText(text: selected.markdown)
        } else if loading {
            WorkspaceProgress(label: "Loading project memory")
        } else {
            WorkspaceEmpty(icon: .memory, title: "Project Memory", message: "Save a fact or decision for this project.") { EmptyView() }
        }
    }

    private func reload() async {
        loading = true
        defer { loading = false }
        let folder = folder
        do {
            notes = try await Task.detached { try ProjectMemory.notes(in: folder) }.value
            if selectedID == nil { selectedID = notes.first?.id }
        } catch {
            self.error = "Couldn’t read project memory."
        }
    }

    private func save() {
        let title = title
        let draft = draft
        let folder = folder
        saving = true
        error = nil
        Task {
            defer { saving = false }
            do {
                let note = try await Task.detached { try ProjectMemory.add(title: title, body: draft, to: folder) }.value
                selectedID = note.id
                discardDraft()
                await reload()
            } catch ProjectMemory.SaveError.customIgnoreFile {
                error = "Project memory has custom Git rules. The note was kept as a draft."
            } catch ProjectMemory.SaveError.noteTooLarge {
                error = "Shorten the note or title before saving."
            } catch {
                self.error = "Couldn’t save the note."
            }
        }
    }

    private func discardDraft() {
        composing = false
        title = ""
        draft = ""
        error = nil
    }

    private func close() {
        guard !saving else { return }
        if composing, !title.isEmpty || !draft.isEmpty {
            error = "Save or cancel the note before closing."
        } else {
            model.workspaceSheet = nil
        }
    }
}
