import ForeloopCore
import SwiftUI

struct ChannelsView: View {
    private enum Page: String, CaseIterable, Identifiable {
        case tasks = "Tasks"
        case thread = "Discussion"
        case ownership = "Files"
        case runs = "Runs"
        case inbox = "Inbox"
        var id: Self { self }

        var cue: RetroCue {
            switch self {
            case .tasks: .tasks
            case .thread: .discussion
            case .ownership: .ownership
            case .runs: .runs
            case .inbox: .inbox
            }
        }
    }

    @State private var newMembers: Set<UUID> = []
    @State private var newLead: UUID?
    @FocusState private var naming: Bool
    @State private var noting = false
    @State private var writingTask = false
    @ObservedObject var model: PilotModel
    let project: RegisteredProject
    let style: WorkspaceStyle
    @State private var channels: [ChannelStore.Channel] = []
    @State private var selected: ChannelStore.Channel?
    @State private var members: [UUID] = []
    @State private var lead: UUID?
    @State private var commands: [ChannelStore.CommandReceipt] = []
    @State private var reviews: [UUID: ChannelStore.Review] = [:]
    @State private var tickets: [ChannelStore.Ticket] = []
    @State private var worktrees: [ChannelStore.Worktree] = []
    @State private var owners: [ChannelStore.FileOwner] = []
    @State private var runs: [UUID: ChannelStore.Run] = [:]
    @State private var lastResults: [UUID: ChannelStore.Run] = [:]
    @State private var selectionRequest: UUID?
    @State private var page = Page.tasks
    @State private var claimPath = ""
    @State private var claimAgent: UUID?
    @State private var channelName = ""
    @State private var taskDrafts: [UUID: String] = [:]
    @State private var includeProject = false
    @State private var notes: [UUID: String] = [:]
    @State private var parents: [UUID: ChannelStore.DiscussionItem] = [:]
    @State private var discussion: [ChannelStore.DiscussionItem] = []
    @State private var limit = 60
    private var message: String { selected.flatMap { taskDrafts[$0.id] } ?? "" }
    @State private var creating = false
    @State private var loaded = false
    @State private var filter = ""
    @State private var lastChannel: UUID?
    @State private var busy = false
    @State private var error: String?

    private var agents: [AgentProfile] { model.agentRoster.profiles.filter { $0.archivedAt == nil } }
    /// What has been typed here and not sent. The view leaves the window with its page and with a change of layout.
    private var unsent: ChannelDraft {
        var draft = ChannelDraft()
        (draft.creating, draft.name, draft.members, draft.lead) = (creating, channelName, newMembers, newLead)
        (draft.channel, draft.tasks, draft.notes, draft.parents) = (selected?.id, taskDrafts, notes, parents)
        return draft
    }
    private var lanes: [AgentProfile] {
        model.agentRoster.profiles.filter { agent in
            members.contains(agent.id) || tickets.contains { $0.agentID == agent.id } || commands.contains { $0.agentID == agent.id }
        }
    }

    /// Writing carries its own answers, under the field. Elsewhere only a new Channel or a fault needs the foot.
    private var writing: Bool { !creating && selected != nil && (page == .tasks || page == .thread) }
    private var answers: Bool { creating || (error != nil && !writing) }

    var body: some View {
        WorkspacePage(title: "Channels", icon: .channels, footed: answers, listed: creating || !channels.isEmpty || !loaded) {
            if selected != nil, !creating {
                let options = Page.allCases.map { WorkspaceChoice(value: $0, title: InterfaceLanguage.text($0.rawValue)) }
                ViewThatFits(in: .horizontal) {
                    WorkspaceTabs(label: "Channel view", selection: $page, options: options, cue: \.cue).fixedSize()
                    WorkspacePicker(label: "Channel view", selection: $page, options: options, cue: \.cue).fixedSize()
                }
            }
        } actions: {
            if let selected, !creating { memberMenu(selected) }
            if !creating {
                WorkspaceButton("New Channel", icon: .plus) {
                    model.channelVoice.discard()
                    creating = true
                    error = nil
                    naming = true
                    InterfaceSounds.shared.play(.newChannel)
                }
                .disabled(busy).accessibilityIdentifier("channel.new")
            }
        } side: {
            channelList
        } content: {
            if creating {
                channelCreator
            } else if let selected {
                board(selected)
            } else if loaded {
                emptyPage
            }
        } foot: {
            if creating { creationFoot } else if let error { failure(error); Spacer(minLength: 0) }
        }
        .onChange(of: unsent) { _, draft in model.channelPageDrafts[project.id] = draft }
        .task {
            restoreDraft()
            await refresh()
        }
        .onChange(of: model.channelRunRevision) { _, _ in
            if let selected { Task { await refreshSelection(selected) } }
        }
        .onChange(of: page) {
            model.channelVoice.discard()
            if page == .thread, let selected { Task { await refreshSelection(selected) } }
        }
        .onDisappear { model.channelVoice.discard() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            if model.channelVoice.listening { model.channelVoice.stop() }
        }
        .onExitCommand {
            if model.workspaceSheet == .channels && !busy {
                if creating { cancelCreation() } else { close() }
            }
        }
    }

    private var draft: String { page == .thread ? selected.flatMap { notes[$0.id] } ?? "" : message }

    private var quotedResult: ChannelStore.DiscussionItem? {
        guard page == .thread, let selected, let item = parents[selected.id], item.kind == .run,
              item.status == ChannelStore.Run.State.completed.rawValue else { return nil }
        return item
    }

    private var route: [ChannelStore.Assignment] {
        guard !creating, selected != nil, page == .tasks || page == .thread,
              !draft.isEmpty, page != .thread || selected.flatMap({ parents[$0.id] }) == nil || quotedResult != nil else { return [] }
        return (try? ChannelStore.delivery(draft, members: agents.filter { members.contains($0.id) }, lead: lead)) ?? []
    }

    private func unavailableReason(_ route: [ChannelStore.Assignment]) -> String? {
        for step in route {
            let agent = step.agent
            if !ManagedChannelRun.supports(agent) {
                return agent.name + " · " + InterfaceLanguage.text("Send needs a supported model with shell, Git, network and computer use off.")
            }
            if model.spaces.first(where: { $0.id == agent.platformID })?.resolution.binaryPath == nil {
                return agent.name + " · " + InterfaceLanguage.text("Install the provider CLI to send.")
            }
        }
        return nil
    }

