import ForeloopCore
import SwiftUI

struct ChannelsView: View {
    private enum Page: String, CaseIterable, Identifiable {
        case tasks = "Tasks"
        case thread = "Discussion"
        case ownership = "File Ownership"
        case runs = "Run History"
        case inbox = "Inbox"
        var id: Self { self }
    }

    @State private var newMembers: Set<UUID> = []
    @State private var newLead: UUID?
    @FocusState private var naming: Bool
    @FocusState private var editingTask: Bool
    @ObservedObject var model: PilotModel
    let project: RegisteredProject
    let style: WorkspaceStyle
    @State private var channels: [ChannelStore.Channel] = []
    @State private var selected: ChannelStore.Channel?
    @State private var members: [UUID] = []
    @State private var lead: UUID?
    @State private var commands: [ChannelStore.CommandReceipt] = []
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
    @State private var busy = false
    @State private var error: String?

    private var agents: [AgentProfile] { model.agentRoster.profiles.filter { $0.archivedAt == nil } }
    private var lanes: [AgentProfile] {
        model.agentRoster.profiles.filter { agent in
            members.contains(agent.id) || tickets.contains { $0.agentID == agent.id } || commands.contains { $0.agentID == agent.id }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                SurfaceTitle(InterfaceLanguage.text("Channels"), style: style, icon: .channels)
                Text(project.name).font(style.uiFont(size: 12)).foregroundStyle(style.secondary).lineLimit(1)
                Spacer()
                Button(InterfaceLanguage.text("New Channel")) {
                    model.channelVoice.discard()
                    creating = true
                    error = nil
                    naming = true
                    InterfaceSounds.shared.play(.newChannel)
                }.disabled(busy || creating).accessibilityIdentifier("channel.new")
            }
            .padding(.horizontal, 16).frame(height: style.pageHeaderHeight)
            rule
            HStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        HStack {
                            instrumentLabel(InterfaceLanguage.text("Channels"), style: style)
                            Spacer()
                            Text(channels.count.formatted()).font(style.monoFont(size: 11, weight: .medium))
                        }
                        .padding(.horizontal, 7).padding(.bottom, 9)
                        ForEach(channels) { channel in
                            Button {
                                guard !busy else { return }
                                creating = false
                                choose(channel)
                                InterfaceSounds.shared.play(.channel)
                            } label: {
                                HStack(spacing: 8) {
                                    CapsaGlyph(icon: .channel, style: style.look.icons, size: 14).accessibilityHidden(true)
                                    Text(verbatim: channel.name).font(style.uiFont(size: 13, weight: .medium)).lineLimit(1)
                                }
                                    .foregroundStyle(!creating && channel == selected ? style.collaborationInk : style.ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 10).padding(.vertical, 10)
                                    .background(!creating && channel == selected ? style.collaborationFill : .clear, in: .rect(cornerRadius: style.controlRadius))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).surfaceFocusRing(style)
                            .accessibilityAddTraits(!creating && channel == selected ? .isSelected : [])
                        }
                        if !creating, selected != nil, !members.isEmpty { memberDirectory }
                    }
                    .padding(10)
                }
                .frame(width: 222)
                Rectangle().fill(style.border).frame(width: 1)
                if creating {
                    channelCreator
                } else if let selected {
                    board(selected)
                } else {
                    VStack(spacing: 12) {
                        WorkspaceIllustration(style: style, agents: agents)
                        Text(InterfaceLanguage.text("Create a Channel to assign project tasks."))
                            .font(style.uiFont(size: 17, weight: .semibold))
                        Text(InterfaceLanguage.text("Keep agent replies, notes and file ownership together."))
                            .font(style.uiFont(size: 13)).foregroundStyle(style.secondary)
                        Button(InterfaceLanguage.text("Create")) {
                            creating = true
                            naming = true
                            InterfaceSounds.shared.play(.newChannel)
                        }
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            if !creating || error != nil {
                rule
                footer
            }
        }
        .foregroundStyle(style.ink).background(style.pageRail)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await refresh() }
        .onChange(of: model.channelRunRevision) { _, _ in
            if let selected { Task { await refreshSelection(selected) } }
        }
        .onChange(of: page) { _, value in
            let cue: RetroCue = switch value {
            case .tasks: .tasks
            case .thread: .discussion
            case .ownership: .ownership
            case .runs: .runs
            case .inbox: .inbox
            }
            InterfaceSounds.shared.play(cue)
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

    private func routeSummary(_ route: [ChannelStore.Assignment]) -> some View {
        let sequence = route.map { item in
            let agent = item.agent
            let provider = ChannelProvider(rawValue: agent.platformID)?.title ?? agent.platformID
            return agent.name + " · " + provider + (agent.model.isEmpty ? "" : " / " + agent.model)
        }.joined(separator: "   →   ")
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text(verbatim: sequence).fixedSize()
                Spacer()
                contextChoice
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: sequence).fixedSize(horizontal: false, vertical: true)
                contextChoice
            }
        }
        .font(style.uiFont(size: 12, weight: .medium))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(style.elevated)
    }

    private var contextChoice: some View {
        Toggle(InterfaceLanguage.text("Review with project context"), isOn: $includeProject)
            .toggleStyle(.checkbox).fixedSize().disabled(busy)
    }

    private var footer: some View {
        let preview = route
        let unavailable = unavailableReason(preview)
        return VStack(spacing: 0) {
            if !preview.isEmpty {
                routeSummary(preview)
            }
            HStack(spacing: 10) {
                let failure = model.channelDeliveryError
                if let error = error ?? unavailable ?? (failure?.0 == selected?.id ? failure?.1 : nil) {
                    Text(error).font(style.uiFont(size: 11.5)).foregroundStyle(style.alert).lineLimit(3)
                } else if !preview.isEmpty {
                    Text(InterfaceLanguage.text(quotedResult != nil ? "Includes the selected reply in full." :
                        preview.count == 1 ? "Uses your provider account." : "Each agent gets earlier replies in this send."))
                        .font(style.uiFont(size: 11.5)).foregroundStyle(style.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                if !creating, let selected, page == .tasks || page == .thread {
                    ChannelVoiceControls(dictation: model.channelVoice, style: style) { transcript in
                        if page == .tasks {
                            taskDrafts[selected.id] = message.isEmpty ? transcript : message + " " + transcript
                        } else {
                            let draft = notes[selected.id] ?? ""
                            notes[selected.id] = draft.isEmpty ? transcript : draft + " " + transcript
                        }
                    }
                    .disabled(busy)
                }
                if !creating, let selected, page == .thread {
                    Button { addNote(selected) } label: {
                        HStack(spacing: 6) {
                            CapsaGlyph(icon: .plus, style: style.look.icons, size: 14).accessibilityHidden(true)
                            Text(InterfaceLanguage.text("Add note"))
                        }
                    }
                    .accessibilityIdentifier("channel.add-note")
                    .disabled(busy || (notes[selected.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if !creating && selected != nil && page == .tasks {
                    let parsed = try? ChannelCommand.parse(message, members: agents.filter { members.contains($0.id) })
                    if parsed?.kind == .prompt {
                        Button(InterfaceLanguage.text("Post Task")) { post(taskOnly: true) }.disabled(busy)
                    }
                    let postLabel = parsed.map { InterfaceLanguage.format("Review %@…", InterfaceLanguage.text($0.kind.rawValue)) }
                    if preview.isEmpty {
                        AgentActionButton(title: postLabel ?? InterfaceLanguage.text("Post Task"), kind: .primary, style: style) { post() }
                            .disabled(message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy)
                    } else if parsed?.kind == .prompt {
                        Button(InterfaceLanguage.text("Review in terminal…")) { post() }.disabled(busy)
                    } else {
                        Button(InterfaceLanguage.text("Post Task")) { post(taskOnly: true) }.disabled(busy)
                    }
                }
                if !preview.isEmpty, let selected {
                    let review = model.channelPolicy == .ask || includeProject
                    let label = InterfaceLanguage.text(review ? "Review send…" : "Send") + " · " + String(preview.count)
                    AgentActionButton(title: label, kind: .primary, style: style) { send(selected, preview) }
                        .accessibilityIdentifier("channel.send").disabled(busy || unavailable != nil)
                }
            }
            .padding(.horizontal, 16).frame(minHeight: 46)
        }
    }

    private func send(_ channel: ChannelStore.Channel, _ preview: [ChannelStore.Assignment]) {
        let body = draft, thread = page == .thread, include = includeProject, source = quotedResult
        perform { _ in
            try await model.sendChannelTask(body, preview: preview, channel: channel, project: project, includeProject: include, quoting: source)
            if thread {
                if notes[channel.id] == body { notes[channel.id] = nil }
                if parents[channel.id]?.id == source?.id { parents[channel.id] = nil }
            } else if taskDrafts[channel.id] == body { taskDrafts[channel.id] = nil }
            includeProject = false
            await refreshSelection(channel)
        }
    }

    private func cancelCreation() {
        creating = false
        newLead = nil
        newMembers.removeAll()
        channelName = ""
        error = nil
    }

    private var channelCreator: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(InterfaceLanguage.text("New Channel")).font(style.uiFont(size: 23, weight: .semibold))
                        TextField(InterfaceLanguage.text("Channel name"), text: $channelName)
                            .workspaceField(style).focused($naming).accessibilityIdentifier("channel.name")
                    }
                    WorkspaceIllustration(style: style, agents: agents.filter { newMembers.contains($0.id) })
                }
                rule
                HStack {
                    instrumentLabel(InterfaceLanguage.text("Members"), style: style)
                    Text(newMembers.count.formatted()).foregroundStyle(style.secondary)
                    Spacer()
                    Button(InterfaceLanguage.text("Agents")) { model.showAgents() }
                }
                if agents.isEmpty {
                    Text(InterfaceLanguage.text("Save an agent in Agents to add it here. You can also add members later."))
                        .foregroundStyle(style.secondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 12)], spacing: 10) {
                    ForEach(agents) { agent in
                        let picked = newMembers.contains(agent.id)
                        Button {
                            if picked {
                                newMembers.remove(agent.id)
                                if newLead == agent.id { newLead = nil }
                            } else { newMembers.insert(agent.id) }
                            InterfaceSounds.shared.play(picked ? .removeMember : .member)
                        } label: {
                            HStack(spacing: 10) {
                                AgentPortrait(portrait: agent.displayedPortrait, style: style, size: 44)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(verbatim: agent.name).font(style.uiFont(size: 13, weight: .semibold))
                                    Text(verbatim: agent.role.isEmpty ? agent.platformID.capitalized : agent.role)
                                        .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                                }.lineLimit(1)
                                Spacer()
                                if picked { CapsaGlyph(icon: .done, style: style.look.icons, size: 15) }
                            }
                            .padding(10).frame(maxWidth: .infinity)
                            .background(picked ? style.collaborationFill.opacity(0.13) : style.sidebar)
                            .overlay { Rectangle().strokeBorder(picked ? style.collaborationFill : style.border) }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).surfaceFocusRing(style)
                        .accessibilityIdentifier("channel.member." + agent.id.uuidString)
                        .accessibilityAddTraits(picked ? .isSelected : [])
                    }
                }
                WorkspaceMenuPicker(label: InterfaceLanguage.text("Channel Lead"), selection: $newLead,
                                    options: [.init(value: nil, title: InterfaceLanguage.text("Unassigned"))] +
                                        agents.filter { newMembers.contains($0.id) }.map { .init(value: Optional($0.id), title: $0.name) },
                                    style: style).disabled(newMembers.isEmpty)
                    .onChange(of: newLead) { _, value in if value != nil { InterfaceSounds.shared.play(.lead) } }
                Text(InterfaceLanguage.text("The lead receives general tasks. An @mention goes to the named member."))
                    .foregroundStyle(style.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button(InterfaceLanguage.text("Cancel"), action: cancelCreation)
                    AgentActionButton(title: InterfaceLanguage.text("Create"), kind: .primary, style: style, action: create)
                        .disabled(channelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("channel.create")
                }
            }
            .frame(maxWidth: 850, alignment: .leading).padding(24)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(style.pageGround).disabled(busy)
    }

    private var memberDirectory: some View {
        VStack(alignment: .leading, spacing: 12) {
            rule.padding(.bottom, 4)
            HStack {
                instrumentLabel(InterfaceLanguage.text("Members"), style: style)
                Spacer()
                Text(members.count.formatted()).font(style.monoFont(size: 11, weight: .medium))
            }
            ForEach(agents.filter { members.contains($0.id) }) { agent in
                let owned = tickets.filter { $0.agentID == agent.id }
                let done = owned.lazy.filter { $0.state == .done }.count
                HStack(spacing: 9) {
                    AgentPortrait(portrait: agent.displayedPortrait, style: style, size: 36)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: agent.name).font(style.uiFont(size: 13, weight: .semibold))
                        Text(verbatim: agent.id == lead && page != .tasks ? InterfaceLanguage.text("Channel Lead")
                            : agent.role.isEmpty ? agent.platformID.capitalized : agent.role)
                            .font(style.uiFont(size: 11.5)).foregroundStyle(style.secondary)
                    }.lineLimit(1)
                    Spacer(minLength: 0)
                    if !owned.isEmpty {
                        let status = String.localizedStringWithFormat(InterfaceLanguage.text("%@ of %@ done"),
                                                                       done.formatted(), owned.count.formatted())
                        Text(verbatim: "\(done)/\(owned.count)")
                            .font(style.monoFont(size: 11, weight: .medium))
                            .foregroundStyle(done == owned.count ? style.ink : style.secondary)
                            .accessibilityLabel(status).help(status).fixedSize()
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.top, 16).padding(.horizontal, 6)
    }

    private func board(_ channel: ChannelStore.Channel) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(verbatim: channel.name).font(style.uiFont(size: 17, weight: .semibold)).lineLimit(1).truncationMode(.middle).help(channel.name)
                Spacer(minLength: 5)
                ViewThatFits(in: .horizontal) {
                    WorkspaceSegmentedPicker(label: InterfaceLanguage.text("Channel view"), selection: $page,
                                         options: Page.allCases.map { .init(value: $0, title: InterfaceLanguage.text($0.rawValue)) },
                                         style: style, fitsOptionLabels: true)
                        .fixedSize()
                    WorkspaceMenuPicker(label: InterfaceLanguage.text("Channel view"), selection: $page,
                                        options: Page.allCases.map { .init(value: $0, title: InterfaceLanguage.text($0.rawValue)) },
                                        style: style, showsLabel: false).fixedSize()
                }
                .layoutPriority(1)
                Menu(InterfaceLanguage.text("Members")) {
                    Menu(InterfaceLanguage.text("Channel Lead")) {
                        Button((lead == nil ? "✓ " : "") + InterfaceLanguage.text("Unassigned")) { chooseLead(nil, channel: channel) }
                        ForEach(agents.filter { members.contains($0.id) }) { agent in
                            Button((lead == agent.id ? "✓ " : "") + agent.name) { chooseLead(agent.id, channel: channel) }
                        }
                    }
                    Divider()
                    Text(InterfaceLanguage.text("You"))
                    ForEach(agents) { agent in
                        Button(InterfaceLanguage.format(members.contains(agent.id) ? "Remove %@" : "Add %@", agent.name)) {
                            changeMember(agent, channel: channel)
                        }
                    }
                }
                .fixedSize().disabled(busy)
            }
            .padding(.horizontal, 14).frame(height: 47)
            rule
            switch page {
            case .thread:
                ChannelDiscussionView(agents: model.agentRoster.profiles, items: Array(discussion.suffix(limit)), style: style,
                                      draft: Binding(get: { notes[channel.id] ?? "" }, set: { notes[channel.id] = $0 }),
                                      parent: $parents[channel.id],
                                      showOlder: discussion.count > limit ? {
                                          limit = min(500, limit + 60)
                                          Task { await refreshSelection(channel) }
                                      } : nil)
                    .id(channel.id)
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
                taskBoard(channel)
                rule
                TextEditor(text: Binding(get: { taskDrafts[channel.id] ?? "" }, set: { taskDrafts[channel.id] = $0 }))
                    .font(style.uiFont(size: 13)).scrollContentBackground(.hidden)
                    .accessibilityLabel(InterfaceLanguage.text("Task with optional agent mentions"))
                    .accessibilityIdentifier("channel.composer")
                    .focused($editingTask)
                    .padding(style.onCRT ? 6 : 8).frame(height: style.onCRT ? 46 : 56)
                    .background(style.terminal, in: .rect(cornerRadius: style.controlRadius))
                    .overlay(alignment: .topLeading) {
                        if message.isEmpty {
                            Text(InterfaceLanguage.text("Describe a task"))
                                .font(style.uiFont(size: 13)).foregroundStyle(style.secondary)
                                .padding(.leading, style.onCRT ? 12 : 14).padding(.top, style.onCRT ? 7 : 9)
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: style.controlRadius)
                            .strokeBorder(editingTask ? style.collaborationFill : style.border)
                            .allowsHitTesting(false)
                    }
                    .padding(.horizontal, 12).padding(.top, 8)
                Text(agents.first(where: { $0.id == lead }).map {
                    InterfaceLanguage.format("Send to %@ or @mention agents in order. Post Task only saves.", $0.name)
                } ?? InterfaceLanguage.text("Use @name to send to an agent. Post Task only saves. !cmd and /use require review."))
                    .lineLimit(1).truncationMode(.middle)
                    .font(style.uiFont(size: 11)).foregroundStyle(style.secondary)
                    .padding(.horizontal, 12).frame(maxWidth: .infinity, alignment: .leading).frame(height: 30)
            }
        }
    }

    private func ownership(_ channel: ChannelStore.Channel) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                TextField(InterfaceLanguage.text("Project-relative path"), text: $claimPath).workspaceField(style)
                WorkspaceMenuPicker(label: InterfaceLanguage.text("File owner"), selection: $claimAgent,
                                    options: [.init(value: nil, title: InterfaceLanguage.text("Choose member"))]
                                        + agents.filter { members.contains($0.id) }.map { .init(value: Optional($0.id), title: $0.name) },
                                    style: style, showsLabel: false)
                    .frame(maxWidth: 250, alignment: .trailing)
                Button(InterfaceLanguage.text("Claim")) {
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
            .padding(12)
            rule
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(owners) { owner in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: owner.path).font(.system(size: 11.5, design: .monospaced))
                                    .lineLimit(1).truncationMode(.middle)
                                Text(model.agentRoster.profiles.first(where: { $0.id == owner.agentID })?.name ?? InterfaceLanguage.text("Former agent"))
                                    .font(style.uiFont(size: 11)).foregroundStyle(style.secondary)
                            }
                            Spacer()
                            Button(InterfaceLanguage.text("Release")) {
                                perform { store in
                                    try await Task.detached { try store.release(owner, in: channel) }.value
                                    await refreshSelection(channel)
                                }
                            }
                            .quietButton(style).disabled(busy)
                        }
                        .padding(.vertical, 8).padding(.horizontal, 12)
                        rule
                    }
                }
            }
            .background(style.pageGround)
        }
    }

    private func taskBoard(_ channel: ChannelStore.Channel) -> some View {
        let roster = lanes
        let unassigned = roster.isEmpty || tickets.contains { $0.agentID == nil } || commands.contains { $0.agentID == nil }
        let count = roster.count + (unassigned ? 1 : 0)
        return GeometryReader { board in
            // Reserve an entire column for each owner, with the composer outside the scroll view.
            let gap: CGFloat = board.size.height < 400 ? 7 : 12
            let available = max(0, board.size.width - gap)
            let columns = max(1, min(count, 5, Int(available / 260)))
            let compact = columns < count || board.size.height < 400
            let length = compact ? 0 : max(0, board.size.height - gap * 2)
            let item = GridItem(.flexible(minimum: 0), spacing: gap, alignment: .topLeading)
            ScrollView {
                LazyVGrid(columns: Array(repeating: item, count: columns), spacing: gap) {
                    if unassigned { lane(nil, channel: channel, compact: compact, length: length) }
                    ForEach(roster) { lane($0, channel: channel, compact: compact, length: length) }
                }
                .frame(maxWidth: CGFloat(columns) * 560)
                .padding(gap)
                .frame(maxWidth: .infinity)
            }
            .id(channel.id)
        }
        .background(style.pageGround)
    }

    private func lane(_ agent: AgentProfile?, channel: ChannelStore.Channel, compact: Bool, length: CGFloat) -> some View {
        let count = tickets.lazy.filter { $0.agentID == agent?.id }.count
        let inset: CGFloat = compact ? 7 : 12
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: compact ? 1 : 7) {
                HStack(spacing: 6) {
                    laneIdentity(agent, compact: compact)
                    Spacer(minLength: 0)
                    Text(count.formatted())
                        .font(style.monoFont(size: compact ? 13 : 17, weight: .semibold))
                        .foregroundStyle(style.secondary)
                        .accessibilityLabel(InterfaceLanguage.text("Tasks"))
                        .accessibilityValue(count.formatted())
                    if compact, let agent { worktreeAction(agent, channel: channel, compact: true) }
                }
                .frame(height: compact ? 37 : 60)
                if !compact, let agent { worktreeAction(agent, channel: channel, compact: false) }
            }
            .padding(inset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(style.collaborationFill.opacity(style.layout == .silo ? 0.11 : 0.055))
            rule
            laneContent(agent, channel: channel, compact: compact)
                .padding(compact ? 3 : inset)
        }
        .frame(maxWidth: .infinity, minHeight: length, maxHeight: .infinity, alignment: .topLeading)
        .background(style.pageRail, in: .rect(cornerRadius: style.controlRadius))
        .overlay {
            RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.rim)
            if style.layout == .workstation {
                SiloCornerTicks(color: style.bracket, length: 8)
            } else if style.layout == .roadster && agent?.id == lead && lead != nil {
                Rectangle().fill(style.focus).frame(height: 2).frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    private func laneIdentity(_ agent: AgentProfile?, compact: Bool) -> some View {
        HStack(spacing: compact ? 7 : 11) {
            if let agent {
                let active = tickets.contains { $0.agentID == agent.id && runs[$0.id]?.state == .running }
                AgentPortrait(portrait: agent.displayedPortrait, style: style, size: compact ? 35 : 56, working: active)
            }
            VStack(alignment: .leading, spacing: compact ? 2 : 5) {
                Text(verbatim: agent?.name ?? InterfaceLanguage.text("Unassigned"))
                    .font(style.uiFont(size: compact ? 14 : 16, weight: .semibold)).lineLimit(1)
                if let agent {
                    HStack(spacing: 5) {
                        Text(verbatim: "@" + ChannelStore.handle(agent))
                            .font(style.monoFont(size: compact ? 11 : 12)).foregroundStyle(style.secondary)
                        if lead == agent.id {
                            Text(InterfaceLanguage.text("Lead"))
                                .font(style.uiFont(size: 10, weight: .semibold))
                                .foregroundStyle(style.collaborationInk)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(style.collaborationFill, in: .rect(cornerRadius: style.controlRadius))
                                .accessibilityLabel(InterfaceLanguage.text("Channel Lead"))
                                .layoutPriority(1)
                        }
                    }
                    .lineLimit(1).help("@" + ChannelStore.handle(agent))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func worktreeAction(_ agent: AgentProfile, channel: ChannelStore.Channel, compact: Bool) -> some View {
        let worktree = worktrees.first { $0.agentID == agent.id }
        if worktree != nil || (members.contains(agent.id) && agent.archivedAt == nil) {
            let title = InterfaceLanguage.text(worktree == nil ? "Prepare Worktree…" : "Open Worktree")
            Button {
                if let worktree {
                    close()
                    model.openProject(URL(fileURLWithPath: worktree.path, isDirectory: true), in: "shell")
                } else {
                    chooseWorktreeParent(for: agent, channel: channel)
                }
            } label: {
                HStack(spacing: 6) {
                    CapsaGlyph(icon: worktree == nil ? .branch : .gitFolder, style: style.look.icons, size: 15)
                    if !compact { Text(title) }
                }
                .frame(minWidth: compact ? 22 : 0, minHeight: 21)
                .contentShape(Rectangle())
            }
            .quietButton(style).fixedSize()
            .accessibilityIdentifier("channel.worktree." + agent.id.uuidString)
            .accessibilityLabel(title + " · " + agent.name)
            .help(worktree.map { title + " · " + $0.branch } ?? title)
            .disabled(busy)
        }
    }

    private func laneContent(_ agent: AgentProfile?, channel: ChannelStore.Channel, compact: Bool) -> some View {
        LazyVStack(alignment: .leading, spacing: 7) {
            if !tickets.contains(where: { $0.agentID == agent?.id }) && !commands.contains(where: { $0.agentID == agent?.id }) {
                Text(InterfaceLanguage.text("No tasks yet."))
                    .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                    .padding(.vertical, 8)
                    .frame(minHeight: compact ? 66 : 90, alignment: .top)
            }
            if let agent {
                ChannelActivityView(tickets: tickets.filter { $0.agentID == agent.id }, runs: runs,
                                    result: lastResults[agent.id],
                                    claims: owners.filter { $0.agentID == agent.id }.map(\.path),
                                    style: style)
                    .id(agent.id)
            }
            ForEach(commands.filter { $0.agentID == agent?.id }) { receipt in
                VStack(alignment: .leading, spacing: 4) {
                    Text(InterfaceLanguage.text(receipt.kind.rawValue) + " · " + InterfaceLanguage.text(receipt.status)).font(style.uiFont(size: 10, weight: .semibold))
                    Text(receipt.text).font(style.uiFont(size: 11.5)).textSelection(.enabled)
                    if !receipt.output.isEmpty {
                        DisclosureGroup(InterfaceLanguage.text("Output")) {
                            Text(verbatim: receipt.output).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                        }
                    }
                }
                .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                .background(style.elevated, in: .rect(cornerRadius: style.controlRadius))
            }
            ForEach(tickets.filter { $0.agentID == agent?.id }) { ticket in
                VStack(alignment: .leading, spacing: compact ? 4 : 6) {
                    Text(verbatim: ticket.text)
                        .font(style.uiFont(size: compact ? 12 : 13.5, weight: .medium))
                        .lineSpacing(compact ? 1 : 3).textSelection(.enabled)
                        .frame(minHeight: compact ? 28 : 38, alignment: .topLeading)
                        .padding(.bottom, compact ? 0 : 6)
                    WorkspaceMenuPicker(label: InterfaceLanguage.text("Task state"),
                                        selection: Binding(get: { ticket.state }, set: { state in changeState(state, ticket: ticket, channel: channel) }),
                                        options: ChannelStore.Ticket.State.allCases.map { .init(value: $0, title: InterfaceLanguage.text($0.rawValue)) },
                                        style: style, showsLabel: false, fillWidth: true)
                        .disabled(busy)
                        .accessibilityIdentifier("channel.state." + ticket.id.uuidString)
                    let tree = worktrees.first(where: { $0.agentID == ticket.agentID })
                    if let agent, members.contains(agent.id), ManagedChannelRun.supports(agent) {
                        let provider = ChannelProvider(rawValue: agent.platformID)?.title ?? agent.platformID
                        Button(InterfaceLanguage.text(model.channelPolicy == .ask ? "Review send…" : "Send") + " · " + provider) {
                            let checkout = tree ?? .readOnly(agentID: agent.id, in: channel)
                            perform { _ in
                                try await model.reviewManagedRun(ticket, channel: channel, project: project, worktree: checkout,
                                                                 requested: model.channelPolicy, context: .init(previous: [], includeProject: false),
                                                                 expected: agent)
                            }
                        }
                        .quietButton(style)
                        .disabled(busy || runs[ticket.id]?.state == .running || runs[ticket.id]?.state == .waiting)
                    }
                    if let worktree = tree {
                        Button(InterfaceLanguage.text("Review Handoff…")) {
                            perform { _ in
                                if !(await model.showChannelHandoff(ticket, channel: channel, project: project, worktree: worktree)) {
                                    error = InterfaceLanguage.text("The assigned agent’s CLI or worktree is unavailable.")
                                }
                            }
                        }
                        .quietButton(style).disabled(busy)
                        if let agent, members.contains(agent.id), ManagedChannelRun.supports(agent) {
                            let running = runs[ticket.id]?.state == .running || runs[ticket.id]?.state == .waiting
                            Button(InterfaceLanguage.text("Review Managed Run…")) {
                                perform { _ in
                                    try await model.reviewManagedRun(ticket, channel: channel, project: project, worktree: worktree)
                                }
                            }
                            .quietButton(style).disabled(busy || running)
                            if !agent.permissions.writeFolders.isEmpty {
                                Button(InterfaceLanguage.text("Propose File Edits…")) { chooseEditFile(ticket, channel: channel, worktree: worktree) }
                                    .quietButton(style).disabled(busy || running)
                            }
                        }
                    }
                    if let run = runs[ticket.id] { ChannelRunSummary(run: run, style: style) }
                }
                .padding(compact ? 5 : 12).frame(maxWidth: .infinity, alignment: .leading)
                .background(style.elevated, in: .rect(cornerRadius: style.controlRadius))
                .overlay { RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.rim.opacity(0.65)) }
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

    private func refresh() async {
        guard let store = model.channelStore else { return }
        let project = project
        do {
            channels = try await Task.detached { try store.channels(for: project) }.value
            if selected == nil { selected = channels.first }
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
                 readCount > 0 ? try store.discussion(in: channel, count: readCount) : [])
            }.value
            if selected == channel && selectionRequest == request {
                members = data.0
                lead = agents.first(where: { $0.id == data.6 })?.id
                tickets = data.1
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
        perform { store in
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
        perform { store in
            try await Task.detached { try store.setLead(id, in: channel, roster: roster) }.value
            InterfaceSounds.shared.play(.lead)
            await refreshSelection(channel)
        }
    }

    private func changeMember(_ agent: AgentProfile, channel: ChannelStore.Channel) {
        let include = !members.contains(agent.id)
        perform { store in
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
        perform { store in
            try await Task.detached { try store.addNote(body, replyingTo: parent, in: channel) }.value
            InterfaceSounds.shared.play(.note)
            if notes[channel.id] == body { notes[channel.id] = nil }
            if parents[channel.id]?.id == parent { parents[channel.id] = nil }
            await refreshSelection(channel)
        }
    }

    private func post(taskOnly: Bool = false) {
        guard let selected else { return }
        let body = message
        perform { _ in
            try await model.submitChannelInput(body, channel: selected, project: project, postTaskOnly: taskOnly)
            if taskDrafts[selected.id] == body { taskDrafts[selected.id] = nil }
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

    private func perform(_ work: @escaping @MainActor (ChannelStore) async throws -> Void) {
        guard !busy, let store = model.channelStore else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do { try await work(store) }
            catch { self.error = error.localizedDescription }
        }
    }

    private func close() { if !busy { model.workspaceSheet = nil } }
    private var rule: some View { SurfaceRule(style: style) }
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
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(runs) { run in
                    entry(run)
                    Rectangle().fill(style.border).frame(height: 1)
                }
                if let error {
                    Text(error).font(style.uiFont(size: 11.5)).foregroundStyle(style.alert).padding(14)
                    Button(InterfaceLanguage.text("Retry")) { Task { await load(before: nextCursor) } }
                        .disabled(request != nil).padding(.horizontal, 14)
                } else if let nextCursor {
                    Button(InterfaceLanguage.text("Show older runs")) { Task { await load(before: nextCursor) } }
                        .disabled(request != nil).padding(14)
                } else if runs.isEmpty && request == nil {
                    Text(InterfaceLanguage.text("No managed runs in this Channel."))
                        .font(style.uiFont(size: 12)).foregroundStyle(style.secondary).padding(14)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(style.pageGround)
        .task(id: revision) { await load(before: nil) }
    }

    private func entry(_ run: ChannelStore.Run) -> some View {
        let ticket = tickets.first { $0.id == run.ticketID }
        let agent = agents.first { $0.id == ticket?.agentID }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(agent?.name ?? InterfaceLanguage.text("Agent")).font(style.uiFont(size: 12, weight: .semibold))
                Spacer()
                Text(run.started.formatted(date: .abbreviated, time: .standard))
                    .font(style.uiFont(size: 11)).foregroundStyle(style.secondary).monospacedDigit()
            }
            if let ticket {
                Text(verbatim: ticket.text).font(style.uiFont(size: 11.5)).lineLimit(2)
            }
            ChannelRunSummary(run: run, style: style, showsCachedTokens: true)
            if run.state == .completed, run.reply != nil {
                Menu(InterfaceLanguage.text("Send Result to Inbox")) {
                    ForEach(agents.filter { members.contains($0.id) && $0.archivedAt == nil }) { recipient in
                        Button(recipient.name) {
                            Task {
                                do {
                                    try await Task.detached { try store.sendRunResult(run.id, to: recipient.id, in: channel) }.value
                                    lastDelivery = (run.id, recipient.name)
                                }
                                catch { self.error = error.localizedDescription }
                            }
                        }
                    }
                }
                .fixedSize().disabled(members.isEmpty)
                if let lastDelivery, lastDelivery.run == run.id {
                    Text(InterfaceLanguage.format("Delivered to %@", lastDelivery.name))
                        .font(style.uiFont(size: 11)).foregroundStyle(style.secondary)
                }
            }
        }
        .padding(14)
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
        VStack(alignment: .leading, spacing: 5) {
            Text(InterfaceLanguage.format("Managed run · %@", InterfaceLanguage.text(run.state.rawValue)))
                .font(style.uiFont(size: 11, weight: .medium)).foregroundStyle(run.state == .failed ? style.alert : style.secondary)
            if let reason = run.waitReason {
                Text(verbatim: reason).font(style.uiFont(size: 11)).foregroundStyle(style.secondary)
            }
            if let usage = run.usage {
                Text(String.localizedStringWithFormat(InterfaceLanguage.text("%@ input · %@ output tokens"),
                                                      usage.inputTokens.formatted(), usage.outputTokens.formatted()))
                    .font(style.uiFont(size: 10.5)).foregroundStyle(style.secondary).monospacedDigit()
                if showsCachedTokens, let cached = usage.cachedInputTokens {
                    Text(InterfaceLanguage.format("%@ of the input tokens cached", cached.formatted()))
                        .font(style.uiFont(size: 10.5)).foregroundStyle(style.secondary).monospacedDigit()
                }
            }
            if let edit = run.edit {
                Text(verbatim: "\(InterfaceLanguage.text(edit.state.rawValue)) · \(edit.label)")
                    .font(style.uiFont(size: 10.5, weight: edit.state == .proposed ? .medium : .regular))
                    .foregroundStyle(edit.state == .notApplied ? style.alert : style.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            if let reply = run.reply, run.state == .completed, !showsCachedTokens, run.edit == nil, reply.count <= 280 {
                Text(verbatim: reply).font(style.uiFont(size: 12)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            } else if let reply = run.reply, run.waitReason == nil {
                DisclosureGroup(InterfaceLanguage.text(run.edit == nil ? "View result" : "View proposal summary")) {
                    Text(verbatim: reply).font(style.uiFont(size: 11.5)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 5)
                }
                .font(style.uiFont(size: 11.5))
            }
        }
    }
}
