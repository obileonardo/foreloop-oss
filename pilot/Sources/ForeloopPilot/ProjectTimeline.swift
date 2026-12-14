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
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                SurfaceTitle("Project Timeline", style: style)
                Text(project.name).font(style.uiFont(size: 12)).foregroundStyle(style.secondary).lineLimit(1)
                Spacer()
                WorkspaceMenuPicker(label: "Event type", selection: $source,
                                    options: [.init(value: nil, title: "All Events")]
                                        + ProjectTimeline.Source.allCases.map { .init(value: Optional($0), title: $0.rawValue) },
                                    style: style)
                    .fixedSize()
                WorkspaceIconButton(icon: .refresh, label: "Refresh Timeline", style: style, size: 26) { refresh += 1 }
                WorkspaceIconButton(icon: .close, label: "Close Project Timeline", style: style, size: 27, action: close)
            }
            .padding(.horizontal, 16).frame(height: 52)
            rule
            if timeline == nil {
                ProgressView("Reading project activity…").controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if events.isEmpty {
                Text("No matching activity").font(style.uiFont(size: 13)).foregroundStyle(style.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(events) { event in
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            instrumentLabel(event.source.rawValue, style: style)
                            Text(event.date.formatted(date: .abbreviated, time: .shortened))
                                .font(style.uiFont(size: 11).monospacedDigit()).foregroundStyle(style.secondary)
                        }
                        .frame(width: 152, alignment: .leading)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: event.title).font(style.uiFont(size: 13, weight: .medium)).lineLimit(3)
                            if !event.detail.isEmpty {
                                Text(verbatim: event.detail).font(style.uiFont(size: 11)).foregroundStyle(style.secondary).lineLimit(1)
                            }
                        }
                        .textSelection(.enabled)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 6)
                }
                .listStyle(.plain).scrollContentBackground(.hidden).background(style.terminal)
            }
            rule
            HStack {
                if let timeline, !timeline.unreadable.isEmpty {
                    Text("Some activity couldn’t be read").help(timeline.unreadable.map(\.rawValue).sorted().joined(separator: ", "))
                } else if model.terminalSettings.recordShellHistory != true {
                    Text("Shell history recording is off")
                }
                Spacer()
            }
            .font(style.uiFont(size: 11)).foregroundStyle(style.secondary).padding(.horizontal, 16).frame(height: 40)
        }
        .foregroundStyle(style.ink).background(style.sidebar).frame(width: 760, height: 486)
        .onExitCommand(perform: close)
        .task(id: [refresh, model.channelRunRevision]) {
            let loaded = try? await ProjectTimeline.load(project, shellHistory: model.shellHistoryURL, handoffFolder: model.handoffFolder,
                                                         channelStore: model.channelStore, agents: model.agentRoster.profiles)
            if !Task.isCancelled { timeline = loaded }
        }
    }

    private func close() { model.workspaceSheet = nil }
    private var rule: some View { SurfaceRule(style: style) }
}