    /// Who gets this, in order, before anything is sent.
    private func routeSummary(_ route: [ChannelStore.Assignment]) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Gap.inside) {
                steps(route)
                Spacer(minLength: Gap.inside)
                contextChoice
            }
            VStack(alignment: .leading, spacing: Gap.close) {
                ScrollView(.horizontal) { steps(route) }.scrollIndicators(.never)
                contextChoice
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func steps(_ route: [ChannelStore.Assignment]) -> some View {
        HStack(spacing: Gap.close) {
            ForEach(Array(route.enumerated()), id: \.offset) { index, step in
                let provider = ChannelProvider(rawValue: step.agent.platformID)?.title ?? step.agent.platformID
                if index > 0 { CapsaGlyph(icon: .chevronRight, size: style.glyphs.inline).foregroundStyle(style.tertiary).accessibilityHidden(true) }
                AgentPortrait(portrait: step.agent.displayedPortrait, style: style, size: PortraitSize.tag)
                Text(verbatim: step.agent.name).font(style.uiFont(.text, weight: .semibold))
                Text(verbatim: provider + (step.agent.model.isEmpty ? "" : " / " + step.agent.model))
                    .font(style.uiFont(.label)).foregroundStyle(style.secondary)
            }
        }
        .lineLimit(1).fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(InterfaceLanguage.text("Sends to"))
    }

    private var contextChoice: some View {
        Toggle(InterfaceLanguage.text("Review with project context"), isOn: $includeProject)
            .toggleStyle(WorkspaceToggleStyle(kind: .check)).fixedSize().disabled(busy)
    }

    /// The writing field, who it goes to once there is something to send, and what can be done with it.
    private func composer<Field: View>(@ViewBuilder _ field: () -> Field) -> some View {
        let preview = route
        return VStack(alignment: .leading, spacing: Gap.close) {
            field().frame(height: style.compact ? 48 : 60)
            if !preview.isEmpty { routeSummary(preview) }
            HStack(spacing: Gap.close) { answerRow(preview) }.frame(minHeight: Height.control)
        }
        .padding(.horizontal, style.gaps.group).padding(.vertical, Gap.inside)
        .background(style.pageRail)
        .overlay(alignment: .top) { WorkspaceRule(.frame) }
    }

    @ViewBuilder private var creationFoot: some View {
        if let error { failure(error) } else if channelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text(InterfaceLanguage.text("Name the Channel to create it.")).font(style.uiFont(.text)).foregroundStyle(style.secondary).lineLimit(1)
        }
        Spacer(minLength: Gap.close)
        WorkspaceButton("Cancel") {
            cancelCreation()
            InterfaceSounds.shared.play(.cancel)
        }
        WorkspaceButton("Create", role: .primary, action: create)
            .disabled(busy || channelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("channel.create")
    }

    private func failure(_ text: String) -> some View {
        Text(verbatim: text).font(style.uiFont(.text)).foregroundStyle(style.alert).lineLimit(2).help(text)
    }

    @ViewBuilder private func answerRow(_ preview: [ChannelStore.Assignment]) -> some View {
        let unavailable = unavailableReason(preview)
        let late = model.channelDeliveryError
        if let problem = error ?? unavailable ?? (late?.0 == selected?.id ? late?.1 : nil) {
            failure(problem)
        } else if !preview.isEmpty {
            Text(InterfaceLanguage.text(quotedResult != nil ? "Includes the selected reply in full." :
                preview.count == 1 ? "Uses your provider account." : "Each agent gets earlier replies in this send."))
                .font(style.uiFont(.text)).foregroundStyle(style.secondary).lineLimit(2)
        }
        Spacer(minLength: Gap.close)
        if let selected {
            ChannelVoiceControls(dictation: model.channelVoice, style: style) { transcript in
                if page == .tasks {
                    taskDrafts[selected.id] = message.isEmpty ? transcript : message + " " + transcript
                } else {
                    let draft = notes[selected.id] ?? ""
                    notes[selected.id] = draft.isEmpty ? transcript : draft + " " + transcript
                }
            }
            .disabled(busy)
            if page == .thread {
                WorkspaceButton("Add Note", role: preview.isEmpty ? .primary : .secondary) { addNote(selected) }
                    .accessibilityIdentifier("channel.add-note")
                    .disabled(busy || (notes[selected.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else {
                taskAnswers(preview)
            }
            if !preview.isEmpty {
                let review = model.channelPolicy == .ask || includeProject
                WorkspaceButton(preview.count > 1 ? InterfaceLanguage.format(review ? "Review send to %@ agents…" : "Send to %@ agents", String(preview.count))
                                    : review ? "Review Send…" : "Send", role: .primary) { send(selected, preview) }
                    .accessibilityIdentifier("channel.send").disabled(busy || unavailable != nil)
            }
        }
    }

    @ViewBuilder private func taskAnswers(_ preview: [ChannelStore.Assignment]) -> some View {
        let parsed = try? ChannelCommand.parse(message, members: agents.filter { members.contains($0.id) })
        let prompt = parsed?.kind == .prompt
        if prompt || !preview.isEmpty {
            WorkspaceButton("Save Task") { post(taskOnly: true) }.disabled(busy)
        }
        if preview.isEmpty {
            WorkspaceButton(parsed.map { InterfaceLanguage.format("Review %@…", InterfaceLanguage.text($0.kind.rawValue)) } ?? "Save Task", role: .primary) { post() }
                .disabled(message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy)
        } else if prompt {
            WorkspaceButton("Review in Terminal…") { post() }.disabled(busy)
        }
    }

    private func send(_ channel: ChannelStore.Channel, _ preview: [ChannelStore.Assignment]) {
        let body = draft, thread = page == .thread, include = includeProject, source = quotedResult
        perform { _ in
            try await model.sendChannelTask(body, preview: preview, channel: channel, project: project, includeProject: include, quoting: source)
            sent(body, in: channel, asNote: thread, replyingTo: source?.id)
            includeProject = false
            await refreshSelection(channel)
        }
    }

    /// Clears text once it is sent. The page may have closed meanwhile, so the kept copy is cleared as well.
    private func sent(_ body: String, in channel: ChannelStore.Channel, asNote: Bool, replyingTo parent: String? = nil) {
        var draft = unsent
        draft.sent(body, in: channel.id, asNote: asNote, replyingTo: parent)
        (taskDrafts, notes, parents) = (draft.tasks, draft.notes, draft.parents)
        model.channelPageDrafts[project.id]?.sent(body, in: channel.id, asNote: asNote, replyingTo: parent)
    }

    private func cancelCreation() {
        model.channelPageDrafts[project.id]?.clearForm()
        creating = false
        newLead = nil
        newMembers.removeAll()
        filter = ""
        channelName = ""
        error = nil
    }

    // MARK: The list

    private var channelList: some View {
        WorkspaceScroll {
            LazyVStack(spacing: 0) {
                if creating {
                    channelRow(channelName.isEmpty ? InterfaceLanguage.text("New Channel") : channelName,
                               note: InterfaceLanguage.text("Not saved yet"), active: true) {}
                }
                ForEach(channels) { channel in
                    let active = !creating && channel == selected
                    channelRow(channel.name, note: active ? summary : nil, active: active) {
                        guard !busy, !active else { return }
                        creating = false
                        choose(channel)
                        InterfaceSounds.shared.play(.channel)
                    }
                }
            }
            .padding(.vertical, Gap.inside)
        }
    }

    /// How far the open Channel has come, said once, beside its name.
    private var summary: String {
        tickets.isEmpty ? InterfaceLanguage.text("No tasks yet.")
            : String.localizedStringWithFormat(InterfaceLanguage.text("%@ of %@ done"), tickets.count { $0.state == .done }.formatted(), tickets.count.formatted())
    }

    private func channelRow(_ name: String, note: String?, active: Bool, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack(spacing: Gap.inside) {
                CapsaGlyph(icon: .channels, size: style.glyphs.control).foregroundStyle(active ? style.ink : style.secondary).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: name).font(style.uiFont(.text, weight: .semibold)).lineLimit(1)
                    if let note { Text(verbatim: note).font(style.uiFont(.label)).foregroundStyle(style.secondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(WorkspaceRowStyle(selected: active, tall: true))
        .help(name)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var emptyPage: some View {
        VStack(spacing: style.gaps.group) {
            WorkspaceIllustration(style: style, agents: agents)
            VStack(spacing: Gap.tight) {
                Text(InterfaceLanguage.text("Create a Channel to assign project tasks."))
                    .font(style.titleFont(.title)).accessibilityAddTraits(.isHeader)
                Text(InterfaceLanguage.text("Keep agent replies, notes and file ownership together."))
                    .font(style.uiFont(.text)).foregroundStyle(style.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, style.gaps.section)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Members

    /// The faces of everyone here. Opening it says who leads and who is in.
    private func memberMenu(_ channel: ChannelStore.Channel) -> some View {
        let present = agents.filter { members.contains($0.id) }
        let names = present.map(\.name).joined(separator: ", ")
        return WorkspaceMenuButton("Members", help: names.isEmpty ? nil : names) {
            let lead = NSMenuItem(title: InterfaceLanguage.text("Channel Lead"), action: nil, keyEquivalent: "")
            lead.submenu = NSMenu()
            lead.submenu?.items = [PickerMenuItem(title: InterfaceLanguage.text("Unassigned"), selected: self.lead == nil) { chooseLead(nil, channel: channel) }]
                + present.map { agent in PickerMenuItem(title: agent.name, selected: self.lead == agent.id) { chooseLead(agent.id, channel: channel) } }
            return agents.map { agent in
                PickerMenuItem(title: agent.name, selected: members.contains(agent.id)) { changeMember(agent, channel: channel) }
            } + (present.isEmpty ? [] : [.separator(), lead])
        } label: {
            HStack(spacing: Gap.close) {
                if present.isEmpty { Text(InterfaceLanguage.text("Members")) } else { PortraitStack(agents: present) }
            }
        }
        .accessibilityValue(names)
        .disabled(busy || agents.isEmpty)
    }

    // MARK: A new Channel

    private var channelCreator: some View {
        let shown = agents.filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) || $0.role.localizedCaseInsensitiveContains(filter) }
        return WorkspaceScroll {
            VStack(alignment: .leading, spacing: style.gaps.section) {
                HStack(alignment: .bottom, spacing: style.gaps.section) {
                    VStack(alignment: .leading, spacing: style.gaps.group) {
                        VStack(alignment: .leading, spacing: Gap.tight) {
                            FieldLabel("Channel name")
                            WorkspaceField("", text: $channelName, name: "Channel name").focused($naming).accessibilityIdentifier("channel.name")
                        }
                        VStack(alignment: .leading, spacing: Gap.tight) {
                            FieldLabel("Channel Lead")
                            WorkspacePicker(label: "Channel Lead", selection: $newLead, options: [.init(value: nil, title: InterfaceLanguage.text("Unassigned"))] +
                                agents.filter { newMembers.contains($0.id) }.map { .init(value: Optional($0.id), title: $0.name) }, fills: true, cue: { _ in .lead })
                                .disabled(newMembers.isEmpty)
                        }
                    }
                    WorkspaceIllustration(style: style, agents: agents.filter { newMembers.contains($0.id) })
                }
                Text(InterfaceLanguage.text("The lead receives general tasks. An @mention goes to the named member."))
                    .font(style.uiFont(.text)).lineSpacing(style.scale.lineSpacing(.text))
                    .foregroundStyle(style.secondary).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: Gap.inside) {
                    SectionHeader(title: InterfaceLanguage.text("Members")) {
                        if !newMembers.isEmpty { Text(newMembers.count.formatted()).font(style.monoFont(.text)).foregroundStyle(style.secondary) }
                    }
                    if agents.isEmpty {
                        HStack(spacing: Gap.inside) {
                            Text(InterfaceLanguage.text("Save an agent in Agents to add it here. You can also add members later."))
                                .font(style.uiFont(.text)).foregroundStyle(style.secondary).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: Gap.close)
                            WorkspaceButton("Agents", icon: .agents) { model.showAgents() }
                        }
                    } else {
                        if agents.count > 6 { WorkspaceSearchField("Find an agent", text: $filter) }
                        if shown.isEmpty { Text(InterfaceLanguage.text("No matching agents")).font(style.uiFont(.text)).foregroundStyle(style.secondary) }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: style.grid.gutter), count: 2), spacing: style.grid.gutter) {
                            ForEach(shown) { candidate($0) }
                        }
                    }
                }
            }
            .modifier(PageColumn())
        }
        .background(style.pageGround).disabled(busy)
    }

    private func candidate(_ agent: AgentProfile) -> some View {
        let picked = newMembers.contains(agent.id)
        return Button {
            if picked {
                newMembers.remove(agent.id)
                if newLead == agent.id { newLead = nil }
            } else { newMembers.insert(agent.id) }
            InterfaceSounds.shared.play(picked ? .removeMember : .member)
        } label: {
            HStack(spacing: Gap.inside) {
                AgentPortrait(portrait: agent.displayedPortrait, style: style, size: PortraitSize.card)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: agent.name).font(style.uiFont(.text, weight: .semibold))
                    Text(verbatim: agent.role.isEmpty ? agent.platformID.capitalized : agent.role)
                        .font(style.uiFont(.label)).foregroundStyle(style.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                CapsaGlyph(icon: .done, size: style.glyphs.control).opacity(picked ? 1 : 0)
            }
            .padding(Gap.inside).frame(maxWidth: .infinity)
            .background { CardFace(selected: picked, list: true) }
            .contentShape(Rectangle())
        }
        .buttonStyle(WorkspaceBareStyle())
        .accessibilityIdentifier("channel.member." + agent.id.uuidString)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    // MARK: The open Channel

    @ViewBuilder private func board(_ channel: ChannelStore.Channel) -> some View {
        switch page {
        case .thread:
            VStack(spacing: 0) {
                ChannelDiscussionView(agents: model.agentRoster.profiles, items: Array(discussion.suffix(limit)), style: style,
                                      parent: $parents[channel.id],
                                      showOlder: discussion.count > limit ? {
                                          limit = min(500, limit + 60)
                                          Task { await refreshSelection(channel) }
                                      } : nil) { noting = true }
                    .id(channel.id)
                composer {
                    WorkspaceEditor("Channel note", prompt: "Write a note, or @mention an agent to ask it.",
                                    text: Binding(get: { notes[channel.id] ?? "" }, set: { notes[channel.id] = $0 }),
                                    focus: $noting, identifier: "channel.note")
                }
            }
        case .inbox:
            if let store = model.channelStore {
                ChannelInboxView(store: store, channel: channel, members: agents.filter { members.contains($0.id) }, style: style)
                    .id(channel.id)
            }
        case .ownership:
            ownership(channel)
        case .runs:
            if let store = model.channelStore {
                ChannelRunHistory(store: store, channel: channel, tickets: tickets, agents: model.agentRoster.profiles, members: members,
                                  revision: model.channelRunRevision, style: style)
                    .id(channel.id)
            }
        case .tasks:
            VStack(spacing: 0) {
                taskBoard(channel)
                composer {
                    WorkspaceEditor("Task with optional agent mentions", prompt: taskPrompt,
                                    text: Binding(get: { taskDrafts[channel.id] ?? "" }, set: { taskDrafts[channel.id] = $0 }),
                                    focus: $writingTask, identifier: "channel.composer")
                }
            }
        }
    }

    private var taskPrompt: String {
        (agents.first { $0.id == lead }.map { InterfaceLanguage.format("Describe a task for %@, or @mention other agents.", $0.name) }
            ?? InterfaceLanguage.text("Describe a task and @mention who should do it."))
            + "\n" + InterfaceLanguage.text("!command and /use run after you review them.")
    }

    /// Nothing claimed shows in the middle of the page, under the form, instead of hanging from it.
    @ViewBuilder private func ownership(_ channel: ChannelStore.Channel) -> some View {
        if owners.isEmpty {
            VStack(spacing: 0) {
                claimForm(channel).modifier(PageColumn())
                WorkspaceEmpty(icon: .file, title: "No files claimed", message: "Claim a file so only one agent edits it at a time.") { EmptyView() }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            WorkspaceScroll {
                VStack(alignment: .leading, spacing: style.gaps.group) {
                    claimForm(channel)
                    LazyVStack(spacing: 0) {
                        ForEach(owners) { owner in
                            WorkspaceRule(.quiet)
                            let agent = model.agentRoster.profiles.first { $0.id == owner.agentID }
                            HStack(spacing: Gap.inside) {
                                if let agent { AgentPortrait(portrait: agent.displayedPortrait, style: style, size: PortraitSize.row) }
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(verbatim: owner.path).font(style.monoFont(.text)).lineLimit(1).truncationMode(.middle).help(owner.path)
                                    Text(verbatim: agent?.name ?? InterfaceLanguage.text("Former agent"))
                                        .font(style.uiFont(.label)).foregroundStyle(style.secondary)
                                }
                                Spacer(minLength: Gap.close)
                                WorkspaceButton("Release", role: .quiet) {
                                    perform { store in
                                        try await Task.detached { try store.release(owner, in: channel) }.value
                                        await refreshSelection(channel)
                                    }
                                }
                                .controls(about: owner.path)
                                .disabled(busy)
                            }
                            .frame(minHeight: Height.header)
                        }
                        WorkspaceRule(.quiet)
                    }
                }
                .modifier(PageColumn())
            }
        }
    }

    private func claimForm(_ channel: ChannelStore.Channel) -> some View {
        HStack(spacing: Gap.close) {
            WorkspaceField("Project-relative path", text: $claimPath)
            WorkspacePicker(label: "File owner", selection: $claimAgent, options: [.init(value: nil, title: InterfaceLanguage.text("Choose member"))]
                            + agents.filter { members.contains($0.id) }.map { .init(value: Optional($0.id), title: $0.name) })
                .fixedSize()
            WorkspaceButton("Claim") {
                if let claimAgent {
                    let path = claimPath
                    perform { store in
                        try await Task.detached { try store.claim(path, for: claimAgent, in: channel) }.value
                        claimPath = ""
                        await refreshSelection(channel)
                    }
                }
            }
            .disabled(claimPath.trimmingCharacters(in: .whitespaces).isEmpty || claimAgent == nil || busy)
        }
    }

    private func taskBoard(_ channel: ChannelStore.Channel) -> some View {
        let roster = lanes
        let unassigned = roster.isEmpty || tickets.contains { $0.agentID == nil } || commands.contains { $0.agentID == nil }
        let count = roster.count + (unassigned ? 1 : 0)
        return GeometryReader { board in
            // A column for each owner while they all fit. Past that they wrap and the board scrolls, never the composer.
            let gap = style.grid.gutter
            let margin = style.gaps.group
            let room = max(1, min(count, 5, Int((board.size.width - 2 * margin + gap) / (240 + gap))))
            // One lane alone on the last row leaves a hole beside it. One column fewer fills the rows.
            let columns = room > 2 && room < count && count % room == 1 ? room - 1 : room
            let compact = columns < count
            let length = compact ? 0 : max(0, board.size.height - margin * 2)
            let item = GridItem(.flexible(minimum: 0), spacing: gap, alignment: .topLeading)
            WorkspaceScroll {
                LazyVGrid(columns: Array(repeating: item, count: columns), spacing: gap) {
                    if unassigned { lane(nil, channel: channel, length: length) }
                    ForEach(roster) { lane($0, channel: channel, length: length) }
                }
                .padding(margin)
            }
            .id(channel.id)
        }
    }

    private func lane(_ agent: AgentProfile?, channel: ChannelStore.Channel, length: CGFloat) -> some View {
        let owned = tickets.filter { $0.agentID == agent?.id }
        let receipts = commands.filter { $0.agentID == agent?.id }
        return VStack(alignment: .leading, spacing: 0) {
            laneHeader(agent, channel: channel, count: owned.count)
            WorkspaceRule(.frame)
            VStack(alignment: .leading, spacing: Gap.close) {
                if owned.isEmpty && receipts.isEmpty {
                    Text(InterfaceLanguage.text("No tasks yet."))
                        .font(style.uiFont(.text)).foregroundStyle(style.tertiary)
                        .frame(maxWidth: .infinity).padding(.vertical, style.gaps.group)
                }
                if let agent {
                    ChannelActivityView(tickets: owned, runs: runs, result: lastResults[agent.id],
                                        claims: owners.filter { $0.agentID == agent.id }.map(\.path), style: style)
                        .id(agent.id)
                }
                ForEach(receipts) { receipt in
                    VStack(alignment: .leading, spacing: Gap.tight) {
                        Text(InterfaceLanguage.text(receipt.kind.rawValue) + " · " + InterfaceLanguage.text(receipt.status)).font(style.uiFont(.label, weight: .semibold))
                        Text(receipt.text).font(style.uiFont(.text)).textSelection(.enabled)
                        if !receipt.output.isEmpty {
                            WorkspaceDisclosure("Output") {
                                Text(verbatim: receipt.output).font(style.monoFont(.label)).textSelection(.enabled)
                            }
                        }
                    }
                    .modifier(LaneCard())
                }
                ForEach(owned) { ticketCard($0, agent: agent, channel: channel) }
            }
            .padding(Gap.close)
        }
        .frame(maxWidth: .infinity, minHeight: length, maxHeight: .infinity, alignment: .topLeading)
        .background { CardFace(list: true) }
        .controls(about: agent?.name ?? "")
    }

    private func laneHeader(_ agent: AgentProfile?, channel: ChannelStore.Channel, count: Int) -> some View {
        HStack(spacing: Gap.inside) {
            if let agent { person(agent, channel: channel) } else {
                Text(verbatim: InterfaceLanguage.text("Unassigned")).font(style.uiFont(.title, weight: .semibold)).lineLimit(1)
            }
            Spacer(minLength: 0)
            if count > 0 {
                Text(count.formatted()).font(style.monoFont(.title, weight: .semibold)).foregroundStyle(style.secondary)
                    .accessibilityLabel(InterfaceLanguage.text("Tasks")).accessibilityValue(count.formatted())
            }
            if let agent { worktreeAction(agent, channel: channel) }
        }
        .padding(.horizontal, Gap.inside)
        .frame(height: 64)
    }

    /// Who a column belongs to. Pressing it starts a task for them, so nobody has to know how a mention is spelled.
    private func person(_ agent: AgentProfile, channel: ChannelStore.Channel) -> some View {
        let active = tickets.contains { $0.agentID == agent.id && runs[$0.id]?.state == .running }
        let mention = "@" + ChannelStore.handle(agent)
        let leads = lead == agent.id
        return Button {
            let written = message.trimmingCharacters(in: .whitespacesAndNewlines)
            if !written.contains(mention) { taskDrafts[channel.id] = written.isEmpty ? mention + " " : written + " " + mention + " " }
            writingTask = true
            InterfaceSounds.shared.play(.member)
        } label: {
            HStack(spacing: Gap.inside) {
                AgentPortrait(portrait: agent.displayedPortrait, style: style, size: PortraitSize.card, status: active ? .working : nil)
                VStack(alignment: .leading, spacing: Gap.hair) {
                    if leads {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: Gap.close) {
                                Text(verbatim: agent.name).font(style.uiFont(.title, weight: .semibold)).fixedSize()
                                WorkspaceTag(text: InterfaceLanguage.text("Lead"), lit: true).fixedSize()
                            }
                            VStack(alignment: .leading, spacing: Gap.hair) {
                                Text(verbatim: agent.name).font(style.uiFont(.title, weight: .semibold)).lineLimit(1)
                                WorkspaceTag(text: InterfaceLanguage.text("Lead"), lit: true)
                            }
                        }
                    } else {
                        Text(verbatim: agent.name).font(style.uiFont(.title, weight: .semibold)).lineLimit(1)
                    }
                    Text(verbatim: agent.role.isEmpty ? mention : agent.role).font(style.uiFont(.label)).foregroundStyle(style.secondary)
                        .lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(WorkspaceBareStyle())
        .disabled(busy || !members.contains(agent.id))
        .help(InterfaceLanguage.format("Start a task for %@", mention))
        .accessibilityLabel(agent.name + (leads ? ", " + InterfaceLanguage.text("Channel Lead") : ""))
        .accessibilityHint(InterfaceLanguage.format("Start a task for %@", mention))
    }

    @ViewBuilder
    private func worktreeAction(_ agent: AgentProfile, channel: ChannelStore.Channel) -> some View {
        let worktree = worktrees.first { $0.agentID == agent.id }
        if worktree != nil || (members.contains(agent.id) && agent.archivedAt == nil) {
            WorkspaceIconButton(icon: worktree == nil ? .branch : .gitFolder, label: worktree == nil ? "Prepare Worktree…" : "Open Worktree") {
                if let worktree {
                    close()
                    model.openProject(URL(fileURLWithPath: worktree.path, isDirectory: true), in: "shell")
                } else {
                    chooseWorktreeParent(for: agent, channel: channel)
                }
            }
            .accessibilityIdentifier("channel.worktree." + agent.id.uuidString)
            .disabled(busy)
        }
    }

    private func ticketCard(_ ticket: ChannelStore.Ticket, agent: AgentProfile?, channel: ChannelStore.Channel) -> some View {
        let tree = worktrees.first { $0.agentID == ticket.agentID }
        let run = runs[ticket.id]
        let running = run?.state.isUnderWay == true
        let managed = agent.map { members.contains($0.id) && ManagedChannelRun.supports($0) } == true
        return VStack(alignment: .leading, spacing: Gap.inside) {
            Text(verbatim: ticket.text)
                .font(style.uiFont(.text)).lineSpacing(style.scale.lineSpacing(.text)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Gap.tight) {
                    stateMenu(ticket, channel: channel, running: running)
                    Spacer(minLength: Gap.close)
                    ticketActions(ticket, agent: managed ? agent : nil, channel: channel, tree: tree, running: running)
                }
                VStack(alignment: .leading, spacing: Gap.close) {
                    stateMenu(ticket, channel: channel, running: running)
                    HStack(spacing: Gap.tight) { ticketActions(ticket, agent: managed ? agent : nil, channel: channel, tree: tree, running: running) }
                }
            }
            reviewMenu(ticket, channel: channel)
            if let run {
                WorkspaceRule(.quiet)
                ChannelRunSummary(run: run, style: style)
            }
        }
        .controls(about: ticket.text)
        .modifier(LaneCard())
    }

    private func reviewMenu(_ ticket: ChannelStore.Ticket, channel: ChannelStore.Channel) -> some View {
        let review = reviews[ticket.id]
        var choices: [WorkspaceChoice<ChannelStore.Review.Trigger?>] = [
            .init(value: nil, title: InterfaceLanguage.text("No review queued")),
            .init(value: .hour, title: InterfaceLanguage.text("Review in one hour")),
            .init(value: .retry, title: InterfaceLanguage.text("Review retry on failure"))
        ]
        let blocked = ChannelStore.Review.blockedSources(for: ticket.id, reviews: reviews)
        for source in tickets where !blocked.contains(source.id) {
            choices.append(.init(value: .after(source.id),
                                 title: InterfaceLanguage.format("After success · %@", String(source.text.prefix(36)))))
        }
        return VStack(alignment: .leading, spacing: Gap.tight) {
            WorkspacePicker(label: "Local review", selection: Binding(
                get: { review?.trigger },
                set: { trigger in
                    perform { store in
                        try store.queueReview(trigger, for: ticket, in: channel)
                        await refreshSelection(channel)
                    }
                }), options: choices, size: .small)
            if let review {
                TimelineView(.periodic(from: .now, by: 30)) { clock in
                    let due = review.isDue(at: clock.date, ticket: ticket.id, states: runs.mapValues(\.state))
                    Text(due ? InterfaceLanguage.text("Review due · manual only") : InterfaceLanguage.text("Queued locally · manual only"))
                        .font(style.uiFont(.label)).foregroundStyle(due ? style.ink : style.secondary)
                }
            }
        }
    }

    private func stateMenu(_ ticket: ChannelStore.Ticket, channel: ChannelStore.Channel, running: Bool) -> some View {
        WorkspacePicker(label: "Task state", selection: Binding(get: { ticket.state }, set: { changeState($0, ticket: ticket, channel: channel) }),
                        options: ChannelStore.Ticket.State.choices(running: running), size: .small, holdsWidth: true)
            .fixedSize().disabled(busy)
            .accessibilityIdentifier("channel.state." + ticket.id.uuidString)
    }

    /// Sending is the one thing most tasks need. What a worktree adds waits behind the menu.
    @ViewBuilder
    private func ticketActions(_ ticket: ChannelStore.Ticket, agent: AgentProfile?, channel: ChannelStore.Channel,
                               tree: ChannelStore.Worktree?, running: Bool) -> some View {
        if let agent {
            let provider = ChannelProvider(rawValue: agent.platformID)?.title ?? agent.platformID
            WorkspaceButton(model.channelPolicy == .ask ? "Review Send…" : "Send", size: .small) {
                let checkout = tree ?? .readOnly(agentID: agent.id, in: channel)
                perform { _ in
                    try await model.reviewManagedRun(ticket, channel: channel, project: project, worktree: checkout,
                                                     requested: model.channelPolicy, context: .init(previous: [], includeProject: false),
                                                     expected: agent)
                }
            }
            .help(InterfaceLanguage.format("Sends to %@. Uses your provider account.", provider))
            .disabled(busy || running)
        }
        if let tree {
            WorkspaceMenuButton("More actions", size: .small, role: .quiet) {
                var items = [PickerMenuItem(title: InterfaceLanguage.text("Review Handoff…"), selected: false) {
                    perform { _ in
                        if !(await model.showChannelHandoff(ticket, channel: channel, project: project, worktree: tree)) {
                            error = InterfaceLanguage.text("The assigned agent’s CLI or worktree is unavailable.")
                        }
                    }
                }]
                if let agent, !running {
                    items.append(PickerMenuItem(title: InterfaceLanguage.text("Review Managed Run…"), selected: false) {
                        perform { _ in try await model.reviewManagedRun(ticket, channel: channel, project: project, worktree: tree) }
                    })
                    if !agent.permissions.writeFolders.isEmpty {
                        items.append(PickerMenuItem(title: InterfaceLanguage.text("Propose File Edits…"), selected: false) {
                            chooseEditFile(ticket, channel: channel, worktree: tree)
                        })
                    }
                }
                return items
            } label: { EmptyView() }
            .disabled(busy)
        }
    }

    private struct LaneCard: ViewModifier {
        @Environment(\.workspaceStyle) private var style

        func body(content: Content) -> some View {
            content
                .padding(Gap.inside).frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    style.controlOutline.fill(style.elevated)
                        .overlay { style.controlOutline.strokeBorder(style.quietRule, lineWidth: LineWeight.rule) }
                }
        }
    }

    private func choose(_ channel: ChannelStore.Channel) {
        model.channelVoice.discard()
        selected = channel
        discussion = []
        limit = 60
        tickets = []
        commands = []
        members = []
        lead = nil
        worktrees = []
        owners = []
        runs = [:]
        lastResults = [:]
        claimAgent = nil
        error = nil
        Task { await refreshSelection(channel) }
    }

    private func restoreDraft() {
        guard let draft = model.channelPageDrafts[project.id] else { return }
        creating = draft.creating
        channelName = draft.name
        newMembers = draft.members.intersection(agents.map(\.id))
        newLead = draft.lead.flatMap { newMembers.contains($0) ? $0 : nil }
        taskDrafts = draft.tasks
        notes = draft.notes
        parents = draft.parents
        lastChannel = draft.channel
    }

    private func refresh() async {
        guard let store = model.channelStore else { return }
        let project = project
        do {
            channels = try await Task.detached { try store.channels(for: project) }.value
            loaded = true
            if selected == nil { selected = channels.first { $0.id == lastChannel } ?? channels.first }
            if let selected { await refreshSelection(selected) }
        } catch { self.error = error.localizedDescription }
    }

    private func refreshSelection(_ channel: ChannelStore.Channel) async {
        guard selected == channel, let store = model.channelStore else { return }
        let request = UUID()
        selectionRequest = request
        let readCount = page == .thread ? limit + 1 : 0
        do {
            let data = try await Task.detached {
                (try store.members(in: channel), try store.tickets(in: channel), try store.worktrees(in: channel),
                 try store.fileOwners(in: channel), try store.latestRuns(in: channel), try store.commands(in: channel),
                 try store.lead(in: channel), try store.lastResults(in: channel),
                 readCount > 0 ? try store.discussion(in: channel, count: readCount) : [], try store.queuedReviews(in: channel))
            }.value
            if selected == channel && selectionRequest == request {
                members = data.0
                lead = agents.first(where: { $0.id == data.6 })?.id
                tickets = data.1
                reviews = data.9
                worktrees = data.2
                owners = data.3
                runs = data.4
                lastResults = data.7
                discussion = data.8
                commands = data.5
                if let claimAgent, !members.contains(claimAgent) { self.claimAgent = nil }
            }
        } catch {
            if selected == channel && selectionRequest == request { self.error = error.localizedDescription }
        }
    }

    private func create() {
        let project = project
        let name = channelName
        let roster = model.agentRoster
        let members = newMembers
        let lead = newLead
        perform(sounds: true) { store in
            let channel = try await Task.detached {
                try store.create(name: name, for: project, members: members, lead: lead, roster: roster)
            }.value
            cancelCreation()
            InterfaceSounds.shared.play(.created)
            choose(channel)
            await refresh()
        }
    }

    private func chooseLead(_ id: UUID?, channel: ChannelStore.Channel) {
        let roster = model.agentRoster
        perform(sounds: true) { store in
            try await Task.detached { try store.setLead(id, in: channel, roster: roster) }.value
            InterfaceSounds.shared.play(.lead)
            await refreshSelection(channel)
        }
    }

    private func changeMember(_ agent: AgentProfile, channel: ChannelStore.Channel) {
        let include = !members.contains(agent.id)
        perform(sounds: true) { store in
            try await Task.detached { try store.setMember(agent.id, in: channel, included: include) }.value
            InterfaceSounds.shared.play(include ? .member : .removeMember)
            await refreshSelection(channel)
        }
    }

    private func changeState(_ state: ChannelStore.Ticket.State, ticket: ChannelStore.Ticket, channel: ChannelStore.Channel) {
        perform { store in
            try await Task.detached { try store.setState(state, for: ticket, in: channel) }.value
            await refreshSelection(channel)
        }
    }

    private func addNote(_ channel: ChannelStore.Channel) {
        guard let body = notes[channel.id] else { return }
        let parent = parents[channel.id]?.id
        perform(sounds: true) { store in
            try await Task.detached { try store.addNote(body, replyingTo: parent, in: channel) }.value
            InterfaceSounds.shared.play(.note)
            sent(body, in: channel, asNote: true, replyingTo: parent)
            await refreshSelection(channel)
        }
    }

    private func post(taskOnly: Bool = false) {
        guard let selected else { return }
        let body = message
        perform(sounds: true) { _ in
            try await model.submitChannelInput(body, channel: selected, project: project, postTaskOnly: taskOnly)
            sent(body, in: selected, asNote: false)
            await refreshSelection(selected)
        }
    }

    private func chooseWorktreeParent(for agent: AgentProfile, channel: ChannelStore.Channel) {
        guard let window = NSApp.keyWindow else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: project.path).deletingLastPathComponent()
        panel.prompt = InterfaceLanguage.text("Review Worktree")
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let parent = panel.url else { return }
            let project = project
            perform { _ in
                let plan = try await Task.detached {
                    try AgentWorktree.prepare(project: project, agent: agent, channel: channel, parent: parent)
                }.value
                model.queueWorktreeApproval(plan, channel: channel)
            }
        }
    }

    private func chooseEditFile(_ ticket: ChannelStore.Ticket, channel: ChannelStore.Channel, worktree: ChannelStore.Worktree) {
        guard let window = NSApp.keyWindow else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false
        panel.resolvesAliases = false
        panel.directoryURL = URL(fileURLWithPath: worktree.path, isDirectory: true)
        let policy = model.channelPolicy
        let agent = agents.first { $0.id == ticket.agentID }
        let provider = agent.flatMap { ChannelProvider(rawValue: $0.platformID) }?.title ?? ""
        panel.message = provider + " · " + policy.explanation
        panel.prompt = InterfaceLanguage.text(policy == .ask ? "Review Request" : policy == .autonomous ? "Send and apply" : "Send for proposal")
        panel.beginSheetModal(for: window) { response in
            let files = panel.urls
            guard response == .OK, !files.isEmpty, selected == channel else { return }
            perform { _ in
                try await model.reviewManagedRun(ticket, channel: channel, project: project, worktree: worktree, editFiles: files,
                                                 requested: policy, context: .init(previous: [], includeProject: false), expected: agent)
            }
        }
    }

    /// `sounds` when the work makes its own sound as it finishes, so the control that started it stays quiet.
    private func perform(sounds: Bool = false, _ work: @escaping @MainActor (ChannelStore) async throws -> Void) {
        guard !busy, let store = model.channelStore else { return }
        if sounds { InterfaceSounds.shared.soundsLater() }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do { try await work(store) }
            catch {
                self.error = error.localizedDescription
                if sounds { InterfaceSounds.shared.play(.warning) }
            }
        }
    }

    private func close() { if !busy { model.workspaceSheet = nil } }
}

