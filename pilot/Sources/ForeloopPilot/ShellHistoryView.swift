import ForeloopCore
import SwiftUI

struct ShellHistoryView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var query = ""
    @State private var scope: Scope = .project
    @State private var entries: [ShellHistoryEntry] = []
    @State private var selectedID: UUID?
    @State private var loadError = false
    @FocusState private var focused: Bool

    private enum Scope: String, CaseIterable { case project = "This Project", all = "All Projects" }

    private struct Search: Equatable {
        let query: String
        let project: String?
    }

    private var search: Search { Search(query: query, project: scope == .project ? model.activeProjectPath : nil) }
    private var selection: ShellHistoryEntry? { entries.first { $0.id == selectedID } }

    var body: some View {
        SheetFrame("Shell History", icon: .history, onClose: { model.closeSheet() }) {
            WorkspaceSegmentedPicker(label: "History scope", selection: $scope,
                                     options: Scope.allCases.map { .init(value: $0, title: InterfaceLanguage.text($0.rawValue)) })
                .fixedSize()
        } side: {
            VStack(spacing: 0) {
                WorkspaceSearchField("Find a command", text: $query)
                    .focused($focused)
                    .accessibilityIdentifier("shell-history-search")
                    .padding(Gap.inside)
                WorkspaceRule()
                SheetList(shows: selectedID.map(AnyHashable.init)) {
                    ForEach(entries) { entry in
                        SheetRow(title: entry.command, selected: entry.id == selectedID) { selectedID = entry.id }
                    }
                }
            }
            .choosesRows(entries.map(\.id), selection: $selectedID)
        } content: {
            if let selection {
                SheetPage {
                    SheetText(text: selection.command, inset: true)
                    detail("Project", URL(fileURLWithPath: selection.project).lastPathComponent)
                    detail("Directory", selection.directory)
                    detail("Recorded", selection.recordedAt.formatted(date: .abbreviated, time: .shortened))
                }
            } else {
                LayoutEmptyState(category: .history,
                                 message: loadError ? "Couldn’t read command history." : query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "No commands yet" : "No matching commands",
                                 style: style,
                                 isError: loadError)
            }
        } foot: {
            SheetStatus(model.terminalSettings.recordShellHistory == true ? nil : "History recording is off")
            WorkspaceButton("Insert into Shell", role: .primary) {
                if let selection { model.insertHistoryCommand(selection.command) }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(selection == nil || model.activeSpaceID != "shell" || model.activeSpace.terminalState == nil)
        }
        .onAppear { focused = true }
        .task(id: search) {
            guard let url = model.shellHistoryURL else { return }
            let request = search
            do {
                try await Task.sleep(for: .milliseconds(120))
                let matches = try await ShellHistory.search(in: url, query: request.query, project: request.project)
                guard !Task.isCancelled else { return }
                entries = matches
                selectedID = matches.first?.id
                loadError = false
            } catch is CancellationError {
                return
            } catch {
                entries = []
                selectedID = nil
                loadError = true
            }
        }
    }

    private func detail(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: Gap.tight) {
            FieldLabel(label)
            Text(value).font(style.uiFont(.text)).textSelection(.enabled)
        }
    }
}
