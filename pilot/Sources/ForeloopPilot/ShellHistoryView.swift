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
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                if style.layout.hasCustomIcons {
                    CapsaGlyph(icon: .history, style: style.look.icons, size: 24, framed: true)
                        .foregroundStyle(style.ink)
                }
                TextField("Find a command", text: $query)
                    .textFieldStyle(.plain)
                    .font(style.uiFont(size: 16))
                    .focused($focused)
                    .accessibilityIdentifier("shell-history-search")
                WorkspaceSegmentedPicker(label: "History scope", selection: $scope,
                                         options: Scope.allCases.map { .init(value: $0, title: $0.rawValue) },
                                         style: style)
                    .fixedSize()
                WorkspaceIconButton(icon: .close, label: "Close History", style: style, size: 26) {
                    model.workspaceSheet = nil
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            rule
            if entries.isEmpty {
                LayoutEmptyState(category: .history,
                                 message: loadError ? "Couldn’t read command history." : "No matching commands",
                                 style: style,
                                 isError: loadError)
            } else {
                HStack(spacing: 0) {
                    List(entries, selection: $selectedID) { entry in
                        Text(entry.command).font(.system(size: 12, design: .monospaced))
                            .lineLimit(1).truncationMode(.tail).tag(entry.id)
                            .listRowInsets(EdgeInsets(top: 7, leading: 11, bottom: 7, trailing: 11))
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .frame(width: 292)
                    Rectangle().fill(style.border).frame(width: 1)
                    if let selection {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                Text(selection.command)
                                    .font(.system(size: 13, design: .monospaced))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(14)
                                    .background(style.terminal, in: .rect(cornerRadius: style.controlRadius))
                                detail("Project", URL(fileURLWithPath: selection.project).lastPathComponent)
                                detail("Directory", selection.directory)
                                detail("Recorded", selection.recordedAt.formatted(date: .abbreviated, time: .shortened))
                            }
                            .padding(16)
                        }
                    } else {
                        Spacer()
                    }
                }
            }
            rule
            HStack {
                if model.terminalSettings.recordShellHistory != true {
                    Text("History recording is off").font(style.uiFont(size: 11.5)).foregroundStyle(style.secondary)
                }
                Spacer()
                Button("Insert into Shell") {
                    if let selection { model.insertHistoryCommand(selection.command) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selection == nil || model.activeSpaceID != "shell" || model.activeSpace.terminalState == nil)
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
        }
        .foregroundStyle(style.ink)
        .background(style.sidebar)
        .frame(width: 740, height: 476)
        .onAppear { focused = true }
        .onExitCommand { model.workspaceSheet = nil }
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
        VStack(alignment: .leading, spacing: 4) {
            instrumentLabel(label, style: style)
            Text(value).font(style.uiFont(size: 12)).textSelection(.enabled)
        }
    }

    private var rule: some View { SurfaceRule(style: style) }
}
