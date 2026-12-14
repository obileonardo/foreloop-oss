import ForeloopCore
import SwiftUI

struct SkillLibraryView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var skills: [SkillLibrary.Skill] = []
    @State private var query = ""
    @State private var selection: URL?
    @State private var markdown: String?
    @State private var loading = false
    @State private var error: String?
    @State private var links: [SkillLinks.Target: SkillLinks.LinkStatus] = [:]
    @State private var request: LinkRequest?
    @State private var applying = false
    @State private var reading: SkillActivityStore.Reading?

    private struct LinkRequest {
        let skill: SkillLibrary.Skill
        let project: RegisteredProject
        let target: SkillLinks.Target
        let remove: Bool
    }

    private var selected: SkillLibrary.Skill? { skills.first { $0.id == selection } }
    private var activeProject: RegisteredProject? { model.projects.entry(at: model.activeProjectPath) }
    private var filtered: [SkillLibrary.Skill] {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !terms.isEmpty else { return skills }
        return skills.filter { skill in
            let fields = [skill.name, skill.summary ?? ""] + skill.locations.flatMap { [$0.label, $0.project ?? ""] }
            return terms.allSatisfy { term in fields.contains { $0.localizedStandardContains(term) } }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                SurfaceTitle("Skills Library", style: style, icon: .skill)
                Spacer()
                WorkspaceIconButton(icon: .refresh, label: "Refresh Skills", style: style, size: 27) {
                    Task { await load() }
                }
                .disabled(loading)
                WorkspaceIconButton(icon: .close, label: "Close Skills Library", style: style, size: 27, action: close)
            }
            .padding(.horizontal, 16).frame(height: 52)
            rule
            HStack(spacing: 0) {
                VStack(spacing: 8) {
                    TextField("Find a skill", text: $query)
                        .workspaceField(style).padding(.horizontal, 10)
                        .accessibilityLabel("Find a skill")
                        .onSubmit { selection = filtered.first?.id }
                    if loading && skills.isEmpty {
                        ProgressView().controlSize(.small).accessibilityLabel("Reading skills")
                            .frame(maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(filtered) { skill in skillRow(skill) }
                            }
                            .padding(.horizontal, 10)
                        }
                    }
                }
                .padding(.vertical, 12).frame(width: 242)
                Rectangle().fill(style.border).frame(width: 1)
                detail.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            rule
            HStack {
                Text(error ?? "\(filtered.count) \(filtered.count == 1 ? "skill" : "skills")")
                    .font(style.uiFont(size: 11.5).monospacedDigit()).foregroundStyle(error == nil ? style.secondary : style.alert)
                Spacer()
                if let selected {
                    if let project = activeProject { linkMenu(for: selected, project: project) }
                    Button("Show Source") { NSWorkspace.shared.activateFileViewerSelecting([selected.source]) }
                }
            }
            .padding(.horizontal, 16).frame(height: 44)
        }
        .background(style.sidebar).foregroundStyle(style.ink)
        .frame(width: 780, height: 508)
        .task { await load() }
        .task(id: selection) { await loadSelection() }
        .task(id: selection) { await readActivity() }
        .onExitCommand(perform: close)
        .workspaceModal(isPresented: request != nil, style: style) {
            if let change = request {
                let path = SkillLinks.destination(for: change.skill, target: change.target)
                ConfirmationSheet(title: change.remove ? "Remove Skill Link" : "Link Skill to Project",
                                  message: "\(change.project.name)/\(path)\n\nSource · \(change.skill.folder.path)",
                                  confirmTitle: change.remove ? "Unlink" : "Link", returnCancels: change.remove, style: style,
                                  onConfirm: { request = nil; apply(change) },
                                  onCancel: { request = nil })
                    .surfaceChrome(style)
            }
        }
    }

    private func skillRow(_ skill: SkillLibrary.Skill) -> some View {
        Button { selection = skill.id } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(skill.name).font(style.uiFont(size: 12, weight: .semibold)).lineLimit(2)
                Text(Array(Set(skill.locations.map(\.label))).sorted().joined(separator: " · "))
                    .font(style.uiFont(size: 11)).foregroundStyle(style.secondary).lineLimit(1)
            }
            .padding(.vertical, 7).padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selection == skill.id ? style.accent.opacity(0.16) : .clear, in: .rect(cornerRadius: style.controlRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).surfaceFocusRing(style)
        .accessibilityAddTraits(selection == skill.id ? .isSelected : [])
    }

    private func linkMenu(for skill: SkillLibrary.Skill, project: RegisteredProject) -> some View {
        Menu("Project Links") {
            ForEach(SkillLinks.Target.allCases) { target in
                switch links[target] {
                case .unlinked:
                    Button("Link for \(target.title)…") { request = LinkRequest(skill: skill, project: project, target: target, remove: false) }
                case .managed:
                    Button("Unlink from \(target.title)…") { request = LinkRequest(skill: skill, project: project, target: target, remove: true) }
                case .existing:
                    Text("\(target.title) · Existing link")
                case .occupied:
                    Text("\(target.title) · Name in use")
                case nil:
                    Text("\(target.title) · Unavailable")
                }
            }
        }
        .disabled(links.isEmpty || applying)
    }

    @ViewBuilder private var detail: some View {
        if let selected {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(selected.name).font(style.uiFont(size: 18, weight: .semibold)).lineLimit(2)
                    if let summary = selected.summary {
                        Text(summary).font(style.uiFont(size: 12)).foregroundStyle(style.secondary).lineLimit(3)
                    }
                    Text(selected.source.path).font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(style.secondary).lineLimit(1).truncationMode(.middle)
                        .help(selected.source.path)
                    let paths = selected.locations.map { location in
                        let providers = SkillLibrary.providers(at: location)
                        let source = providers.isEmpty ? "Project library" : providers.joined(separator: ", ")
                        return [source, location.project].compactMap { $0 }.joined(separator: " / ")
                    }
                    Text("Available from " + Array(Set(paths)).sorted().joined(separator: " · "))
                        .font(style.uiFont(size: 11.5)).foregroundStyle(style.secondary).lineLimit(2)
                    if let reading {
                        let count = "\(reading.count) \(reading.count == 1 ? "invocation" : "invocations")"
                        let live = reading.active > 0 ? "\(reading.active) active" : "Idle"
                        let headline = reading.count == 0 ? "Claude Code · No invocations reported" : "Claude Code · \(count) · \(live)"
                        Text(verbatim: headline)
                            .font(style.uiFont(size: 12, weight: .semibold))
                            .accessibilityLabel("Claude skill activity")
                            .accessibilityValue(Text(verbatim: headline))
                            .accessibilityIdentifier("skill-activity")
                        if let date = reading.lastUsed {
                            Text("Last used \(date.formatted(date: .abbreviated, time: .shortened))" +
                                 (reading.lastProject.map { " · " + URL(fileURLWithPath: $0).lastPathComponent } ?? ""))
                                .font(style.uiFont(size: 11)).foregroundStyle(style.secondary)
                        }
                    } else {
                        Text("Claude activity unavailable").font(style.uiFont(size: 11.5)).foregroundStyle(style.secondary)
                    }
                    Text("New Claude sessions report activity by skill name. Other providers · Not tracked")
                        .font(style.uiFont(size: 11)).foregroundStyle(style.secondary)
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                rule
                ScrollView {
                    if let markdown {
                        Text(verbatim: markdown).font(.system(size: 11.5, design: .monospaced))
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(16)
                    }
                }
                .background(style.terminal)
            }
        } else {
            Text("Select a skill to inspect its source.")
                .font(style.uiFont(size: 12.5)).foregroundStyle(style.secondary)
        }
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        error = nil
        defer { loading = false }
        let roots = SkillLibrary.localRoots(home: model.skillHome, projects: model.projects.entries)
        let scan = Task.detached(priority: .userInitiated) { try SkillLibrary.scan(roots) }
        do {
            let result = try await withTaskCancellationHandler { try await scan.value } onCancel: { scan.cancel() }
            if !Task.isCancelled {
                skills = result
                if !result.contains(where: { $0.id == selection }) { selection = result.first?.id }
                else { await loadSelection() }
            }
        } catch is CancellationError {
            return
        } catch {
            self.error = "Couldn’t scan local skill folders."
        }
    }

    private func readActivity() async {
        reading = nil
        guard let skill = selected, let store = model.skillActivity else { return }
        let names = Set([skill.name, skill.folder.lastPathComponent] + skill.locations.map { $0.folder.lastPathComponent })
        while !Task.isCancelled {
            let sessions = model.liveSkillSessions
            let sample = await Task.detached(priority: .utility) {
                try? store.reading(skillNames: names, liveSessions: sessions)
            }.value
            guard !Task.isCancelled, selection == skill.id else { return }
            reading = sample
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
        }
    }

    private func loadSelection() async {
        links = [:]
        guard let selected else { markdown = nil; return }
        markdown = nil
        error = nil
        let project = activeProject
        do {
            let result = try await Task.detached {
                let contents = try SkillLibrary.markdown(for: selected)
                var statuses: [SkillLinks.Target: SkillLinks.LinkStatus] = [:]
                if let project {
                    for target in SkillLinks.Target.allCases { statuses[target] = try? SkillLinks.status(selected, target: target, project: project) }
                }
                return (contents, statuses)
            }.value
            if selection == selected.id && !Task.isCancelled {
                markdown = result.0
                links = result.1
            }
        } catch {
            if selection == selected.id && !Task.isCancelled { self.error = "Couldn’t read SKILL.md." }
        }
    }

    private func apply(_ change: LinkRequest) {
        applying = true
        Task {
            defer { applying = false }
            do {
                try await Task.detached {
                    if change.remove { try SkillLinks.unlink(change.skill, target: change.target, project: change.project) }
                    else { try SkillLinks.link(change.skill, target: change.target, project: change.project) }
                }.value
                await load()
            } catch {
                self.error = change.remove ? "Couldn’t remove the skill link." : "Couldn’t create the skill link."
            }
        }
    }

    private func close() { model.workspaceSheet = nil }
    private var rule: some View { SurfaceRule(style: style) }
}
