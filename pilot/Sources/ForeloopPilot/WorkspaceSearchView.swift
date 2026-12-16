import ForeloopCore
import SwiftUI

struct WorkspaceSearchView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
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
        SheetFrame("Search", icon: .search, onClose: close) {
            WorkspaceSegmentedPicker(label: "Search scope", selection: $scope,
                                     options: Scope.allCases.map { .init(value: $0, title: InterfaceLanguage.text($0.rawValue)) })
                .fixedSize()
        } side: {
            VStack(spacing: 0) {
                WorkspaceSearchField("Search the workspace", text: $query)
                    .focused($focused)
                    .accessibilityIdentifier("workspace-search-field")
                    .padding(Gap.inside)
                WorkspaceRule()
                SheetList(shows: selectedID.map(AnyHashable.init)) {
                    ForEach(WorkspaceSearch.Source.allCases, id: \.self) { source in
                        let matches = results.matches.filter { $0.source == source }
                        if !matches.isEmpty {
                            FieldLabel(source.rawValue)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, Gap.inside).padding(.top, Gap.inside).padding(.bottom, Gap.tight)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(matches) { result in
                                SheetRow(title: result.title,
                                         detail: result.source == .file ? result.text : URL(fileURLWithPath: result.projectPath).lastPathComponent,
                                         selected: result.id == selectedID) { selectedID = result.id }
                                    .accessibilityIdentifier("workspace-search-result-\(source)")
                            }
                        }
                    }
                }
            }
            .choosesRows(WorkspaceSearch.Source.allCases.flatMap { source in results.matches.filter { $0.source == source }.map(\.id) }, selection: $selectedID)
        } content: {
            if searching {
                WorkspaceProgress(label: "Searching…")
            } else if let selected {
                VStack(spacing: 0) {
                    Text(verbatim: selected.title).font(style.titleFont(.title)).lineLimit(1).truncationMode(.middle)
                        .accessibilityAddTraits(.isHeader)
                        .frame(maxWidth: .infinity, minHeight: Height.header, alignment: .leading)
                        .padding(.horizontal, style.gaps.group)
                    WorkspaceRule()
                    SheetText(text: selected.text)
                }
            } else {
                LayoutEmptyState(
                    category: .search,
                    message: search.query.isEmpty ? "Search commands, transcripts, memory, file names and text." : "No matches",
                    style: style
                )
            }
        } foot: {
            SheetStatus(status, alert: error != nil)
            if let selected, let entry = selected.file {
                WorkspaceButton("Quick Look") {
                    guard let project = model.projects.entry(at: selected.projectPath),
                          model.previewProjectFile(entry, from: project) else {
                        error = "This file moved or changed. Search again for its current location."
                        return
                    }
                }
            } else if let selected, selected.source == .history {
                WorkspaceButton("Insert into Shell") { model.insertHistoryCommand(selected.text) }
                    .disabled(model.activeSpaceID != "shell" || model.activeSpace.terminalState == nil)
            }
        }
        .onAppear { focused = true }
        .task(id: search) { await load(search) }
    }

    private var status: String? {
        if let error { return error }
        let unavailable = WorkspaceSearch.Source.allCases.filter(results.unavailable.contains).map { InterfaceLanguage.text($0.rawValue) }
        if !unavailable.isEmpty { return InterfaceLanguage.format("Some sources couldn’t be read: %@", unavailable.joined(separator: ", ")) }
        return results.limited ? "Some results are omitted. Refine your search." : nil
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

    private func close() { model.closeSheet() }
}
