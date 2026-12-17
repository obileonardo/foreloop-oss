import ForeloopCore
import SwiftUI

struct AgentRosterView: View {
    @State private var filter = ""
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var draft = AgentProfile()
    @State private var selected: UUID?
    @State private var contextPaths = ""
    @State private var writeFolders = ""
    @State private var budget = ""
    @State private var dealt: AgentProfile.Portrait?
    @State private var showArchived = false
    @State private var error: String?
    @State private var starter: AgentProfile?
    @State private var showModels = false
    @State private var preparingSession = false
    @State private var tasks: [String: [UUID: String]] = [:]

    private var sessionProject: RegisteredProject? {
        guard model.activeProjectPath != "/", model.activeProjectPath != NSHomeDirectory() else { return nil }
        return model.projects.entry(at: model.activeProjectPath)
    }
    private func canReview(_ agent: AgentProfile) -> Bool {
        SavedAgentSession.supports(agent) && model.channelStore != nil
            && model.spaces.contains { $0.id == agent.platformID && $0.resolution.isInstalled }
    }
    private enum Page { case profile, policy, preview }
    @State private var page = Page.profile
    @State private var seats: [WorkMethodProject.Seat] = []

    private var profiles: [AgentProfile] {
        model.agentRoster.profiles.filter {
            (showArchived || $0.archivedAt == nil) && (filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter)
                || $0.role.localizedCaseInsensitiveContains(filter) || $0.platformID.localizedCaseInsensitiveContains(filter))
        }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var source: AgentProfile? { model.agentRoster.profiles.first { $0.id == selected } }
    private var missingContext: [String] {
        guard model.activeProjectPath != NSHomeDirectory(), model.activeProjectPath != "/" else { return [] }
        let paths = contextPaths.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        return AgentProfile.missing(paths, in: URL(fileURLWithPath: model.activeProjectPath))
    }
    private var edit: AgentDraft { .init(profile: draft, contextPaths: contextPaths, writeFolders: writeFolders, budget: budget, dealt: dealt) }

    private var unnamed: Bool { draft.name.trimmingCharacters(in: .whitespaces).isEmpty }
    private var archived: Int { model.agentRoster.profiles.count { $0.archivedAt != nil } }

    var body: some View {
        WorkspacePage(title: "Agents", icon: .agents) {
            WorkspaceTabs(label: "Agent", selection: $page, options: [
                .init(value: .profile, title: InterfaceLanguage.text("Profile"), identifier: "agent.profile"),
                .init(value: .policy, title: InterfaceLanguage.text("Context and permissions"), identifier: "agent.policy"),
                .init(value: .preview, title: InterfaceLanguage.text("Preview"), identifier: "agent.preview")
            ], cue: { $0 == .policy ? .agentPolicy : $0 == .profile ? .profile : .tab })
        } actions: {
            WorkspaceButton("New Agent", icon: .plus) {
                filter = ""
                load(nil)
                InterfaceSounds.shared.play(.newAgent)
            }
            .accessibilityIdentifier("agent.new")
        } side: {
            list
        } content: {
            GeometryReader { geometry in profileSheet(geometry.size) }
        } foot: {
            foot
        }
        .onChange(of: edit) { _, edit in
            model.agentDrafts.keep(edit, for: source)
            error = nil
        }
        .task {
            load(model.agentDrafts.last.map { id in model.agentRoster.profiles.first { $0.id == id } } ?? profiles.first)
            let templates = model.workMethodTemplates
            seats = (try? await Task.detached { try WorkMethodProject.seats(in: templates) }.value) ?? []
        }
        .onExitCommand(perform: close)
    }

    // MARK: The list

