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
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                SurfaceTitle("Project Transcripts", style: style)
                Text(project.name).font(style.uiFont(size: 12)).foregroundStyle(style.secondary).lineLimit(1)
                Spacer(minLength: 0)
                WorkspaceMenuPicker(label: "Platform", selection: $platform,
                                    options: model.spaces.filter { $0.id != "shell" }.map {
                                        .init(value: $0.definition.name, title: $0.definition.name)
                                    } + [.init(value: "Other CLI", title: "Other CLI")],
                                    style: style)
                    .fixedSize().disabled(pending != nil || busy)
                Button("Import…", action: choose).disabled(pending != nil || busy)
                WorkspaceIconButton(icon: .close, label: "Close Project Transcripts", style: style, size: 27, action: close)
            }
            .padding(.horizontal, 16).frame(height: 52)
            rule
            HStack(spacing: 0) {
                VStack(spacing: 8) {
                    TextField("Search transcripts", text: $search).workspaceField(style)
                        .padding(.horizontal, 10)
                        .onSubmit { selectedID = filtered.first?.id }
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(filtered) { item in row(item) }
                        }
                        .padding(.horizontal, 10)
                    }
                }
                .padding(.vertical, 12).frame(width: 242)
                .disabled(pending != nil)
                Rectangle().fill(style.border).frame(width: 1)
                if let item = pending ?? selected {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text(item.title).font(style.uiFont(size: 14, weight: .semibold)).lineLimit(1)
                            Spacer()
                            Text(item.platform).font(style.uiFont(size: 11.5)).foregroundStyle(style.secondary)
                        }
                        .padding(14)
                        rule
                        ScrollView {
                            Text(verbatim: item.text).font(.system(size: 11.5, design: .monospaced)).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                        }
                        .background(style.terminal)
                    }
                } else {
                    Text(sessions.isEmpty ? "Import a Markdown, text, or JSONL export." : "Select a transcript.")
                        .font(style.uiFont(size: 12.5)).foregroundStyle(style.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            rule
            HStack {
                Text(error ?? (pending == nil ? "\(filtered.count) \(filtered.count == 1 ? "session" : "sessions")" : "Review the transcript before saving."))
                    .font(style.uiFont(size: 11.5).monospacedDigit()).foregroundStyle(error == nil ? style.secondary : style.alert).lineLimit(2)
                Spacer()
                if let pending {
                    Button("Cancel") { self.pending = nil; error = nil }.disabled(busy)
                    Button("Save Transcript") { save(pending) }.disabled(busy)
                }
            }
            .padding(.horizontal, 16).frame(height: 44)
        }
        .foregroundStyle(style.ink).background(style.sidebar)
        .frame(width: 780, height: 508)
        .task { await reload() }
        .onExitCommand(perform: close)
    }

    private func row(_ session: ProjectTranscripts.Session) -> some View {
        Button { selectedID = session.id } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(session.title).font(style.uiFont(size: 12, weight: .semibold)).lineLimit(1)
                Text("\(session.platform) · \(session.imported.formatted(date: .abbreviated, time: .omitted))")
                    .font(style.uiFont(size: 11)).foregroundStyle(style.secondary).lineLimit(1)
            }
            .padding(.vertical, 7).padding(.horizontal, 8).frame(maxWidth: .infinity, alignment: .leading)
            .background(selectedID == session.id ? style.accent.opacity(0.16) : .clear, in: .rect(cornerRadius: style.controlRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).surfaceFocusRing(style)
        .accessibilityAddTraits(selectedID == session.id ? .isSelected : [])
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
        if !busy { model.workspaceSheet = nil }
    }

    private var rule: some View { SurfaceRule(style: style) }
}
