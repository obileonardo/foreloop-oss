import ForeloopCore
import SwiftUI
import UniformTypeIdentifiers

struct ProjectTranscriptsView: View {
    @ObservedObject var model: PilotModel
    let project: RegisteredProject
    let style: WorkspaceStyle
    @State private var sessions: [ProjectTranscripts.Session] = []
    @State private var selectedID: UUID?
    @State private var search = ""
    @State private var platform = "Gemini"
    @State private var pending: ProjectTranscripts.Session?
    @State private var busy = false
    @State private var error: String?

    private var folder: URL { URL(fileURLWithPath: project.path, isDirectory: true) }
    private var selected: ProjectTranscripts.Session? { sessions.first { $0.id == selectedID } }
    private var filtered: [ProjectTranscripts.Session] {
        let term = search.trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty else { return sessions }
        return sessions.filter {
            $0.title.localizedStandardContains(term) || $0.platform.localizedStandardContains(term)
                || $0.text.localizedStandardContains(term)
        }
    }

    var body: some View {
        SheetFrame("Project Transcripts", icon: .file, detail: project.name, onClose: close) {
            WorkspacePicker(label: "Platform", selection: $platform, options: model.spaces.filter { $0.id != "shell" }.map {
                .init(value: $0.definition.name, title: $0.definition.name)
            } + [.init(value: "Other CLI", title: InterfaceLanguage.text("Other CLI"))])
                .fixedSize().disabled(pending != nil || busy)
            WorkspaceButton("Import…", action: choose).disabled(pending != nil || busy)
        } side: {
            SheetList("Search transcripts", query: $search, onSubmit: { selectedID = filtered.first?.id }) {
                ForEach(filtered) { session in
                    SheetRow(title: session.title, detail: "\(session.platform) · \(session.imported.formatted(date: .abbreviated, time: .omitted))",
                             selected: pending == nil && selectedID == session.id) { selectedID = session.id }
                }
            }
            .disabled(pending != nil)
        } content: {
            if let item = pending ?? selected {
                VStack(spacing: 0) {
                    HStack(spacing: Gap.close) {
                        Text(verbatim: item.title).font(style.titleFont(.title)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: Gap.close)
                        WorkspaceTag(text: item.platform)
                    }
                    .padding(.horizontal, style.gaps.group).frame(height: Height.header)
                    WorkspaceRule()
                    SheetText(text: item.text)
                }
            } else {
                WorkspaceEmpty(icon: .file, title: "Project Transcripts",
                               message: sessions.isEmpty ? "Import a Markdown, text, or JSONL export." : "Select a transcript.") { EmptyView() }
            }
        } foot: {
            SheetStatus(error ?? (pending == nil ? InterfaceLanguage.format(filtered.count == 1 ? "%@ session" : "%@ sessions", filtered.count.formatted())
                                    : "Review the transcript before saving."), alert: error != nil)
            if let pending {
                WorkspaceButton("Cancel") { self.pending = nil; error = nil }.disabled(busy)
                WorkspaceButton("Save Transcript", role: .primary) { save(pending) }.disabled(busy)
            }
        }
        .task { await reload() }
    }

    private func choose() {
        guard let window = NSApp.keyWindow else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "md"), UTType(filenameExtension: "markdown"),
                                     UTType(filenameExtension: "jsonl"), .plainText].compactMap { $0 }
        panel.prompt = "Preview"
        panel.beginSheetModal(for: window) { response in
            if response == .OK, let url = panel.url { prepare(url) }
        }
    }

    private func prepare(_ file: URL) {
        let platform = platform
        error = nil
        busy = true
        Task {
            defer { busy = false }
            do {
                pending = try await Task.detached { try ProjectTranscripts.preview(file: file, platform: platform) }.value
            } catch {
                self.error = "Couldn’t read this transcript. Choose a supported text export under 512 KB."
            }
        }
    }

    private func save(_ session: ProjectTranscripts.Session) {
        let folder = folder
        error = nil
        busy = true
        Task {
            defer { busy = false }
            do {
                try await Task.detached { try ProjectTranscripts.save(session, in: folder) }.value
                selectedID = session.id
                pending = nil
                await reload()
            } catch ProjectTranscripts.ImportError.customIgnoreFile {
                error = "This project has custom transcript Git rules. Review them before saving."
            } catch {
                self.error = "Couldn’t save the transcript."
            }
        }
    }

    private func reload() async {
        let folder = folder
        do {
            sessions = try await Task.detached { try ProjectTranscripts.sessions(in: folder) }.value
            if selectedID == nil { selectedID = sessions.first?.id }
        } catch {
            self.error = "Couldn’t read project transcripts."
        }
    }

    private func close() {
        if !busy { model.closeSheet() }
    }
}