private struct ChannelRunHistory: View {
    let store: ChannelStore
    let channel: ChannelStore.Channel
    let tickets: [ChannelStore.Ticket]
    let agents: [AgentProfile]
    let members: [UUID]
    let revision: Int
    let style: WorkspaceStyle
    @State private var lastDelivery: (run: UUID, name: String)?
    @State private var runs: [ChannelStore.Run] = []
    @State private var nextCursor: UUID?
    @State private var request: UUID?
    @State private var error: String?

    var body: some View {
        Group {
            if runs.isEmpty, request == nil, error == nil {
                WorkspaceEmpty(icon: .history, title: "No runs yet", message: "Send a task to an agent and its run appears here.") { EmptyView() }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { list }
        }
        .task(id: revision) { await load(before: nil) }
    }

    private var list: some View {
        WorkspaceScroll {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(runs) { run in
                    entry(run)
                    WorkspaceRule(.quiet)
                }
                if let error {
                    HStack(spacing: Gap.inside) {
                        Text(error).font(style.uiFont(.text)).foregroundStyle(style.alert)
                        WorkspaceButton("Retry") { Task { await load(before: nextCursor) } }.disabled(request != nil)
                    }
                    .padding(.vertical, style.gaps.group)
                } else if let nextCursor {
                    WorkspaceButton("Show Older Runs") { Task { await load(before: nextCursor) } }
                        .disabled(request != nil).frame(maxWidth: .infinity).padding(.vertical, style.gaps.group)
                }
            }
            .modifier(PageColumn())
        }
    }