    private var list: some View {
        VStack(spacing: 0) {
            WorkspaceSearchField("Find an agent", text: $filter).padding(Gap.inside)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    // An agent that is not saved yet is still where you are, so the list says so.
                    if selected == nil, filter.isEmpty {
                        row(draft, name: draft.name.isEmpty ? InterfaceLanguage.text("New Agent") : draft.name,
                            note: InterfaceLanguage.text("Not saved yet"), active: true) {}
                    }
                    ForEach(profiles) { agent in
                        let active = selected == agent.id
                        let unsaved = active ? edit.differs(from: agent) : model.agentDrafts.draft(agent.id) != nil
                        row(active ? draft : agent, name: agent.name,
                            note: unsaved ? InterfaceLanguage.text("Unsaved changes") : agent.archivedAt != nil ? InterfaceLanguage.text("Archived")
                                : agent.role.isEmpty ? platformName(agent.platformID) : agent.role, active: active) {
                            if selected != agent.id { load(agent); InterfaceSounds.shared.play(.profile) }
                        }
                        .accessibilityIdentifier("agent.row." + agent.name)
                    }
                    if profiles.isEmpty {
                        Text(InterfaceLanguage.text(filter.isEmpty ? "Save an agent to reuse its role and instructions across projects." : "No matching agents"))
                            .font(style.uiFont(.text)).lineSpacing(style.scale.lineSpacing(.text)).foregroundStyle(style.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(Gap.inside)
                    }
                }
            }
            if archived > 0 {
                WorkspaceRule(.quiet)
                Toggle(InterfaceLanguage.text("Show archived"), isOn: $showArchived)
                    .toggleStyle(WorkspaceToggleStyle(kind: .check))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Gap.inside).frame(height: Height.bar)
            }
        }
    }

    private func platformName(_ id: String) -> String { model.spaces.first { $0.id == id }?.definition.name ?? id.capitalized }

    private func row(_ agent: AgentProfile, name: String, note: String, active: Bool, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack(spacing: Gap.inside) {
                AgentPortrait(portrait: agent.displayedPortrait, style: style, size: PortraitSize.row)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: name).font(style.uiFont(.text, weight: .semibold)).lineLimit(1)
                    Text(verbatim: note).font(style.uiFont(.label)).foregroundStyle(style.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(WorkspaceRowStyle(selected: active, tall: true))
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    // MARK: The foot

    @ViewBuilder private var foot: some View {
        if let source {
            WorkspaceButton(source.archivedAt == nil ? "Archive" : "Restore", role: .quiet) {
                model.setAgentArchived(source.id, archived: source.archivedAt == nil)
                InterfaceSounds.shared.play(source.archivedAt == nil ? .archive : .restore)
                if source.archivedAt == nil { load(nil) }
            }
            WorkspaceButton("Duplicate", role: .quiet) { duplicate(source.id) }
        }
        Spacer(minLength: Gap.close)
        if let error = error ?? model.agentError {
            Text(error).font(style.uiFont(.text)).foregroundStyle(style.alert).lineLimit(2).multilineTextAlignment(.trailing)
        } else if unnamed {
            Text(InterfaceLanguage.text("Name the agent to save it.")).font(style.uiFont(.text)).foregroundStyle(style.secondary).lineLimit(1)
        }
        if edit.differs(from: source) {
            WorkspaceButton("Discard") {
                model.agentDrafts.discard(selected)
                load(source)
            }
            .accessibilityIdentifier("agent.discard")
        }
        if page == .preview, let source, !edit.differs(from: source) {
            if source.archivedAt == nil, ChannelProvider(rawValue: source.platformID) != nil {
                WorkspaceButton("Open Channels", role: .quiet) { model.showWorkspacePage(.channels) }
                    .accessibilityIdentifier("agent.preview.channels")
                if let project = sessionProject, canReview(source) {
                    let body = tasks[project.id]?[source.id] ?? ""
                    WorkspaceButton("Save & Review", role: .primary) {
                        preparingSession = true
                        error = nil
                        Task {
                            defer { preparingSession = false }
                            do {
                                try await model.reviewSavedAgent(source, project: project, task: body)
                                if tasks[project.id]?[source.id] == body { tasks[project.id]?[source.id] = nil }
                            } catch {
                                self.error = InterfaceLanguage.text("Couldn’t prepare this task. Check the request, profile and context files.")
                            }
                        }
                    }
                    .accessibilityIdentifier("agent.session.review")
                    .disabled(preparingSession || body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        } else {
            WorkspaceButton("Save Agent", role: .primary, action: save)
                .accessibilityIdentifier("agent.save")
                .disabled(unnamed)
        }
    }

    // MARK: The profile

    private func profileSheet(_ size: CGSize) -> some View {
        let compact = size.height < 613 || size.width < 883
        let tight = size.height < 500
        let margin = compact ? style.gaps.group : style.gaps.page
        let sheet = VStack(alignment: .leading, spacing: tight ? Gap.close : compact ? Gap.inside : style.gaps.section) {
            switch page {
            case .profile: profile(compact: compact, tight: tight, width: min(style.grid.content, size.width - 2 * margin))
            case .policy: policy(compact: compact)
            case .preview: launchPreview(compact: compact)
            }
        }
        .frame(maxWidth: style.grid.content, alignment: .leading)
        .padding(.horizontal, margin).padding(.vertical, tight ? Gap.close : compact ? Gap.inside : margin)
        .frame(maxWidth: .infinity)
        // The writing fields take whatever room is left. Where even their least height does not fit, the sheet scrolls.
        return ViewThatFits(in: .vertical) {
            sheet.frame(maxHeight: .infinity, alignment: .top)
            WorkspaceScroll { sheet }.scrollIndicators(.visible)
        }
        .id(page)
    }

    @ViewBuilder private func profile(compact: Bool, tight: Bool, width: CGFloat) -> some View {
        if selected == nil { starters }
        PortraitEditor(agent: $draft, style: style, compact: compact, animated: model.workspaceSheet == .agents)
        WorkspaceRule(.quiet)
        let layout = compact ? AnyLayout(HStackLayout(alignment: .top, spacing: style.gaps.group)) : AnyLayout(VStackLayout(alignment: .leading, spacing: style.gaps.group))
        layout {
            // Beside the writing field on a small window, the four fields take the larger share.
            identityFields(tight: tight).frame(width: compact ? (width * 0.66).rounded() : nil)
            if showModels {
                SavedModelsView(profiles: profiles, platform: draft.platformID, provider: platformName(draft.platformID),
                                current: draft.model, style: style) {
                    draft.model = $0
                    showModels = false
                }
                .id(draft.platformID)
                .frame(minHeight: Self.writing, maxHeight: .infinity, alignment: .top)
            } else {
                writing("Instructions", prompt: "What it should do, what to check, and how to report back.", text: $draft.instructions, tight: tight)
            }
        }
    }

    /// The least height a writing field keeps: its label and four lines.
    private static let writing: CGFloat = 108

    private func writing(_ label: String, prompt: String, text: Binding<String>, code: Bool = false, tight: Bool = false, identifier: String? = nil) -> some View {
        let minHeight: CGFloat = tight ? 96 : Self.writing
        return field(label) { WorkspaceEditor(label, prompt: prompt, text: text, code: code, identifier: identifier) }
            .frame(minHeight: minHeight, idealHeight: minHeight, maxHeight: .infinity)
    }

    private func field(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Gap.tight) {
            FieldLabel(label)
            content()
        }
    }

    private func identityFields(tight: Bool) -> some View {
        let platform = field("Platform") {
            WorkspacePicker(label: InterfaceLanguage.text("Platform"), selection: Binding(
                get: { draft.platformID },
                set: { if draft.platformID != $0 { draft.platformID = $0; draft.model = ""; showModels = false } }
            ), options: model.spaces.filter { $0.id != "shell" }.map {
                                    .init(value: $0.id, title: $0.definition.name)
                                }, showsLabel: false, fills: true)
        }
        let defaultModel = field("Default model") {
            HStack(spacing: Gap.close) {
                AgentModelPicker(platform: draft.platformID,
                                 binary: model.spaces.first { $0.id == draft.platformID }?.resolution.binaryPath,
                                 profiles: model.agentRoster.profiles, value: $draft.model, style: style)
                    .id(draft.platformID)
                WorkspaceIconButton(icon: .rows, label: showModels ? "Hide models" : "Saved models", role: .secondary, selected: showModels) {
                    showModels.toggle()
                    InterfaceSounds.shared.play(showModels ? .modelList : .fold)
                }
                .accessibilityIdentifier("agent.models")
            }
        }
        return VStack(alignment: .leading, spacing: tight ? Gap.close : Gap.inside) {
            HStack(spacing: style.gaps.group) {
                field("Agent name") { WorkspaceField("", text: $draft.name, name: "Agent name").accessibilityIdentifier("agent.name") }
                field("Role") { WorkspaceField("", text: $draft.role, name: "Role") }
            }
            HStack(spacing: style.gaps.group) {
                platform
                defaultModel
            }
        }
    }

    // MARK: Context and permissions

    @ViewBuilder private func policy(compact: Bool) -> some View {
        HStack(alignment: .top, spacing: compact ? style.gaps.group : style.gaps.page) {
            PortraitIdentity(agent: draft, style: style, compact: compact, animated: model.workspaceSheet == .agents)
            VStack(alignment: .leading, spacing: Gap.inside) {
                field("Extra context files") { WorkspaceEditor("Extra context files", prompt: "One path on each line, such as Docs/Guide.md", text: $contextPaths, code: true) }
                if !missingContext.isEmpty {
                    Text(InterfaceLanguage.format("Not in this project: %@", ListFormatter.localizedString(byJoining: missingContext)))
                        .font(style.uiFont(.label)).foregroundStyle(style.alert).lineLimit(2)
                        .accessibilityIdentifier("agent.context.missing")
                }
                field("Writable project folders") { WorkspaceEditor("Writable project folders", prompt: "One folder on each line, such as Sources", text: $writeFolders, code: true) }
            }
        }
        .frame(minHeight: compact ? 172 : 260, idealHeight: compact ? 172 : 260, maxHeight: .infinity)
        SectionHeader("What it may do")
        LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                  alignment: .leading, spacing: compact ? Gap.close : Gap.inside) {
            Toggle(InterfaceLanguage.text("Allow shell commands"), isOn: $draft.permissions.shell)
            Toggle(InterfaceLanguage.text("Allow network"), isOn: $draft.permissions.network)
            Toggle(InterfaceLanguage.text("Allow computer use"), isOn: $draft.permissions.computerUse)
            Toggle(InterfaceLanguage.text("Allow local commits"), isOn: $draft.permissions.commit)
            Toggle(InterfaceLanguage.text("Allow approved pushes"), isOn: $draft.permissions.push)
        }
        HStack(spacing: Gap.inside) {
            FieldLabel("Budget percent").fixedSize()
            WorkspaceField("No limit", text: $budget, name: "Budget percent").frame(width: 120)
            if !budget.isEmpty {
                Text(InterfaceLanguage.text("Managed runs pause for approval when the provider cannot measure this agent’s share."))
                    .font(style.uiFont(.label)).foregroundStyle(style.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Launch preview

    @ViewBuilder private func launchPreview(compact: Bool) -> some View {
        let space = model.spaces.first { $0.id == source?.platformID }
        let preview = AgentLaunchPreview(saved: source, draft: edit, resolution: space?.resolution)
        SectionHeader("Launch preview")
        switch preview {
        case .needsSave:
            previewNote("Save your changes to preview this agent.", id: "agent.preview.save")
        case .archived:
            previewNote("Restore this agent to preview its settings.", id: "agent.preview.restore")
        case let .blocked(installed, modelSupport, settings):
            if let agent = source {
                HStack(alignment: .top, spacing: style.gaps.page) {
                    PortraitIdentity(agent: agent, style: style, compact: compact, animated: false)
                    VStack(alignment: .leading, spacing: style.gaps.group) {
                        field("Space") {
                            previewValue(platformName(agent.platformID), status: installed ? "Installed" : "Not installed")
                        }
                        field("Default model") {
                            switch modelSupport {
                            case .providerDefault: previewValue(InterfaceLanguage.text("Provider default"))
                            case .managedOnly: previewValue(agent.model, status: canReview(agent) ? nil : "Channel only")
                            case .unsupported: previewValue(agent.model, status: "Unsupported")
                            }
                        }
                        field(canReview(agent) ? "Saved settings" : "Settings excluded from this Space") {
                            previewValue(settings.map(settingName).joined(separator: " · "))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                WorkspaceRule(.quiet)
                if canReview(agent), let project = sessionProject {
                    SectionHeader("Managed session")
                    Text(verbatim: project.name).font(style.uiFont(.text, weight: .medium)).lineLimit(1)
                        .truncationMode(.middle).help(project.path)
                    previewNote("Read-only. Save the task in Channels and review the exact input before sending.", id: "agent.session.notice")
                    writing("Task", prompt: "What should this agent do?", text: Binding(
                        get: { tasks[project.id]?[agent.id] ?? "" },
                        set: { tasks[project.id, default: [:]][agent.id] = $0; error = nil }
                    ), tight: compact, identifier: "agent.session.task")
                    .id(project.id + agent.id.uuidString)
                    .disabled(preparingSession)
                } else if canReview(agent) {
                    previewNote("Open a project to start a managed session.", id: "agent.session.project")
                } else {
                    previewNote("Launch blocked. A terminal Space can’t enforce this agent’s permissions.", id: "agent.preview.blocked")
                    previewNote("Managed sessions require an installed, supported provider, a valid model and all permissions off.", id: "agent.session.policy")
                }
            }
        }
    }

    private func previewValue(_ value: String, status: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Gap.inside) {
            Text(verbatim: value).font(style.uiFont(.text)).foregroundStyle(style.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let status {
                Text(verbatim: "·").foregroundStyle(style.secondary).accessibilityHidden(true)
                FieldLabel(status).fixedSize()
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func previewNote(_ message: String, id: String) -> some View {
        Text(verbatim: InterfaceLanguage.text(message))
            .font(style.uiFont(.text, weight: .medium)).foregroundStyle(style.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(id)
    }

    private func settingName(_ setting: AgentLaunchPreview.Setting) -> String {
        switch setting {
        case .permissions: InterfaceLanguage.text("Permissions")
        case .folders(let count): InterfaceLanguage.format("Writable folders (%@)", String(count))
        case .budget(let limit): InterfaceLanguage.format("Budget (%@)", (Double(limit) / 100).formatted(.percent))
        case .role: InterfaceLanguage.text("Role")
        case .instructions: InterfaceLanguage.text("Instructions")
        case .context(let count): InterfaceLanguage.format("Context files (%@)", String(count))
        }
    }

    // MARK: Starting points

    /// Four ready agents and every Work Method seat, to begin from. Choosing one over writing of your own asks first.
    private var starters: some View {
        ViewThatFits(in: .horizontal) {
            if !style.scale.compact { starterRow(faces: true) }
            starterRow(faces: false)
            starterRow(faces: false, heading: false)
            // Longer words in a small window: the same choices in one list.
            WorkspaceMenuButton("Start from", size: .large) {
                AgentProfile.Avatar.allCases.map { preset in PickerMenuItem(title: starterRole(preset), selected: chosen(preset)) { start(with: preset) } }
                    + (seats.isEmpty ? [] : [.separator()]) + seatItems
            } label: { Text(InterfaceLanguage.text("Start from")) }
        }
    }

    private func chosen(_ preset: AgentProfile.Avatar) -> Bool {
        starter?.avatar == preset && draft.role == starter?.role && draft.instructions == starter?.instructions
    }

    private func start(with preset: AgentProfile.Avatar) {
        replace {
            draft.avatar = preset
            draft.role = starterRole(preset)
            draft.instructions = InterfaceLanguage.text(starterInstructions(preset))
            starter = draft
            InterfaceSounds.shared.play(.starter)
        }
    }

    private var seatItems: [NSMenuItem] {
        seats.map { seat in PickerMenuItem(title: seat.name, selected: false) { start(from: seat.draft) } }
    }

    /// A small window leaves out the faces, then the heading, before it cuts a word.
    private func starterRow(faces: Bool, heading: Bool = true) -> some View {
        HStack(spacing: Gap.close) {
            if heading { FieldLabel("Start from").fixedSize() }
            SharedRoomRow(spacing: Gap.close) {
                ForEach(AgentProfile.Avatar.allCases) { preset in
                    Button { start(with: preset) } label: {
                        HStack(spacing: Gap.close) {
                            if faces { AgentPortrait(portrait: starterFace(preset), style: style, size: PortraitSize.tag) }
                            Text(starterRole(preset)).fixedSize()
                        }
                    }
                    .buttonStyle(WorkspaceButtonStyle(size: .large, selected: chosen(preset), fills: true))
                    .accessibilityAddTraits(chosen(preset) ? .isSelected : [])
                    .accessibilityHint(InterfaceLanguage.text("Start from"))
                    .accessibilityIdentifier("agent.starter." + preset.rawValue)
                }
            }
            if !seats.isEmpty {
                WorkspaceMenuButton("Templates", size: .large) { seatItems } label: { Text(InterfaceLanguage.text("More")) }
            }
        }
    }

    private func starterFace(_ preset: AgentProfile.Avatar) -> AgentProfile.Portrait {
        var agent = AgentProfile()
        agent.avatar = preset
        return agent.displayedPortrait
    }

    private func starterRole(_ preset: AgentProfile.Avatar) -> String {
        switch preset {
        case .terminal: InterfaceLanguage.text("Builder")
        case .review: InterfaceLanguage.text("Reviewer")
        case .research: InterfaceLanguage.text("Researcher")
        case .release: InterfaceLanguage.text("Release manager")
        }
    }

    /// Does it at once, unless it would write over a role or instructions typed here.
    private func replace(_ change: @escaping () -> Void) {
        let typed = !draft.role.isEmpty || !draft.instructions.isEmpty
        guard typed, draft.role != starter?.role || draft.instructions != starter?.instructions else { return change() }
        _ = model.ask(WorkspaceConfirmation(title: "Replace what you wrote?", message: "The role and instructions here have not been saved.",
                                            confirmTitle: "Replace", confirm: change))
    }

    private func starterInstructions(_ preset: AgentProfile.Avatar) -> String {
        switch preset {
        case .terminal: "Implement the requested change and report what you tested."
        case .review: "Review changes for bugs and missing tests. Cite files and lines."
        case .research: "Compare the evidence, cite sources and flag open questions."
        case .release: "Check release readiness and report blockers before publishing."
        }
    }

    /// Opens a saved agent, or a new one, with any edits to it that were not saved.
    private func load(_ profile: AgentProfile?) {
        let edit = model.agentDrafts.open(profile)
        showModels = false
        page = .profile
        starter = nil
        selected = profile?.id
        draft = edit.profile
        contextPaths = edit.contextPaths
        writeFolders = edit.writeFolders
        budget = edit.budget
        dealt = edit.dealt
        if profile == nil, draft.portrait == nil, draft.avatar == .terminal {
            dealt = .dealt(beside: model.agentRoster.profiles.map(\.displayedPortrait))
            draft.portrait = dealt
        }
        error = nil
    }

    private func start(from template: AgentProfile) {
        let open = {
            model.agentDrafts.keep(AgentDraft(template), for: nil)
            load(nil)
        }
        guard let unsaved = model.agentDrafts.draft(nil), !seats.contains(where: { !unsaved.differs(from: $0.draft) }) else { return open() }
        _ = model.ask(WorkspaceConfirmation(title: "Replace the new agent you started?", message: "It has not been saved.",
                                            confirmTitle: "Replace", confirm: open))
    }

    private func save() {
        let value = budget.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty && Int(value) == nil {
            error = InterfaceLanguage.text("Use a whole budget percentage.")
            return
        }
        let context = contextPaths.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let folders = writeFolders.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        var candidate = draft
        candidate.contextFiles = context.filter { !$0.isEmpty }
        candidate.permissions.writeFolders = folders.filter { !$0.isEmpty }
        candidate.budgetPercent = Int(value)
        candidate.archivedAt = source?.archivedAt
        do { if let agent = try model.saveAgent(candidate) { model.agentDrafts.discard(selected); load(agent); filter = ""; InterfaceSounds.shared.play(.saved) } }
        catch { self.error = InterfaceLanguage.text(error.localizedDescription) }
    }

    private func duplicate(_ id: UUID) {
        do { if let agent = try model.duplicateAgent(id) { load(agent); InterfaceSounds.shared.play(.duplicate) } }
        catch { self.error = InterfaceLanguage.text(error.localizedDescription) }
    }

    private func close() { if model.workspaceSheet == .agents { model.workspaceSheet = nil } }
}

private struct AgentModelPicker: View {
    let platform: String
    let binary: String?
    let profiles: [AgentProfile]
    @Binding var value: String
    let style: WorkspaceStyle
    @State private var models = [ProviderModel]()
    @State private var refresh = 0
    @State private var loading = false
    @State private var custom = false

    // The two actions at the end of the list, under values no model has.
    private static let types = "\0", refreshes = "\u{1}"

    private var choices: [WorkspaceChoice<String>] {
        var items = [WorkspaceChoice<String>(value: "", title: InterfaceLanguage.text("Provider default"))]
        for model in models {
            let title = model.name == model.id ? model.id : model.name + " · " + model.id
            items.append(.init(value: model.id, title: title))
        }
        for id in [value] + SavedModel.list(profiles, platform: platform, matching: "").map(\.name)
            where !items.contains(where: { $0.value == id }) {
            items.append(.init(value: id, title: id))
        }
        items.append(.init(value: Self.refreshes, title: InterfaceLanguage.text("Refresh models")))
        items.append(.init(value: Self.types, title: InterfaceLanguage.text("Enter model ID…")))
        return items
    }

    var body: some View {
        HStack(spacing: Gap.tight) {
            if custom || ChannelProvider(rawValue: platform) == nil {
                WorkspaceField("Default model", text: $value)
                    .onSubmit { custom = false }
                if custom {
                    Button(InterfaceLanguage.text("Done")) { InterfaceSounds.shared.press { custom = false } }.buttonStyle(WorkspaceButtonStyle(role: .quiet))
                }
            } else {
                WorkspacePicker(label: InterfaceLanguage.text("Default model"), selection: Binding(
                    get: { value }, set: {
                        switch $0 {
                        case Self.types: custom = true
                        case Self.refreshes: refresh += 1
                        default: value = $0
                        }
                    }
                ), options: choices, showsLabel: false, fills: true)
                    .accessibilityIdentifier("agent.provider-model")
                if loading {
                    WorkspaceProgress().accessibilityLabel(InterfaceLanguage.text("Loading models")).frame(width: Height.control)
                }
            }
        }
        .task(id: "\(binary ?? ""):\(refresh)") {
            models = []
            loading = false
            guard let provider = ChannelProvider(rawValue: platform), let binary,
                  !ProcessInfo.processInfo.arguments.contains("--probe-dir") else { return }
            loading = true
            let job = Task.detached(priority: .utility) { ProviderDiscovery.load(provider, binary: binary) }
            let rows = await withTaskCancellationHandler(operation: { await job.value }, onCancel: { job.cancel() })
            guard !Task.isCancelled else { return }
            models = rows
            loading = false
        }
    }
}

/// A row that gives every item what it needs first, and shares what is left over between them equally. Equal widths would
/// cut the longest word while the shortest still had room to spare.
private struct SharedRoomRow: Layout {
    let spacing: CGFloat

    private func widths(_ subviews: Subviews) -> [CGFloat] { subviews.map { $0.sizeThatFits(.unspecified).width } }
    private func gaps(_ subviews: Subviews) -> CGFloat { spacing * CGFloat(max(subviews.count - 1, 0)) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let needed = widths(subviews).reduce(0, +) + gaps(subviews)
        return CGSize(width: proposal.width.map { $0.isFinite ? max($0, needed) : needed } ?? needed,
                      height: subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let needed = widths(subviews)
        let extra = max(bounds.width - needed.reduce(0, +) - gaps(subviews), 0) / CGFloat(max(subviews.count, 1))
        var x = bounds.minX
        for (view, width) in zip(subviews, needed) {
            view.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width + extra, height: bounds.height))
            x += width + extra + spacing
        }
    }
}
