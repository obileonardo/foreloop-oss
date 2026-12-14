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
    @Environment(\.embeddedInFloatingWindow) private var embedded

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
            if !embedded {
                HStack(spacing: 8) {
                    CapsaGlyph(icon: .folder, style: style.look.icons, size: 15).foregroundStyle(style.secondary)
                    if style.chrome == .controlPanel {
                        Text(candidates == nil ? InterfaceLanguage.text("Projects") : InterfaceLanguage.text("Import Projects"))
                            .textCase(.uppercase)
                            .font(style.uiFont(size: 12.5, weight: .semibold))
                            .tracking(1.15)
                            .accessibilityAddTraits(.isHeader)
                    } else {
                        Text(candidates == nil ? InterfaceLanguage.text("Projects") : InterfaceLanguage.text("Import Projects"))
                            .font(style.chrome == .pilotHUD ? PilotType.title(14) : style.surfaceFont(size: 14, weight: .semibold))
                            .accessibilityAddTraits(.isHeader)
                    }
                    Spacer(minLength: 0)
                    WorkspaceIconButton(icon: .close, label: "Close Projects", style: style, size: 26) { dismiss() }
                }
                .padding(.horizontal, 12)
                .frame(height: 44)
                rule
            }
            if discovering {
                ProgressView("Finding folders…").controlSize(.small).frame(maxHeight: .infinity)
            } else if let candidates {
                importList(candidates)
            } else {
                projectList
            }
            if let error = importError ?? model.projectsError {
                Text(error).font(style.surfaceFont(size: 11)).foregroundStyle(style.alert)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
            rule
            footer
        }
        .foregroundStyle(style.ink)
        .background(style.chrome == .controlPanel ? Color.clear : (style.onCRT ? SeveranceDossierPalette.body : style.sidebar))
        .onExitCommand(perform: dismiss)
        .task(id: model.projectSearchRequest) {
            // Let AppKit finish moving focus away from the Space or control that opened Projects.
            await Task.yield()
            guard !Task.isCancelled, !embedded || model.openWindows.last == .projects else { return }
            searchFocused = true
        }
    }

    @ViewBuilder private var projectSearch: some View {
        if style.chrome == .pilotHUD {
            // AppKit dims placeholder text even in the HUD. Redraw only the empty prompt in its own ink.
            TextField("", text: $query)
                .workspaceField(style)
                .accessibilityLabel("Find a project")
                .overlay(alignment: .leading) {
                    if query.isEmpty {
                        Text("Find a project").font(PilotType.value(12, weight: .regular))
                            .foregroundStyle(style.ink)
                            .padding(.leading, 10)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
        } else {
            TextField(InterfaceLanguage.text("Find a project"), text: $query).workspaceField(style)
        }
    }

    private var projectList: some View {
        VStack(spacing: 0) {
            projectSearch
                .focused($searchFocused)
                .onSubmit {
                    if let first = results.first { model.openProject(URL(fileURLWithPath: first.path)) }
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 12)
                .accessibilityIdentifier("project-search")
            if results.isEmpty {
                LayoutEmptyState(category: .projects,
                                 message: query.isEmpty ? "No projects" : "No matching projects",
                                 style: style)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        let pinned = results.filter(\.pinned)
                        let recent = results.filter { !$0.pinned && $0.lastOpened != nil }
                        let other = results.filter { !$0.pinned && $0.lastOpened == nil }
                        section("Pinned", projects: pinned)
                        section("Recent", projects: recent)
                        section("Folders", projects: other)
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 14)
                }
            }
        }
    }

    @ViewBuilder
    private func section(_ label: String, projects: [RegisteredProject]) -> some View {
        if !projects.isEmpty {
            HStack {
                instrumentLabel(label, style: style)
                Spacer(minLength: 0)
                if style.chrome == .controlPanel || style.chrome == .pilotHUD {
                    Text(projects.count, format: .number)
                        .font(style.monoFont(size: 10.5, weight: .semibold))
                        .foregroundStyle(style.mist)
                        .accessibilityLabel(projects.count == 1 ? "1 project" : "\(projects.count) projects")
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 10)
            .padding(.bottom, 5)
            ForEach(projects) { project in ProjectRow(project: project, model: model, style: style) }
        }
    }

    private func importList(_ candidates: [URL]) -> some View {
        Group {
            if candidates.isEmpty {
                LayoutEmptyState(category: .projects, message: "No new folders", style: style)
            } else {
                List(candidates, id: \.self) { url in
                    Toggle(url.lastPathComponent, isOn: Binding(get: { selected.contains(url) }, set: { checked in
                        if checked { selected.insert(url) } else { selected.remove(url) }
                    })).help(url.path)
                }
                .listStyle(.plain)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if candidates != nil {
                Button(InterfaceLanguage.text("Cancel"), action: dismiss)
                Spacer()
                Button("Add \(selected.count)") {
                    if model.importProjects(Array(selected)) { dismiss() }
                }
                .disabled(selected.isEmpty)
            } else {
                Button(InterfaceLanguage.text("Open Folder") + "…", action: model.chooseProjectFolder)
                Spacer(minLength: 0)
                Button("Import…", action: beginImport).disabled(discovering)
            }
        }
        .font(style.surfaceFont(size: 11.5, weight: .medium))
        .quietButton(style)
        .padding(.leading, 16)
        .padding(.trailing, 28)
        .frame(height: 48)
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
                importError = "Couldn’t read that folder."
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

    private var rule: some View { SurfaceRule(style: style) }
}

private struct ProjectRow: View {
    let project: RegisteredProject
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var details: ProjectDetails?

    var body: some View {
        let url = URL(fileURLWithPath: project.path)
        let active = model.activeProjectPath == project.path
        HStack(alignment: .top, spacing: 4) {
            Button { model.openProject(url) } label: {
                HStack(alignment: .top, spacing: 10) {
                    CapsaGlyph(
                        icon: .folder,
                        style: style.look.icons,
                        size: style.chrome == .siloRegister ? 20 : 14,
                        layout: style.layout,
                        framed: style.chrome == .siloRegister
                    )
                        .foregroundStyle(active ? style.focus : style.secondary)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(project.name).font(style.surfaceFont(size: 12, weight: .semibold))
                            .lineLimit(style.chrome == .controlPanel ? 2 : 1)
                            .truncationMode(style.chrome == .controlPanel ? .middle : .tail)
                        if let details {
                            if details.available {
                                if let branch = details.branch { metadata([branch, details.gitStatus].compactMap { $0 }.joined(separator: " · ")) }
                                if let workMethod = details.workMethod { metadata(workMethod) }
                                if let owner = details.owner { metadata(owner) }
                            } else {
                                metadata("Folder unavailable")
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).surfaceFocusRing(style)
            .help(project.path)
            .accessibilityAddTraits(active ? .isSelected : [])
            Menu {
                Button(project.pinned ? "Unpin" : "Pin") { model.togglePinnedProject(project.id) }
                Menu("Open in Space") {
                    ForEach(model.spaces) { space in
                        Button(space.definition.name) { model.openProject(url, in: space.id) }
                            .disabled(!space.resolution.isInstalled)
                    }
                }
                Button("Browse Files") { model.browseProjectFiles(for: project) }
                Button(InterfaceLanguage.text("Project Overview") + "…") { model.inspectProject(.projectOverview, for: project) }
                Button(InterfaceLanguage.text("Project Context") + "…") { model.inspectProject(.projectContext, for: project) }
                Button(InterfaceLanguage.text("Project Memory") + "…") { model.inspectProject(.projectMemory, for: project) }
                Button(InterfaceLanguage.text("Project Transcripts") + "…") { model.inspectProject(.projectTranscripts, for: project) }
                Button(InterfaceLanguage.text("Project Channels") + "…") { model.inspectProject(.channels, for: project) }
                Button(InterfaceLanguage.text("Move Project") + "…") { model.showProjectHandoff(for: project) }
            } label: {
                Text(InterfaceLanguage.text("Actions")).font(style.surfaceFont(size: 11, weight: .medium))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Actions for \(project.name)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(active && style.chrome != .controlPanel ? style.accent.opacity(style.isDark ? 0.20 : 0.09) : .clear,
                    in: .rect(cornerRadius: style.controlRadius))
        .workstationRegister(style, selected: active)
        .modifier(PilotRowSignal(selected: active, style: style))
        .task(id: project.path) {
            let info = await Task.detached { ProjectDetails.load(project) }.value
            if !Task.isCancelled { details = info }
        }
    }

    private func metadata(_ text: String) -> some View {
        Text(text).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(style.secondary)
            .lineLimit(1).truncationMode(.middle)
    }
}
