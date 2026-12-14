import ForeloopCore
import SwiftUI

@MainActor
final class PaneWorkers: ObservableObject {
    @Published private(set) var activity = SubagentActivity()
    nonisolated init() {}

    func clear() {
        if !activity.rows.isEmpty { activity = SubagentActivity() }
    }

    func apply(_ events: [WorkerEvent]) {
        guard !events.isEmpty else { return }
        var next = activity
        for event in events { next.apply(event) }
        if next != activity { activity = next }
    }
}

/// Only sessions started as agents belong here. A Shell, install helper or remote host
/// does not become an agent just because its terminal is mounted.
struct AgentActivityPage: View {
    @State private var history = [ChannelStore.ProjectRun]()
    @State private var historyUnavailable = false
    private var project: RegisteredProject? { model.inspectedProject ?? model.projects.entry(at: model.activeProjectPath) }
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                SurfaceTitle(InterfaceLanguage.text("Agent Activity"), style: style, icon: .agentActivity)
                Spacer()
                Button(InterfaceLanguage.text("Subagent settings")) {
                    model.openSettings(section: .notifications)
                }
                .help(InterfaceLanguage.text("Settings → Notifications → Subagent activity"))
            }
            .padding(.horizontal, 20).frame(height: style.pageHeaderHeight)
            SurfaceRule(style: style)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if historyUnavailable {
                        Text(InterfaceLanguage.text("Couldn’t load Channel runs.")).foregroundStyle(style.alert)
                    }
                    if !history.isEmpty {
                        instrumentLabel(InterfaceLanguage.text("Channel runs"), style: style)
                        ForEach(history.prefix(12), id: \.id) { run in
                            let agent = model.agentRoster.profiles.first { $0.id == run.agentID }
                            HStack(spacing: 14) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(verbatim: [agent?.name ?? run.platform, ChannelProvider(rawValue: run.platform)?.title ?? run.platform, "#" + run.channel].joined(separator: " · "))
                                        .font(style.uiFont(size: 13, weight: .semibold)).lineLimit(1)
                                    Text(verbatim: run.task).lineLimit(2).foregroundStyle(style.secondary)
                                }
                                Spacer()
                                Text(InterfaceLanguage.text(run.edit?.state.rawValue ?? run.state.rawValue))
                                    .font(style.monoFont(size: 11.5)).fixedSize()
                                Text(run.started, style: .time).foregroundStyle(style.secondary)
                            }
                            .accessibilityElement(children: .combine)
                            SurfaceRule(style: style)
                        }
                    }
                    if history.isEmpty && !historyUnavailable && !model.spaces.contains(where: { $0.panes.contains(where: \.runsAgent) }) {
                        WorkspaceIllustration(style: style, agents: [], icon: .agentActivity)
                            .frame(maxWidth: .infinity).padding(.top, 48)
                        Text(InterfaceLanguage.text("Start an agent in a Space to see it here."))
                            .foregroundStyle(style.secondary).frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    ForEach(model.spaces) { space in
                        ActivitySpace(space: space, model: model, style: style)
                    }
                }
                .frame(maxWidth: 1080, alignment: .leading).padding(20)
                .frame(maxWidth: .infinity)
            }
            .background(style.pageGround)
            SurfaceRule(style: style)
            Text(InterfaceLanguage.text(model.useSpaceAttention
                ? "Only reported subagents appear. Codex and Antigravity need hooks in Settings → Notifications. Delegating shows a request in progress."
                : "Space attention is off. Turn it on in Settings → Notifications to receive subagent activity."))
                .foregroundStyle(style.secondary).font(style.uiFont(size: 12))
                .fixedSize(horizontal: false, vertical: true).padding(16)
        }
        .font(style.uiFont(size: 13)).background(style.pageRail)
        .task(id: "\(project?.path ?? ""):\(model.channelRunRevision)") {
            historyUnavailable = false
            guard let store = model.channelStore, let project else { history = []; return }
            let rows = await Task.detached { try? store.recentRuns(for: project) }.value
            guard !Task.isCancelled else { return }
            historyUnavailable = rows == nil
            history = rows ?? []
        }
        .onExitCommand { model.workspaceSheet = nil }
    }
}

