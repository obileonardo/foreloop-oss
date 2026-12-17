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
        SheetFrame("Skills Library", icon: .skill, onClose: close) {
            WorkspaceIconButton(icon: .refresh, label: "Refresh Skills") { Task { await load() } }.disabled(loading)
        } side: {
            SheetList("Find a skill", query: $query, onSubmit: { selection = filtered.first?.id }) {
                if loading && skills.isEmpty {
                    WorkspaceProgress(label: "Reading skills").padding(Gap.inside).frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(filtered) { skill in
                    SheetRow(title: skill.name, detail: Array(Set(skill.locations.map(\.label))).sorted().joined(separator: " · "),
                             selected: selection == skill.id) { selection = skill.id }
                }
            }
        } content: {
            detail
        } foot: {
            SheetStatus(error ?? InterfaceLanguage.format(filtered.count == 1 ? "%@ skill" : "%@ skills", filtered.count.formatted()), alert: error != nil)
            if let selected {
                if let project = activeProject { linkMenu(for: selected, project: project) }
                WorkspaceButton("Show Source") { NSWorkspace.shared.activateFileViewerSelecting([selected.source]) }
            }
        }
        .onChange(of: query) { _, _ in
            if !filtered.contains(where: { $0.id == selection }) { selection = filtered.first?.id }
        }
        .task { await load() }
        .task(id: selection) { await loadSelection() }
        .task(id: selection) { await readActivity() }
        .workspaceModal(isPresented: request != nil, style: style) {
            if let change = request {
                let path = SkillLinks.destination(for: change.skill, target: change.target)
                ConfirmationSheet(title: change.remove ? "Remove Skill Link" : "Link Skill to Project",
                                  message: "\(change.project.name)/\(path)\n\n" + InterfaceLanguage.format("Source · %@", change.skill.folder.path),
                                  confirmTitle: change.remove ? "Unlink" : "Link", returnCancels: change.remove, style: style,
                                  onConfirm: { request = nil; apply(change) },
                                  onCancel: { request = nil })
                    .surfaceChrome(style)
            }
        }
    }

    private func linkMenu(for skill: SkillLibrary.Skill, project: RegisteredProject) -> some View {
        WorkspaceMenuButton("Project Links") {
            SkillLinks.Target.allCases.map { target in
                let name = target.title
                func item(_ words: String) -> NSMenuItem {
                    let item = NSMenuItem(title: words, action: nil, keyEquivalent: "")
                    item.isEnabled = false
                    return item
                }
                switch links[target] {
                case .unlinked:
                    return PickerMenuItem(title: InterfaceLanguage.format("Link for %@…", name), selected: false) {
                        request = LinkRequest(skill: skill, project: project, target: target, remove: false)
                    }
                case .managed:
                    return PickerMenuItem(title: InterfaceLanguage.format("Unlink from %@…", name), selected: true) {
                        request = LinkRequest(skill: skill, project: project, target: target, remove: true)
                    }
                case .existing: return item(InterfaceLanguage.format("%@ · Existing link", name))
                case .occupied: return item(InterfaceLanguage.format("%@ · Name in use", name))
                case nil: return item(InterfaceLanguage.format("%@ · Unavailable", name))
                }
            }
        } label: {
            Text(verbatim: InterfaceLanguage.text("Project Links"))
        }
        .disabled(links.isEmpty || applying)
    }

    @ViewBuilder private var detail: some View {
        if let selected {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: Gap.close) {
                    Text(verbatim: selected.name).font(style.titleFont(.heading)).lineLimit(2).accessibilityAddTraits(.isHeader)
                    if let summary = selected.summary {
                        Text(verbatim: summary).font(style.uiFont(.text)).lineSpacing(style.scale.lineSpacing(.text)).foregroundStyle(style.secondary).lineLimit(3)
                    }
                    activity
                    Text(verbatim: selected.source.path).font(style.monoFont(.label))
                        .foregroundStyle(style.secondary).lineLimit(1).truncationMode(.middle)
                        .help(InterfaceLanguage.format("Available from %@", sources(of: selected)) + "\n" + selected.source.path)
                }
                .padding(style.gaps.group).frame(maxWidth: .infinity, alignment: .leading)
                WorkspaceRule(.frame)
                SheetText(text: markdown ?? "").frame(maxHeight: .infinity)
            }
        } else {
            WorkspaceEmpty(icon: .skill, title: "Skills Library", message: "Select a skill to inspect its source.") { EmptyView() }
        }
    }

    private func sources(of skill: SkillLibrary.Skill) -> String {
        let paths = skill.locations.map { location in
            let providers = SkillLibrary.providers(at: location)
            let source = providers.isEmpty ? InterfaceLanguage.text("Project library") : providers.joined(separator: ", ")
            return [source, location.project].compactMap { $0 }.joined(separator: " / ")
        }
        return Array(Set(paths)).sorted().joined(separator: " · ")
    }

    /// Claude reports a skill by name as it runs it; the other providers report nothing.
    @ViewBuilder private var activity: some View {
        let headline: String = if let reading {
            "Claude Code · " + (reading.count == 0 ? InterfaceLanguage.text("No invocations reported")
                : InterfaceLanguage.format(reading.count == 1 ? "%@ invocation" : "%@ invocations", reading.count.formatted()) + " · "
                    + (reading.active > 0 ? InterfaceLanguage.format("%@ active", reading.active.formatted()) : InterfaceLanguage.text("Idle")))
        } else { InterfaceLanguage.text("Claude activity unavailable") }
        let last = reading?.lastUsed.map { date in
            InterfaceLanguage.format("Last used %@", date.formatted(date: .abbreviated, time: .shortened))
                + (reading?.lastProject.map { " · " + URL(fileURLWithPath: $0).lastPathComponent } ?? "")
        }
        VStack(alignment: .leading, spacing: Gap.hair) {
            Text(verbatim: headline)
                .font(style.uiFont(.text, weight: .medium))
                .accessibilityLabel(InterfaceLanguage.text("Claude skill activity"))
                .accessibilityValue(Text(verbatim: headline))
                .accessibilityIdentifier("skill-activity")
            if let last { SheetNote(last) }
            SheetNote("Other providers · Not tracked")
        }
        .workspaceHelp("New Claude sessions report activity by skill name. Other providers · Not tracked")
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        error = nil
        defer { loading = false }
        // A fixture home must not rediscover the user's skills via a registered home project.
        let home = model.skillHome
        let projects = home == URL.homeDirectory ? model.projects.entries : model.projects.entries.filter {
            $0.path.hasPrefix(home.resolvingSymlinksInPath().path + "/")
        }
        let roots = SkillLibrary.localRoots(home: home, projects: projects)
        let scan = Task.detached(priority: .userInitiated) { try SkillLibrary.scan(roots) }
        do {
            let result = try await withTaskCancellationHandler { try await scan.value } onCancel: { scan.cancel() }
            if !Task.isCancelled {
                skills = result
                if !filtered.contains(where: { $0.id == selection }) { selection = filtered.first?.id }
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

    private func close() { model.closeSheet() }
}
