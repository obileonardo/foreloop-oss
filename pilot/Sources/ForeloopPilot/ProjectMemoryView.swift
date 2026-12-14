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
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                SurfaceTitle("Project Memory", style: style, icon: .memory)
                Text(project.name).font(style.uiFont(size: 12)).foregroundStyle(style.secondary).lineLimit(1)
                Spacer()
                Button("New Note") {
                    error = nil
                    composing = true
                    titleFocused = true
                }
                .disabled(composing)
                WorkspaceIconButton(icon: .close, label: "Close Project Memory", style: style, size: 27, action: close)
            }
            .padding(.horizontal, 16).frame(height: 52)
            rule
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Search notes", text: $query)
                        .workspaceField(style)
                        .accessibilityLabel("Search project memory")
                        .padding(.horizontal, 10)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(results) { note in
                                Button {
                                    selectedID = note.id
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(note.title).font(style.uiFont(size: 12, weight: .semibold)).lineLimit(2)
                                        Text(note.modified, format: .dateTime.day().month().year())
                                            .font(style.uiFont(size: 11)).foregroundStyle(style.secondary)
                                    }
                                    .padding(.vertical, 7).padding(.horizontal, 8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(selectedID == note.id ? style.accent.opacity(0.16) : .clear, in: .rect(cornerRadius: style.controlRadius))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).surfaceFocusRing(style)
                                .accessibilityAddTraits(selectedID == note.id ? .isSelected : [])
                            }
                        }
                        .padding(.horizontal, 10)
                    }
                    if results.isEmpty {
                        Text(query.isEmpty ? "No notes yet" : "No matching notes")
                            .font(style.uiFont(size: 12)).foregroundStyle(style.secondary).padding(.horizontal, 10)
                        Spacer(minLength: 0)
                    }
                }
                .padding(.vertical, 12).frame(width: 242)
                .disabled(composing)
                Rectangle().fill(style.border).frame(width: 1)
                detail.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            rule
            HStack {
                Text(error ?? ".foreloop/memory/")
                    .font(style.uiFont(size: 11.5)).foregroundStyle(error == nil ? style.secondary : style.alert)
                Spacer()
                if composing {
                    Button("Cancel", action: discardDraft).disabled(saving)
                    Button("Save Note", action: save)
                        .disabled(saving || title.trimmingCharacters(in: .whitespaces).isEmpty
                                  || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } else if let selected {
                    Button(context.contains(selected.relativePath) ? "Included in Handoff" : "Include in Handoff") {
                        if !model.saveProjectContextPaths(context + [selected.relativePath], for: project) {
                            error = "Couldn’t update the handoff file list."
                        }
                    }
                    .disabled(context.contains(selected.relativePath) || context.count >= 40)
                }
            }
            .padding(.horizontal, 16).frame(height: 44)
        }
        .foregroundStyle(style.ink)
        .background(style.sidebar)
        .frame(width: 740, height: 476)
        .task { await reload() }
        .onExitCommand(perform: close)
    }

    @ViewBuilder private var detail: some View {
        if composing {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Note title", text: $title).workspaceField(style).focused($titleFocused)
                TextEditor(text: $draft)
                    .font(.system(size: 12, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(style.terminal, in: .rect(cornerRadius: style.controlRadius))
                    .accessibilityLabel("Note Markdown")
            }
            .padding(16)
        } else if let selected {
            ScrollView {
                Text(verbatim: selected.markdown)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .background(style.terminal)
        } else if loading {
            ProgressView().controlSize(.small).accessibilityLabel("Loading project memory")
        } else {
            Text("Save a fact or decision for this project.")
                .font(style.uiFont(size: 12.5)).foregroundStyle(style.secondary)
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

    private var rule: some View { SurfaceRule(style: style) }
}
