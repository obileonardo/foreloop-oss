import AppKit
import ForeloopCore
import SwiftUI

/// One project view for local requests and the Channel tickets that already have an owner.
struct ProjectWorkView: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var tracker: ProjectWorkTracker
    let project: RegisteredProject
    let style: WorkspaceStyle
    @State private var versions = false
    @State private var requested: UUID?
    @State private var tasks: [ProjectTask] = []
    @State private var tickets: [ChannelTask] = []
    @State private var filter = ""
    @State private var scope: Scope = .open
    @State private var draft = ""
    @State private var edited: ProjectTask?
    @State private var removing: ProjectTask?
    @State private var message: String?
    @State private var failed = false
    @FocusState private var typing: Bool

    private enum Scope: String, CaseIterable { case open = "Open tasks", all = "All tasks", done = "Done" }
    private struct ChannelTask: Identifiable {
        let channel: ChannelStore.Channel
        let ticket: ChannelStore.Ticket
        let running: Bool
        var id: UUID { ticket.id }
    }
    private var open: Int {
        tasks.filter { $0.state != .done }.count + tickets.filter { $0.ticket.state != .done }.count
    }
    private var total: Int { tasks.count + tickets.count }

    var body: some View {
        Group {
            if versions {
                ProjectVersionsView(model: model, project: project, style: style, requested: requested) { tabs }
            } else {
                WorkspacePage(title: "Work", icon: .layers) {
                    tabs
                } actions: {
                    WorkspaceIconButton(icon: .copy, label: "Copy open tasks", action: copyOpen)
                        .disabled(open == 0).accessibilityIdentifier("work.copy")
                    WorkspaceIconButton(icon: .refresh, label: "Refresh") {
                        load()
                        InterfaceSounds.shared.play(.refresh)
                    }
                } side: {
                    scopes
                } content: {
                    entries
                } foot: {
                    foot
                }
            }
        }
        .onChange(of: model.workspaceSheet, initial: true) { _, page in
            if page == .projectWork { load() }
        }
        .onChange(of: tracker.revision) { _, _ in load() }
        .onChange(of: model.channelRunRevision) { _, _ in load() }
        .onExitCommand {
            guard model.workspaceSheet == .projectWork else { return }
            if removing != nil { removing = nil }
            else if edited != nil { edited = nil; draft = "" }
            else { model.workspaceSheet = nil }
        }
    }

    private var tabs: some View {
        WorkspaceTabs(label: "Work", selection: Binding(get: { versions }, set: { value in
            guard value != versions else { return }
            requested = nil
            versions = value
            InterfaceSounds.shared.play(value ? .versions : .tasks)
            if !value { load() }
        }), options: [.init(value: false, title: InterfaceLanguage.text("Tasks"), identifier: "work.tasks"),
                      .init(value: true, title: InterfaceLanguage.text("Versions"), identifier: "work.versions")])
    }

    // MARK: The list

    private var scopes: some View {
        VStack(alignment: .leading, spacing: 0) {
            WorkspaceSearchField("Find a task", text: $filter).accessibilityIdentifier("work.search").padding(Gap.inside)
            ForEach(Scope.allCases, id: \.self) { option in
                Button {
                    scope = option
                    InterfaceSounds.shared.play(.taskFilter)
                } label: {
                    HStack(spacing: Gap.close) {
                        Text(InterfaceLanguage.text(option.rawValue)).fontWeight(scope == option ? .semibold : .regular)
                        Spacer(minLength: Gap.close)
                        Text(String(option == .open ? open : option == .done ? total - open : total))
                            .font(style.monoFont(.text)).foregroundStyle(style.secondary)
                    }
                }
                .buttonStyle(WorkspaceRowStyle(selected: scope == option))
                .accessibilityAddTraits(scope == option ? .isSelected : [])
                .accessibilityIdentifier(option == .all ? "work.all" : option == .done ? "work.done" : "work.open")
            }
            if total > 0 {
                VStack(alignment: .leading, spacing: Gap.close) {
                    FieldLabel("Progress")
                    HStack(spacing: Gap.hair) {
                        ForEach(0..<16, id: \.self) { cell in
                            Rectangle().fill(cell < (16 * (total - open) + total / 2) / total ? style.selectMark : style.quietRule)
                        }
                    }
                    .frame(height: Gap.close).accessibilityHidden(true)
                    Text(verbatim: String.localizedStringWithFormat(InterfaceLanguage.text("%@ of %@ done"), (total - open).formatted(), total.formatted()))
                        .font(style.uiFont(.label)).foregroundStyle(style.secondary).monospacedDigit()
                }
                .padding(Gap.inside).padding(.top, Gap.close)
            }
            Spacer(minLength: 0)
            if !model.terminalSettings.tracksTasks {
                Text(InterfaceLanguage.text("Automatic tracking is off. You can still add tasks here."))
                    .font(style.uiFont(.label)).lineSpacing(style.scale.lineSpacing(.label)).foregroundStyle(style.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(Gap.inside)
            }
        }
    }

    @ViewBuilder private var foot: some View {
        WorkspaceField("Describe a task", text: $draft)
            .accessibilityIdentifier("work.title").focused($typing)
            .onSubmit { save() }
        if edited != nil {
            WorkspaceButton("Cancel") {
                edited = nil
                draft = ""
                InterfaceSounds.shared.play(.cancel)
            }
        }
        WorkspaceButton(edited == nil ? "Add Task" : "Save", role: .primary, action: save)
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("work.save")
    }

    // MARK: The tasks

    private func matches(_ title: String, done: Bool) -> Bool {
        (filter.isEmpty || title.localizedCaseInsensitiveContains(filter)) &&
        (scope == .all || (scope == .done) == done)
    }

    private var entries: some View {
        let requests = tasks.filter { matches($0.title + " " + $0.provider, done: $0.state == .done) }
        let assignments = tickets.filter { matches($0.ticket.text + " " + $0.channel.name, done: $0.ticket.state == .done) }
        let notice = message ?? tracker.notices[project.path]
        return Group {
            if requests.isEmpty && assignments.isEmpty && notice == nil {
                Group {
                    if total == 0 {
                        WorkspaceEmpty(icon: .layers, title: "No tasks yet", message: "Add a task or send a request from an agent Space.") { EmptyView() }
                    } else if filter.isEmpty {
                        WorkspaceEmpty(icon: .done, title: scope == .done ? "Nothing done yet" : "Nothing left to do",
                                       message: scope == .done ? "Tasks you mark done move here." : "Every task here is done.") { EmptyView() }
                    } else {
                        WorkspaceEmpty(icon: .search, title: "No matching tasks.", message: "Try fewer or different words.") { EmptyView() }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                WorkspaceScroll {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if let notice {
                            Text(notice).font(style.uiFont(.text)).foregroundStyle(failed ? style.alert : style.ink)
                                .fixedSize(horizontal: false, vertical: true).padding(.bottom, style.gaps.group)
                        }
                        ForEach(requests) { task in
                            request(task)
                            WorkspaceRule(.quiet)
                        }
                        if !assignments.isEmpty {
                            FieldLabel("Channel tasks").padding(.top, requests.isEmpty ? 0 : style.gaps.section).padding(.bottom, Gap.close)
                            ForEach(assignments) { item in
                                assignment(item)
                                WorkspaceRule(.quiet)
                            }
                        }
                    }
                    .modifier(PageColumn())
                }
            }
        }
    }

    /// One line for every task: done or not, what it is, where it came from, and its state at the end.
    private func line<Origin: View, Tail: View>(_ title: String, done: Bool, check: @escaping () -> Void, id: UUID,
                                                @ViewBuilder origin: () -> Origin, @ViewBuilder tail: () -> Tail) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Gap.inside) {
            Toggle("", isOn: Binding(get: { done }, set: { _ in check() }))
                .toggleStyle(WorkspaceToggleStyle(kind: .check))
                .accessibilityLabel(InterfaceLanguage.spoken(InterfaceLanguage.text(done ? "Reopen" : "Mark done"), about: title))
                .workspaceHelp(done ? "Reopen" : "Mark done")
                .accessibilityIdentifier("work.check." + id.uuidString)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + Gap.tight }
            VStack(alignment: .leading, spacing: Gap.tight) {
                Text(verbatim: title).font(style.uiFont(.text)).lineSpacing(style.scale.lineSpacing(.text))
                    .foregroundStyle(done ? style.secondary : style.ink)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Gap.close) { origin() }
                    .font(style.uiFont(.label)).foregroundStyle(style.secondary).monospacedDigit().lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: Gap.tight) { tail() }
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + Gap.tight }
        }
        .padding(.vertical, Gap.inside)
        .controls(about: title)
    }

    private func assignment(_ item: ChannelTask) -> some View {
        let done = item.ticket.state == .done
        func set(_ state: ChannelStore.Ticket.State) {
            update(state == .done ? .taskDone : done ? .taskReopen : .taskWorking) { try $0.setState(state, for: item.ticket, in: item.channel) }
        }
        return line(item.ticket.text, done: done, check: { set(done ? .requested : .done) }, id: item.id) {
            CapsaGlyph(icon: .channels, size: style.glyphs.inline).accessibilityHidden(true)
            Text(verbatim: item.channel.name)
        } tail: {
            WorkspacePicker(label: "Task state", selection: Binding(get: { item.ticket.state }, set: { set($0) }),
                            options: ChannelStore.Ticket.State.choices(running: item.running), size: .small)
                .fixedSize()
        }
    }

    @ViewBuilder private func request(_ task: ProjectTask) -> some View {
        if removing?.id == task.id {
            HStack(spacing: Gap.close) {
                VStack(alignment: .leading, spacing: Gap.tight) {
                    Text(InterfaceLanguage.text("Remove this task?")).font(style.uiFont(.text, weight: .semibold))
                    Text(verbatim: task.title).font(style.uiFont(.label)).foregroundStyle(style.secondary).lineLimit(1)
                }
                Spacer(minLength: Gap.close)
                WorkspaceButton("Cancel") { removing = nil; InterfaceSounds.shared.play(.cancel) }
                WorkspaceButton("Remove", role: .destructive) {
                    update(.taskDrop) { try $0.removeTask(task, in: project) }
                    removing = nil
                }
            }
            .padding(.vertical, Gap.inside)
        } else {
            line(task.title, done: task.state == .done, check: { revise(task, task.state == .done ? .pending : .done) }, id: task.id) {
                if !task.provider.isEmpty { Text(verbatim: task.provider) }
                Text(task.date, format: .dateTime.month().day().hour().minute())
                if let version = task.version {
                    Button {
                        requested = version
                        versions = true
                        InterfaceSounds.shared.play(.versions)
                    } label: {
                        HStack(spacing: Gap.tight) {
                            CapsaGlyph(icon: .history, size: style.glyphs.inline)
                            Text(InterfaceLanguage.text("Checkpoint")).underline()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(WorkspaceBareStyle())
                    .workspaceHelp("Review Checkpoint")
                    .accessibilityIdentifier("work.version." + task.id.uuidString)
                }
            } tail: {
                WorkspacePicker(label: "Task state", selection: Binding(get: { task.state }, set: { revise(task, $0) }),
                                options: ProjectTask.State.allCases.map { .init(value: $0, title: InterfaceLanguage.text($0.rawValue)) }, size: .small)
                    .fixedSize()
                WorkspaceIconButton(icon: .pencil, label: "Edit", size: .small) {
                    edited = task
                    draft = task.title
                    typing = true
                    InterfaceSounds.shared.play(.taskEdit)
                }
                .disabled(!draft.isEmpty && edited?.id != task.id)
                WorkspaceIconButton(icon: .trash, label: "Remove task", size: .small) {
                    removing = task
                    InterfaceSounds.shared.play(.warning)
                }
            }
        }
    }

    private func load() {
        do {
            guard let store = model.channelStore else { throw ChannelStore.StoreError.unavailable }
            tasks = try store.projectTasks(in: project)
            tickets = try store.channels(for: project).flatMap { channel in
                let runs = try store.latestRuns(in: channel)
                return try store.tickets(in: channel).map {
                    ChannelTask(channel: channel, ticket: $0, running: runs[$0.id]?.state.isUnderWay == true)
                }
            }
            failed = false
            message = nil
        } catch {
            failed = true
            message = InterfaceLanguage.text("Could not read project tasks.")
        }
    }

    @discardableResult
    private func update(_ cue: RetroCue, perform: (ChannelStore) throws -> Void) -> Bool {
        do {
            guard let store = model.channelStore else { throw ChannelStore.StoreError.unavailable }
            try perform(store)
            load()
            InterfaceSounds.shared.play(cue)
            return true
        } catch {
            load()
            failed = true
            message = InterfaceLanguage.text("The task could not be saved. Check the latest version and try again.")
            return false
        }
    }

    private func revise(_ task: ProjectTask, _ state: ProjectTask.State) {
        let cue: RetroCue = switch state {
        case .pending: .taskReopen
        case .working: .taskWorking
        case .review: .taskReview
        case .done: .taskDone
        }
        update(cue) { try $0.revise(task, in: project, title: task.title, state: state) }
    }

    private func save() {
        guard let title = ProjectPrompt.safeTitle(draft) else {
            failed = true
            message = InterfaceLanguage.text("Use a short description without credentials or commands.")
            return
        }
        if update(edited == nil ? .taskAdded : .saved, perform: { store in
            if let edited { try store.revise(edited, in: project, title: title, state: edited.state) }
            else { try store.recordTasks([title], in: project) }
        }) {
            if edited == nil { filter = ""; scope = .open }
            draft = ""
            edited = nil
        }
    }

    private func copyOpen() {
        let lines = tasks.filter { $0.state != .done }.map { "- [ ] " + $0.title }
            + tickets.filter { $0.ticket.state != .done }.map { "- [ ] #" + $0.channel.name + " " + $0.ticket.text }
        let board = NSPasteboard.general
        board.clearContents()
        let copied = board.setString(lines.joined(separator: "\n"), forType: .string)
        failed = !copied
        message = InterfaceLanguage.text(copied ? "Open tasks copied." : "Unable to copy tasks.")
        if copied { InterfaceSounds.shared.play(.copyTasks) }
    }
}
