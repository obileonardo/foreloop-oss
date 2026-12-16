import AppKit
import ForeloopCore
import SwiftUI

struct ProjectsPanel: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var query = ""
    @State private var candidates: [URL]?
    @State private var selected: Set<URL> = []
    @State private var discovering = false
    @State private var importError: String?
    @FocusState private var searchFocused: Bool

    private var results: [RegisteredProject] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.projects.entries.filter { text.isEmpty || $0.path.localizedCaseInsensitiveContains(text) }
            .sorted {
                if $0.pinned != $1.pinned { return $0.pinned }
                if $0.lastOpened != $1.lastOpened { return ($0.lastOpened ?? .distantPast) > ($1.lastOpened ?? .distantPast) }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }

    var body: some View {
        VStack(spacing: 0) {
            if discovering {
                WorkspaceProgress(label: InterfaceLanguage.text("Finding folders…")).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let candidates {
                importList(candidates)
            } else {
                projectList
            }
            if let error = importError ?? model.projectsError {
                Text(error).font(style.uiFont(.label)).foregroundStyle(style.alert)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(Gap.inside)
            }
            WorkspaceRule(.frame)
            footer
        }
        .foregroundStyle(style.ink)
        .background(style.chrome == .controlPanel ? Color.clear : (style.onCRT ? SeveranceDossierPalette.body : style.sidebar))
        .onExitCommand(perform: dismiss)
        .task(id: model.projectSearchRequest) {
            // Let AppKit finish moving focus away from the Space or control that opened Projects.
            await Task.yield()
            guard !Task.isCancelled, model.openWindows.last == .projects else { return }
            searchFocused = true
        }
    }

    private var projectList: some View {
        VStack(spacing: 0) {
            WorkspaceSearchField("Find a project", text: $query)
                .focused($searchFocused)
                .onSubmit {
                    if let first = results.first { model.openProject(URL(fileURLWithPath: first.path)) }
                }
                .padding(Gap.inside)
                .accessibilityIdentifier("project-search")
            if results.isEmpty {
                LayoutEmptyState(category: .projects,
                                 message: InterfaceLanguage.text(query.isEmpty ? "No projects" : "No matching projects"),
                                 style: style)
            } else {
                WorkspaceScroll {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        section("Pinned", projects: results.filter(\.pinned))
                        section("Recent", projects: results.filter { !$0.pinned && $0.lastOpened != nil })
                        section("Folders", projects: results.filter { !$0.pinned && $0.lastOpened == nil })
                    }
                    .padding(.bottom, Gap.inside)
                }
            }
        }
    }

    @ViewBuilder
    private func section(_ label: String, projects: [RegisteredProject]) -> some View {
        if !projects.isEmpty {
            FieldLabel(label)
                .padding(.horizontal, Gap.inside).padding(.top, Gap.inside).padding(.bottom, Gap.tight)
            ForEach(projects) { project in ProjectRow(project: project, model: model, style: style) }
        }
    }

    @ViewBuilder
    private func importList(_ candidates: [URL]) -> some View {
        if candidates.isEmpty {
            LayoutEmptyState(category: .projects, message: InterfaceLanguage.text("No new folders"), style: style)
        } else {
            WorkspaceScroll {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(candidates, id: \.self) { url in
                        Toggle(url.lastPathComponent, isOn: Binding(get: { selected.contains(url) }, set: { checked in
                            if checked { selected.insert(url) } else { selected.remove(url) }
                        }))
                        .toggleStyle(WorkspaceToggleStyle(kind: .check))
                        .frame(maxWidth: .infinity, minHeight: Height.row, alignment: .leading)
                        .help(url.path)
                    }
                }
                .padding(.horizontal, style.gaps.group).padding(.vertical, Gap.close)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: Gap.close) {
            if candidates != nil {
                Spacer(minLength: 0)
                WorkspaceButton("Cancel", action: dismiss)
                WorkspaceButton("Add", role: .primary) {
                    if model.importProjects(Array(selected)) { dismiss() }
                }
                .disabled(selected.isEmpty)
                .accessibilityValue(selected.count.formatted())
            } else {
                WorkspaceButton("Import…", role: .quiet, action: beginImport).disabled(discovering)
                Spacer(minLength: 0)
                WorkspaceButton("Open Folder…", icon: .folder, action: model.chooseProjectFolder)
            }
        }
        .padding(.horizontal, Gap.inside)
        .frame(height: Height.header)
    }

    private func beginImport() {
        guard let url = model.chooseImportFolder() else { return }
        discovering = true
        importError = nil
        Task {
            defer { discovering = false }
            do {
                let folders = try await Task.detached { try ProjectRegistry.discover(in: url) }.value
                candidates = folders.filter { model.projects.entry(at: $0.path) == nil }
                selected = []
            } catch {
                importError = InterfaceLanguage.text("Couldn’t read that folder.")
            }
        }
    }

    private func dismiss() {
        if candidates != nil {
            candidates = nil
            selected = []
            searchFocused = true
        } else {
            model.closeProjects()
        }
    }

}