    private func entry(_ run: ChannelStore.Run) -> some View {
        let ticket = tickets.first { $0.id == run.ticketID }
        let agent = agents.first { $0.id == ticket?.agentID }
        return HStack(alignment: .top, spacing: Gap.inside) {
            if let agent { AgentPortrait(portrait: agent.displayedPortrait, style: style, size: PortraitSize.row) }
            VStack(alignment: .leading, spacing: Gap.close) {
                HStack(spacing: Gap.close) {
                    Text(verbatim: agent?.name ?? InterfaceLanguage.text("Agent")).font(style.uiFont(.text, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: Gap.close)
                    Text(run.started, format: .dateTime.month().day().hour().minute())
                        .font(style.uiFont(.label)).foregroundStyle(style.secondary).monospacedDigit()
                }
                if let ticket { Text(verbatim: ticket.text).font(style.uiFont(.text)).lineSpacing(style.scale.lineSpacing(.text)).lineLimit(2) }
                ChannelRunSummary(run: run, style: style, showsCachedTokens: true)
                    .environment(\.controlSubject, agent?.name)
                if run.state == .completed, run.reply != nil {
                    HStack(spacing: Gap.inside) {
                        WorkspaceMenuButton("Send Result to Inbox", size: .small) {
                            agents.filter { members.contains($0.id) && $0.archivedAt == nil }.map { recipient in
                                PickerMenuItem(title: recipient.name, selected: false) {
                                    InterfaceSounds.shared.soundsLater()
                                    Task {
                                        do {
                                            try await Task.detached { try store.sendRunResult(run.id, to: recipient.id, in: channel) }.value
                                            lastDelivery = (run.id, recipient.name)
                                            InterfaceSounds.shared.play(.reply)
                                        } catch {
                                            self.error = error.localizedDescription
                                            InterfaceSounds.shared.play(.warning)
                                        }
                                    }
                                }
                            }
                        } label: { Text(InterfaceLanguage.text("Send Result to Inbox")) }
                        .disabled(members.isEmpty)
                        if let lastDelivery, lastDelivery.run == run.id {
                            Text(InterfaceLanguage.format("Delivered to %@", lastDelivery.name))
                                .font(style.uiFont(.label)).foregroundStyle(style.secondary)
                        }
                    }
                }
            }
        }
        .padding(.vertical, style.gaps.group)
    }

    private func load(before cursor: UUID?) async {
        let id = UUID()
        request = id
        error = nil
        if cursor == nil { nextCursor = nil }
        defer { if request == id { request = nil } }
        do {
            let page = try await Task.detached { try store.runHistory(in: channel, before: cursor) }.value
            guard !Task.isCancelled, request == id else { return }
            runs = cursor == nil ? page.runs : runs + page.runs
            nextCursor = page.nextCursor
        } catch {
            if !Task.isCancelled, request == id { self.error = error.localizedDescription }
        }
    }
}

private struct ChannelRunSummary: View {
    let run: ChannelStore.Run
    let style: WorkspaceStyle
    var showsCachedTokens = false

