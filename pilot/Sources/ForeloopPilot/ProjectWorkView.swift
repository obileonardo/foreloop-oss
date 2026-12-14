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
        var id: UUID { ticket.id }
    }
    private var open: Int {
        tasks.filter { $0.state != .done }.count + tickets.filter { $0.ticket.state != .done }.count
    }
    private var total: Int { tasks.count + tickets.count }
    private var rule: some View { Rectangle().fill(style.rim).frame(height: 1) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                SurfaceTitle(InterfaceLanguage.text("Project Work"), style: style, icon: .layers)
                Text(verbatim: project.name).lineLimit(1).truncationMode(.middle).help(project.path)
                    .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                Spacer(minLength: 8)
                tab(.rows, "Tasks", active: !versions, id: "work.tasks")
                tab(.history, "Versions", active: versions, id: "work.versions")
            }
            .padding(.horizontal, 16).frame(height: style.pageHeaderHeight)
            rule
            if versions {
                ProjectVersionsView(model: model, project: project, style: style, requested: requested)
            } else {
                taskList
            }
        }
        .foregroundStyle(style.ink)
        .background(style.pageRail)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private func tab(_ icon: WorkspaceIcon, _ name: String, active: Bool, id: String) -> some View {
        Button {
            guard !active else { return }
            requested = nil
            versions.toggle()
            InterfaceSounds.shared.play(versions ? .versions : .tasks)
            if !versions { load() }
        } label: {
            HStack(spacing: 6) {
                CapsaGlyph(icon: icon, style: style.look.icons, size: 15).accessibilityHidden(true)
                Text(InterfaceLanguage.text(name)).lineLimit(1)
            }
            .padding(.horizontal, 10).frame(height: 28)
            .foregroundStyle(active ? style.collaborationInk : style.ink)
            .background(active ? style.collaborationFill : .clear, in: .rect(cornerRadius: style.controlRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).surfaceFocusRing(style).fixedSize()
        .accessibilityIdentifier(id).accessibilityAddTraits(active ? .isSelected : [])
    }

    private var taskList: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    instrumentLabel(InterfaceLanguage.text("Progress"), style: style)
                    Text("\(total - open) / \(total)").font(style.monoFont(size: 24, weight: .semibold))
                    GeometryReader { proxy in
                        HStack(spacing: 2) {
                            ForEach(0..<18, id: \.self) { i in
                                Rectangle().fill(style.collaborationFill.opacity(total > 0 && i < Int((18 * Double(total - open) / Double(total)).rounded()) ? 1 : 0.15))
                            }
                        }
                        .frame(width: proxy.size.width)
                    }
                    .frame(height: 9).accessibilityHidden(true)
                    Text(InterfaceLanguage.text("Done")).font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                    rule
                    ForEach(Scope.allCases, id: \.self) { option in
                        Button {
                            scope = option
                            InterfaceSounds.shared.play(.taskFilter)
                        } label: {
                            HStack {
                                Text(InterfaceLanguage.text(option.rawValue))
                                Spacer()
                                Text(String(option == .open ? open : option == .done ? total - open : total))
                                    .monospacedDigit()
                            }
                            .padding(9).background(style.collaborationFill.opacity(scope == option ? 0.15 : 0))
                            .overlay(alignment: .leading) {
                                if scope == option { Rectangle().fill(style.collaborationFill).frame(width: 2) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).surfaceFocusRing(style)
                        .accessibilityAddTraits(scope == option ? .isSelected : [])
                        .accessibilityIdentifier(option == .all ? "work.all" : option == .done ? "work.done" : "work.open")
                    }
                    rule
                    Text(InterfaceLanguage.text(model.terminalSettings.tracksTasks
                        ? "Visible agent requests are saved here. Review the result before marking a task done."
                        : "Automatic tracking is off. You can still add tasks here."))
                        .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(InterfaceLanguage.text("Copy open tasks"), action: copyOpen).disabled(open == 0)
                        .accessibilityIdentifier("work.copy")
                }
                .padding(16)
            }
            .frame(width: 218)
            Rectangle().fill(style.rim).frame(width: 1)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    CapsaGlyph(icon: .search, style: style.look.icons, size: 15)
                    TextField(InterfaceLanguage.text("Find a task"), text: $filter).workspaceField(style)
                        .accessibilityIdentifier("work.search")
                    WorkspaceIconButton(icon: .refresh, label: InterfaceLanguage.text("Refresh"), style: style) {
                        load()
                        InterfaceSounds.shared.play(.refresh)
                    }
                }
                rule
                if let notice = message ?? tracker.notices[project.path] {
                    Text(notice).font(style.uiFont(size: 12)).foregroundStyle(failed ? style.alert : style.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                entries
                rule
                HStack {
                    TextField(InterfaceLanguage.text("Describe a task"), text: $draft).workspaceField(style)
                        .accessibilityIdentifier("work.title").focused($typing)
                        .onSubmit { save() }
                    if edited != nil {
                        Button(InterfaceLanguage.text("Cancel")) {
                            edited = nil
                            draft = ""
                            InterfaceSounds.shared.play(.cancel)
                        }
                    }
                    Button(InterfaceLanguage.text(edited == nil ? "Add task" : "Save"), action: save)
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("work.save")
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(style.pageGround)
        }
    }

    private func matches(_ title: String, done: Bool) -> Bool {
        (filter.isEmpty || title.localizedCaseInsensitiveContains(filter)) &&
        (scope == .all || (scope == .done) == done)
    }

    private var entries: some View {
        let requests = tasks.filter { matches($0.title + " " + $0.provider, done: $0.state == .done) }
        let assignments = tickets.filter { matches($0.ticket.text + " " + $0.channel.name, done: $0.ticket.state == .done) }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if requests.isEmpty && assignments.isEmpty {
                    VStack(spacing: 12) {
                        WorkspaceIllustration(style: style, agents: [], icon: .layers)
                        Text(InterfaceLanguage.text(total == 0 ? "Add a task or send a request from an agent Space." : "No matching tasks."))
                    }
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 26)
                }
                if !requests.isEmpty {
                    instrumentLabel(InterfaceLanguage.text("Requests"), style: style)
                    ForEach(requests) { task in
                        request(task)
                        rule
                    }
                }
                if !assignments.isEmpty {
                    instrumentLabel(InterfaceLanguage.text("Channel tasks"), style: style)
                    ForEach(assignments) { item in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(verbatim: item.ticket.text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                                Text(verbatim: "# " + item.channel.name).foregroundStyle(style.secondary).font(style.monoFont(size: 11))
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            Menu(InterfaceLanguage.text(item.ticket.state.rawValue)) {
                                ForEach(ChannelStore.Ticket.State.allCases) { state in
                                    Button(InterfaceLanguage.text(state.rawValue)) {
                                        update(state == .done ? .taskDone : .taskWorking) { store in
                                            try store.setState(state, for: item.ticket, in: item.channel)
                                        }
                                    }
                                }
                            }
                            .fixedSize()
                        }
                        rule
                    }
                }
            }
            .padding(.vertical, 3).padding(.trailing, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func request(_ task: ProjectTask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Button {
                    revise(task, task.state == .done ? .pending : .done)
                } label: {
                    RoundedRectangle(cornerRadius: min(3, style.controlRadius))
                        .strokeBorder(task.state == .done ? style.ink : style.secondary, lineWidth: 1.25)
                        .frame(width: 17, height: 17)
                        .overlay {
                            if task.state == .done {
                                CapsaGlyph(icon: .done, style: style.look.icons, size: 13).foregroundStyle(style.ink)
                            }
                        }
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .surfaceFocusRing(style)
                .accessibilityLabel(InterfaceLanguage.text(task.state == .done ? "Reopen" : "Mark done"))
                .help(InterfaceLanguage.text(task.state == .done ? "Reopen" : "Mark done"))
                .accessibilityIdentifier("work.check." + task.id.uuidString)
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: task.title).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        if !task.provider.isEmpty { Text(verbatim: task.provider) }
                        Text(task.date, format: .dateTime.month().day().hour().minute())
                        if let version = task.version {
                            Button {
                                requested = version
                                versions = true
                                InterfaceSounds.shared.play(.versions)
                            } label: {
                                HStack(spacing: 4) {
                                    CapsaGlyph(icon: .history, style: style.look.icons, size: 12)
                                    Text(verbatim: String(version.uuidString.prefix(6)))
                                }
                            }.buttonStyle(.plain).surfaceFocusRing(style)
                            .help(InterfaceLanguage.text("Review checkpoint"))
                            .accessibilityIdentifier("work.version." + task.id.uuidString)
                        }
                    }
                    .font(style.monoFont(size: 11)).foregroundStyle(style.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Menu(InterfaceLanguage.text(task.state.rawValue)) {
                    ForEach(ProjectTask.State.allCases, id: \.self) { state in
                        Button(InterfaceLanguage.text(state.rawValue)) { revise(task, state) }
                    }
                }.fixedSize()
                WorkspaceIconButton(icon: .pencil, label: InterfaceLanguage.text("Edit"), style: style, size: 26) {
                    edited = task
                    draft = task.title
                    typing = true
                    InterfaceSounds.shared.play(.taskEdit)
                }.disabled(!draft.isEmpty && edited?.id != task.id)
                WorkspaceIconButton(icon: .trash, label: InterfaceLanguage.text("Remove task"), style: style, size: 26) {
                    removing = task
                    InterfaceSounds.shared.play(.warning)
                }
            }
            if removing?.id == task.id {
                HStack {
                    Text(InterfaceLanguage.text("Remove this task?"))
                    Spacer()
                    Button(InterfaceLanguage.text("Cancel")) { removing = nil; InterfaceSounds.shared.play(.cancel) }
                    Button(InterfaceLanguage.text("Remove"), role: .destructive) {
                        update(.taskDrop) { try $0.removeTask(task, in: project) }
                        removing = nil
                    }
                }
            }
        }
    }

    private func load() {
        do {
            guard let store = model.channelStore else { throw ChannelStore.StoreError.unavailable }
            tasks = try store.projectTasks(in: project)
            tickets = try store.channels(for: project).flatMap { channel in
                try store.tickets(in: channel).map { ChannelTask(channel: channel, ticket: $0) }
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