private struct ProjectRow: View {
    let project: RegisteredProject
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var details: ProjectDetails?

    var body: some View {
        let url = URL(fileURLWithPath: project.path)
        let active = model.activeProjectPath == project.path
        // The whole row opens the project. What else can be done with it waits at its end.
        Button { model.openProject(url) } label: {
            HStack(spacing: Gap.inside) {
                CapsaGlyph(icon: .folder, size: style.glyphs.control).foregroundStyle(active ? style.ink : style.secondary)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: project.name).font(style.uiFont(.text, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    if let note { Text(verbatim: note).font(style.uiFont(.label)).foregroundStyle(style.secondary).lineLimit(1).truncationMode(.middle) }
                }
                Spacer(minLength: Height.large)
            }
        }
        .buttonStyle(WorkspaceRowStyle(selected: active, tall: true))
        .help([project.path, details?.workMethod, details?.owner].compactMap { $0 }.joined(separator: "\n"))
        .accessibilityAddTraits(active ? .isSelected : [])
        .overlay(alignment: .trailing) {
            WorkspaceMenuButton("Project actions", role: .quiet) { actions(url) } label: { EmptyView() }
                .controls(about: project.name)
                .padding(.trailing, Gap.close)
        }
        .task(id: project.path) {
            let info = await Task.detached { ProjectDetails.load(project) }.value
            if !Task.isCancelled { details = info }
        }
    }

    /// Its branch and what has changed, or that the folder has gone.
    private var note: String? {
        guard let details else { return nil }
        guard details.available else { return InterfaceLanguage.text("Folder unavailable") }
        let line = [details.branch, details.gitStatus].compactMap { $0 }.joined(separator: " · ")
        return line.isEmpty ? nil : line
    }

    private func actions(_ url: URL) -> [NSMenuItem] {
        func item(_ name: String, more: Bool = false, _ run: @escaping @MainActor () -> Void) -> NSMenuItem {
            PickerMenuItem(title: InterfaceLanguage.text(name) + (more ? "…" : ""), selected: false, choose: run)
        }
        let spaces = NSMenuItem(title: InterfaceLanguage.text("Open in Space"), action: nil, keyEquivalent: "")
        spaces.submenu = NSMenu()
        spaces.submenu?.autoenablesItems = false
        for space in model.spaces {
            let choice = PickerMenuItem(title: space.definition.name, selected: false) { model.openProject(url, in: space.id) }
            choice.isEnabled = space.resolution.isInstalled
            spaces.submenu?.addItem(choice)
        }
        return [
            spaces,
            item("Browse Files") { model.browseProjectFiles(for: project) },
            item(project.pinned ? "Unpin" : "Pin") { model.togglePinnedProject(project.id) },
            .separator(),
            item("Project Overview", more: true) { model.inspectProject(.projectOverview, for: project) },
            item("Project Context", more: true) { model.inspectProject(.projectContext, for: project) },
            item("Project Memory", more: true) { model.inspectProject(.projectMemory, for: project) },
            item("Project Transcripts", more: true) { model.inspectProject(.projectTranscripts, for: project) },
            item("Channels", more: true) { model.inspectProject(.channels, for: project) },
            .separator(),
            item("Move Project", more: true) { model.showProjectHandoff(for: project) }
        ]
    }
}