    var body: some View {
        VStack(alignment: .leading, spacing: Gap.tight) {
            WorkspaceTag(text: InterfaceLanguage.text(run.state.rawValue), icon: run.state.sign.icon, lit: run.state == .running, alert: run.state == .failed)
            if let reason = run.waitReason {
                Text(verbatim: reason).font(style.uiFont(.label)).foregroundStyle(style.secondary)
            }
            if let usage = run.usage {
                Text(String.localizedStringWithFormat(InterfaceLanguage.text("%@ input · %@ output tokens"),
                                                      usage.inputTokens.formatted(), usage.outputTokens.formatted()))
                    .font(style.uiFont(.label)).foregroundStyle(style.secondary).monospacedDigit()
                if showsCachedTokens, let cached = usage.cachedInputTokens {
                    Text(InterfaceLanguage.format("%@ of the input tokens cached", cached.formatted()))
                        .font(style.uiFont(.label)).foregroundStyle(style.secondary).monospacedDigit()
                }
            }
            if let edit = run.edit {
                Text(verbatim: "\(InterfaceLanguage.text(edit.state.rawValue)) · \(edit.label)")
                    .font(style.uiFont(.label, weight: edit.state == .proposed ? .medium : .regular))
                    .foregroundStyle(edit.state == .notApplied ? style.alert : style.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            if let reply = run.reply, run.state == .completed, !showsCachedTokens, run.edit == nil, reply.count <= 280 {
                Text(verbatim: reply).font(style.uiFont(.text)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, Gap.tight)
            } else if let reply = run.reply, run.waitReason == nil {
                WorkspaceDisclosure(run.edit == nil ? "View result" : "View proposal summary") {
                    Text(verbatim: reply).font(style.uiFont(.text)).lineSpacing(style.scale.lineSpacing(.text)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

extension ChannelStore.Run.State {
    /// The run's sign, shared with everything else that works, waits, finishes or fails.
    var sign: WorkspaceStatus {
        switch self {
        case .waiting, .unconfirmed: .waiting
        case .running: .working
        case .completed: .done
        case .failed, .interrupted: .failed
        case .cancelled: .idle
        }
    }
}

extension ChannelStore.Ticket.State {
    /// What the state is called on screen. The stored words stay as older Channels wrote them.
    var title: String {
        let name = switch self {
        case .requested: "To do"
        case .review: "Needs review"
        case .built: "Built locally"
        case .pushed: "Pushed"
        case .done: "Done"
        }
        return InterfaceLanguage.text(name)
    }

    /// What a task can be marked as. One nobody has marked yet is to do, except while an agent is busy with it.
    static func choices(running: Bool) -> [WorkspaceChoice<Self>] {
        allCases.map { .init(value: $0, title: $0 == .requested && running ? InterfaceLanguage.text("In progress") : $0.title) }
    }
}

extension ChannelStore.Run.State {
    /// An agent has the task, or is about to.
    var isUnderWay: Bool { self == .running || self == .waiting }
}
