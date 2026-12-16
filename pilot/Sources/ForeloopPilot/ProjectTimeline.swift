import ForeloopCore
import SwiftUI

struct ProjectTimeline {
    enum Source: String, CaseIterable, Hashable, Sendable {
        case command = "Shell"
        case transcript = "Transcript imported"
        case handoff = "Handoff opened"
        case commit = "Git commit"
        case managedRun = "Managed run"
        case coordination = "Channel coordination"
    }

    struct Event: Identifiable, Sendable {
        let id: String
        let date: Date
        let source: Source
        let title: String
        let detail: String
    }

    let events: [Event]
    let unreadable: Set<Source>

    @concurrent
    static func load(_ project: RegisteredProject, shellHistory: URL?, handoffFolder: URL?,
                     channelStore: ChannelStore? = nil, agents: [AgentProfile] = []) async throws -> Self {
        let path = project.path
        var events: [Event] = []
        var unreadable: Set<Source> = []
        if let shellHistory {
            do {
                events += try await ShellHistory.search(in: shellHistory, query: "", project: path).map { entry in
                    Event(id: "command:" + entry.id.uuidString, date: entry.recordedAt, source: .command,
                          title: SafetyGuards.redactSecrets(in: entry.command), detail: entry.directory)
                }
            } catch {
                try Task.checkCancellation()
                unreadable.insert(.command)
            }
        }
        try Task.checkCancellation()
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        do {
            events += try ProjectTranscripts.sessions(in: folder).map { session in
                Event(id: "transcript:" + session.id.uuidString, date: session.imported, source: .transcript,
                      title: SafetyGuards.redactSecrets(in: session.title), detail: SafetyGuards.redactSecrets(in: session.platform))
            }
        } catch { unreadable.insert(.transcript) }
        if let handoffFolder {
            do {
                events += try ProjectHandoff.opened(in: handoffFolder, projectPath: path).map { handoff in
                    Event(id: "handoff:" + handoff.id.uuidString, date: handoff.date, source: .handoff,
                          title: SafetyGuards.redactSecrets(in: handoff.from + " → " + handoff.to), detail: "")
                }
            } catch { unreadable.insert(.handoff) }
        }
        try Task.checkCancellation()
        if let commits = ProjectGitChanges.commits(project) {
            events += commits.map { commit in
                Event(id: "commit:" + commit.id, date: commit.date, source: .commit,
                      title: commit.subject.isEmpty ? "(no subject)" : commit.subject, detail: String(commit.id.prefix(9)))
            }
        } else { unreadable.insert(.commit) }
        if let channelStore {
            let names = Dictionary(uniqueKeysWithValues: agents.map { ($0.id, $0.name) })
            do {
                events += try channelStore.recentRuns(for: project).map { run in
                    let agent = names[run.agentID] ?? "Former agent"
                    return Event(id: "managed-run:" + run.id.uuidString, date: run.started, source: .managedRun,
                                 title: SafetyGuards.redactSecrets(in: run.task),
                                 detail: SafetyGuards.redactSecrets(in: "\(run.channel) · \(agent) · \(run.state.rawValue)"
                                                                    + (run.edit.map { " · \($0.state.rawValue): \($0.label)" } ?? "")))
                }
            } catch { unreadable.insert(.managedRun) }
            do {
                events += try channelStore.coordinationEvents(for: project).map { event in
                    let agent = names[event.agentID] ?? "Former agent"
                    return Event(id: "coordination:\(event.id)", date: event.date, source: .coordination,
                                 title: SafetyGuards.redactSecrets(in: event.detail),
                                 detail: SafetyGuards.redactSecrets(in: "\(event.channel) · \(agent)"))
                }
            } catch { unreadable.insert(.coordination) }
        }
        return Self(events: events.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }, unreadable: unreadable)
    }
}

struct ProjectTimelineView: View {
    @ObservedObject var model: PilotModel
    let project: RegisteredProject
    let style: WorkspaceStyle
    @State private var timeline: ProjectTimeline?
    @State private var source: ProjectTimeline.Source?
    @State private var refresh = 0

    private var events: [ProjectTimeline.Event] { timeline?.events.filter { source == nil || $0.source == source } ?? [] }

    var body: some View {
        SheetFrame("Project Timeline", icon: .history, detail: project.name, footed: notice != nil, onClose: close) {
            WorkspacePicker(label: "Event type", selection: $source, options: [.init(value: nil, title: InterfaceLanguage.text("All Events"))]
                + ProjectTimeline.Source.allCases.map { .init(value: Optional($0), title: InterfaceLanguage.text($0.rawValue)) })
                .fixedSize()
            WorkspaceIconButton(icon: .refresh, label: "Refresh Timeline") { refresh += 1 }
        } content: {
            if timeline == nil {
                WorkspaceProgress(label: "Reading project activity…")
            } else if events.isEmpty {
                WorkspaceEmpty(icon: .clock, title: "Project Timeline", message: "No matching activity") { EmptyView() }
            } else {
                WorkspaceScroll {
                    LazyVStack(spacing: 0) { ForEach(events) { event in row(event) } }
                }
            }
        } foot: {
            SheetStatus(notice)
        }
        .task(id: [refresh, model.channelRunRevision]) {
            let loaded = try? await ProjectTimeline.load(project, shellHistory: model.shellHistoryURL, handoffFolder: model.handoffFolder,
                                                         channelStore: model.channelStore, agents: model.agentRoster.profiles)
            if !Task.isCancelled { timeline = loaded }
        }
    }

    private var notice: String? {
        if let missing = timeline?.unreadable, !missing.isEmpty {
            return InterfaceLanguage.text("Some activity couldn’t be read") + ": " + missing.map { InterfaceLanguage.text($0.rawValue) }.sorted().joined(separator: ", ")
        }
        return model.terminalSettings.recordShellHistory == true ? nil : "Shell history recording is off"
    }

    private func row(_ event: ProjectTimeline.Event) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: style.gaps.group) {
            Text(verbatim: event.date.formatted(.dateTime.month().day().hour().minute()))
                .font(style.uiFont(.label).monospacedDigit()).foregroundStyle(style.secondary)
                .frame(width: 128, alignment: .leading)
            VStack(alignment: .leading, spacing: Gap.hair) {
                Text(verbatim: event.title).font(style.uiFont(.text, weight: .medium)).lineLimit(3)
                if !event.detail.isEmpty {
                    Text(verbatim: event.detail).font(style.uiFont(.label)).foregroundStyle(style.secondary).lineLimit(1)
                }
            }
            .textSelection(.enabled)
            Spacer(minLength: Gap.close)
            WorkspaceTag(text: InterfaceLanguage.text(event.source.rawValue))
        }
        .padding(.vertical, Gap.inside)
        .overlay(alignment: .bottom) { WorkspaceRule() }
        .padding(.horizontal, style.gaps.group)
        .accessibilityElement(children: .combine)
    }

    private func close() { model.closeSheet() }
}
