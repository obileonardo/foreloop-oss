import ForeloopCore
import SwiftUI

struct WorkspaceSearchView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @Environment(\.severanceProgramSize) private var programSize
    @State private var query = ""
    @State private var scope: Scope = .all
    @State private var results = WorkspaceSearch.Results()
    @State private var selectedID: String?
    @State private var searching = false
    @State private var error: String?
    @FocusState private var focused: Bool

    private enum Scope: String, CaseIterable { case project = "This Project", all = "All Projects" }
    private struct Search: Equatable {
        let query: String
        let projectPath: String?
        let projects: [RegisteredProject]
    }

    private var search: Search {
        let projectPath = scope == .project ? model.activeProjectPath : nil
        let projects = model.projects.entries.filter { projectPath == nil || $0.path == projectPath }
        return Search(query: query.trimmingCharacters(in: .whitespacesAndNewlines), projectPath: projectPath, projects: projects)
    }
    private var selected: WorkspaceSearch.Match? { results.matches.first { $0.id == selectedID } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                if style.layout.hasCustomIcons {
                    CapsaGlyph(icon: .search, style: style.look.icons, size: 24, framed: true)
                        .foregroundStyle(style.ink)
                }
                TextField("Search the workspace", text: $query)
                    .textFieldStyle(.plain)
                    .font(style.uiFont(size: 16))
                    .focused($focused)
                    .accessibilityIdentifier("workspace-search-field")
                WorkspaceSegmentedPicker(label: "Search scope", selection: $scope,
                                         options: Scope.allCases.map { .init(value: $0, title: $0.rawValue) },
                                         style: style)
                    .fixedSize()
                WorkspaceIconButton(icon: .close, label: "Close Workspace Search", style: style, size: 26, action: close)
            }
            .padding(.horizontal, 16).frame(height: 52)
            rule
            if searching {
                Text("Searching…")
                    .font(style.uiFont(size: 13))
                    .foregroundStyle(style.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if results.matches.isEmpty {
                LayoutEmptyState(
                    category: .search,
                    message: search.query.isEmpty ? "Search commands, transcripts, memory, file names and text." : "No matches",
                    style: style
                )
            } else {
                HStack(spacing: 0) {
                    List(selection: $selectedID) {
                        ForEach(WorkspaceSearch.Source.allCases, id: \.self) { source in
                            let matches = results.matches.filter { $0.source == source }
                            if !matches.isEmpty {
                                Section(source.rawValue) {
                                    ForEach(matches) { result in
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(verbatim: result.title).font(style.uiFont(size: 12, weight: .semibold))
                                            Text(result.source == .file ? result.text : URL(fileURLWithPath: result.projectPath).lastPathComponent)
                                                .font(style.uiFont(size: 11)).foregroundStyle(style.secondary)
                                        }
                                        .lineLimit(1).tag(result.id)
                                        .accessibilityIdentifier("workspace-search-result-\(source)")
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.plain).scrollContentBackground(.hidden).frame(width: 298)
                    Rectangle().fill(style.border).frame(width: 1)
                    if let selected {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(verbatim: selected.title).font(style.uiFont(size: 15, weight: .semibold))
                                    .accessibilityAddTraits(.isHeader)
                                Text(verbatim: selected.text).font(.system(size: 12, design: .monospaced))
                            }
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                        }
                        .background(style.terminal)
                    } else {
                        Spacer()
                    }
                }
            }
            rule
            HStack {
                status
                Spacer()
                if let selected, let entry = selected.file {
                    Button("Quick Look") {
                        guard let project = model.projects.entry(at: selected.projectPath),
                              model.previewProjectFile(entry, from: project) else {
                            error = "This file moved or changed. Search again for its current location."
                            return
                        }
                    }
                } else if let selected, selected.source == .history {
                    Button("Insert into Shell") { model.insertHistoryCommand(selected.text) }
                        .disabled(model.activeSpaceID != "shell" || model.activeSpace.terminalState == nil)
                }
            }
            .padding(.horizontal, 16).frame(height: 44)
        }
        .foregroundStyle(style.ink).background(style.sidebar)
        .frame(width: min(760, programSize?.width ?? 760), height: min(486, programSize?.height ?? 486))
        .onAppear { focused = true }
        .onExitCommand(perform: close)
        .task(id: search) { await load(search) }
    }

    private var status: some View {
        let unavailable = WorkspaceSearch.Source.allCases.filter(results.unavailable.contains).map(\.rawValue)
        let message = error ?? (unavailable.isEmpty
            ? (results.limited ? "Some results are omitted. Refine your search." : "")
            : "Some sources couldn’t be read: \(unavailable.joined(separator: ", "))")
        return Text(message).font(style.uiFont(size: 11)).foregroundStyle(style.secondary).lineLimit(2)
    }

    private func load(_ request: Search) async {
        searching = !request.query.isEmpty
        results = WorkspaceSearch.Results()
        selectedID = nil
        error = nil
        guard searching else { return }
        do {
            try await Task.sleep(for: .milliseconds(180))
            let matches = try await WorkspaceSearch.find(request.query, projects: request.projects, history: model.shellHistoryURL,
                                                         historyProject: request.projectPath)
            try Task.checkCancellation()
            results = matches
            selectedID = matches.matches.first?.id
            searching = false
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled { searching = false; self.error = "Couldn’t search the workspace." }
        }
    }

    private func close() { model.workspaceSheet = nil }
    private var rule: some View { SurfaceRule(style: style) }
}