private struct ActivitySpace: View {
    @ObservedObject var space: SpaceRuntime
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle

    var body: some View {
        if space.panes.contains(where: \.runsAgent) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) {
                    SpaceMark(spaceID: space.id, size: 19, iconStyle: style.look.icons)
                    Text(verbatim: space.definition.name)
                }
                    .font(style.uiFont(size: 16, weight: .semibold))
                    .accessibilityAddTraits(.isHeader).padding(.bottom, 9)
                ForEach(Array(space.tabs.enumerated()), id: \.element.id) { index, tab in
                    ForEach(Array(tab.layout.paneIDs.enumerated()), id: \.element) { number, id in
                        if let pane = space.panes.first(where: { $0.id == id && $0.runsAgent }) {
                            let folder = space.folderLabel(for: id, among: space.tabs.map(\.selectedPaneID))
                            let title = tab.name ?? "\(folder) \(index + 1)"
                            let label = tab.paneNames?[id] ?? InterfaceLanguage.format("Pane %@", String(number + 1))
                            ActivitySession(workers: pane.workers, title: title, label: label,
                                            status: space.paneStatus(pane), style: style, paneID: id) {
                                guard model.confirmation == nil, model.workspaceSheet == .agentActivity,
                                      space.tabs.contains(where: { $0.layout.paneIDs.contains(id) && $0.id == tab.id }) else { return }
                                model.workspaceSheet = nil
                                model.selectSpace(id: space.id)
                                model.selectPreviewPane(id, tab: tab.id, in: space)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct ActivitySession: View {
    @ObservedObject var workers: PaneWorkers
    let title: String
    let label: String
    let status: String
    let style: WorkspaceStyle
    let paneID: UUID
    let select: () -> Void

    var body: some View {
        let rows = workers.activity.rows
        VStack(alignment: .leading, spacing: 0) {
            SurfaceRule(style: style)
            HStack(spacing: 12) {
                Button(action: select) {
                    HStack(spacing: 10) {
                        CapsaGlyph(icon: .terminal, style: style.look.icons, size: 15)
                        Text(verbatim: title).fontWeight(.semibold)
                        Text(verbatim: label).foregroundStyle(style.secondary)
                        Spacer(minLength: 8)
                        Text(InterfaceLanguage.text(status)).foregroundStyle(style.collaborationFill)
                        CapsaGlyph(icon: .chevronRight, style: style.look.icons, size: 13)
                    }
                    .frame(minHeight: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain).surfaceFocusRing(style)
                .help(InterfaceLanguage.text("Go to this pane"))
                .accessibilityIdentifier("activity.open." + paneID.uuidString)
            }
            if rows.isEmpty {
                Text(InterfaceLanguage.text("No subagents reported"))
                    .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                    .padding(.leading, 25).padding(.bottom, 12)
            } else {
                HStack {
                    Text(rows.count == 1 ? InterfaceLanguage.text("1 subagent") : InterfaceLanguage.format("%@ subagents", String(rows.count)))
                    Spacer()
                    Button(InterfaceLanguage.text("Clear list")) { workers.clear(); InterfaceSounds.shared.play(.clearWorkers) }
                        .quietButton(style)
                        .accessibilityIdentifier("activity.clear." + paneID.uuidString)
                        .help(InterfaceLanguage.text("Clear this list without stopping any agents."))
                }
                .font(style.uiFont(size: 12)).foregroundStyle(style.secondary).padding(.leading, 25)
                VStack(spacing: 8) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        HStack(spacing: 10) {
                            Text("\(index + 1)").foregroundStyle(style.secondary)
                            Text(verbatim: row.name)
                            Spacer()
                            Text(InterfaceLanguage.text(row.delegation ? "Delegating" : "Started"))
                                .foregroundStyle(style.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.leading, 14).overlay(alignment: .leading) { Rectangle().fill(style.rim).frame(width: 1) }
                .padding(.leading, 28).padding(.top, 6).padding(.bottom, 16)
            }
        }
        .lineLimit(1).truncationMode(.middle)
        .padding(.horizontal, 14)
        .font(style.monoFont(size: 12)).background(style.sidebar)
    }
}
