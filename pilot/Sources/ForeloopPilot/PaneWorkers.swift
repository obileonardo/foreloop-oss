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

    private var sessions: Bool { model.spaces.contains { $0.panes.contains(where: \.runsAgent) } }

    var body: some View {
        WorkspacePage(title: "Activity", icon: .agentActivity) {
            EmptyView()
        } actions: {
            WorkspaceIconButton(icon: .settings, label: "Subagent settings") { model.openSettings(section: .notifications) }
        } side: {
            EmptyView()
        } content: {
            if !sessions && history.isEmpty && !historyUnavailable {
                WorkspaceEmpty(icon: .agentActivity, title: "No agents running", message: "Start an agent in a Space to see it here.") { EmptyView() }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                WorkspaceScroll {
                    VStack(alignment: .leading, spacing: style.gaps.section) {
                        if sessions {
                            VStack(alignment: .leading, spacing: 0) {
                                SectionHeader("Sessions")
                                ForEach(model.spaces) { space in
                                    ActivitySpace(space: space, model: model, style: style)
                                }
                                Text(InterfaceLanguage.text(model.useSpaceAttention
                                    ? "Subagents appear here once their CLI reports them. Codex and Antigravity need hooks first, in Settings → Notifications."
                                    : "Space attention is off. Turn it on in Settings → Notifications to receive subagent activity."))
                                    .foregroundStyle(style.secondary).font(style.uiFont(.label)).lineSpacing(style.scale.lineSpacing(.label))
                                    .fixedSize(horizontal: false, vertical: true).padding(.top, Gap.inside)
                            }
                        }
                        if historyUnavailable {
                            Text(InterfaceLanguage.text("Couldn’t load Channel runs.")).foregroundStyle(style.alert)
                        }
                        if !history.isEmpty { runs }
                    }
                    .modifier(PageColumn())
                }
            }
        } foot: {
            EmptyView()
        }
        .font(style.uiFont(.text))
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

    private var runs: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader("Channel runs")
            ForEach(history.prefix(12), id: \.id) { run in
                ActivityRun(run: run, agent: model.agentRoster.profiles.first { $0.id == run.agentID }, style: style)
                WorkspaceRule(.quiet)
            }
        }
    }
}

/// One task an agent was sent from a Channel, with the same face it has everywhere else.
private struct ActivityRun: View {
    let run: ChannelStore.ProjectRun
    let agent: AgentProfile?
    let style: WorkspaceStyle

    private var provider: String { ChannelProvider(rawValue: run.platform)?.title ?? run.platform }

    var body: some View {
        HStack(spacing: Gap.inside) {
            if let agent {
                AgentPortrait(portrait: agent.displayedPortrait, style: style, size: PortraitSize.row)
            } else {
                SpaceMark(spaceID: run.platform, size: style.glyphs.header, iconStyle: style.look.icons).frame(width: PortraitSize.row)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: agent?.name ?? provider).font(style.uiFont(.text, weight: .semibold))
                Text(verbatim: run.task).foregroundStyle(style.secondary).help(run.task)
            }
            .lineLimit(1)
            Spacer(minLength: Gap.close)
            Text(verbatim: (agent == nil ? "" : provider + " · ") + "#" + run.channel)
                .font(style.uiFont(.label)).foregroundStyle(style.secondary).lineLimit(1)
            if let edit = run.edit {
                WorkspaceTag(text: InterfaceLanguage.text(edit.state.rawValue), icon: .pencil)
            } else {
                WorkspaceTag(text: InterfaceLanguage.text(run.state.rawValue), icon: run.state.sign.icon, alert: run.state == .failed)
            }
            Text(run.started, style: .time).font(style.uiFont(.label)).foregroundStyle(style.secondary).monospacedDigit()
        }
        .frame(minHeight: Height.header + Gap.close)
        .accessibilityElement(children: .combine)
    }
}

private struct ActivitySpace: View {
    @ObservedObject var space: SpaceRuntime
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle

    var body: some View {
        ForEach(space.tabs) { tab in
            ForEach(Array(tab.layout.paneIDs.enumerated()), id: \.element) { number, id in
                if let pane = space.panes.first(where: { $0.id == id && $0.runsAgent }) {
                    let split = tab.layout.paneIDs.count > 1
                    ActivitySession(workers: pane.workers, space: space.definition.name, spaceID: space.id, title: space.title(of: tab),
                                    pane: tab.paneNames?[id] ?? (split ? InterfaceLanguage.format("Pane %@", String(number + 1)) : nil),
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

/// One running agent: where it is, what it is doing, and whoever it has asked to help.
private struct ActivitySession: View {
    @ObservedObject var workers: PaneWorkers
    let space: String
    let spaceID: String
    let title: String
    let pane: String?
    let status: String
    let style: WorkspaceStyle
    let paneID: UUID
    let select: () -> Void

    private var sign: WorkspaceIcon? {
        switch status {
        case "Working": .play
        case "Finished": .done
        case "Failed": .alert
        case "Ready", "Open", "Starting": nil
        default: .question
        }
    }

    var body: some View {
        let rows = workers.activity.rows
        VStack(alignment: .leading, spacing: 0) {
            Button(action: select) {
                HStack(spacing: Gap.inside) {
                    SpaceMark(spaceID: spaceID, size: style.glyphs.header, iconStyle: style.look.icons).frame(width: PortraitSize.row)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: space).font(style.uiFont(.text, weight: .semibold))
                        Text(verbatim: [title, pane].compactMap(\.self).joined(separator: " · "))
                            .font(style.uiFont(.label)).foregroundStyle(style.secondary)
                    }
                    Spacer(minLength: Gap.close)
                    WorkspaceTag(text: InterfaceLanguage.text(status), icon: sign, lit: status == "Working", alert: status == "Failed")
                    CapsaGlyph(icon: .chevronRight, size: style.glyphs.inline).foregroundStyle(style.secondary)
                }
                .frame(minHeight: Height.header + Gap.close)
            }
            .buttonStyle(WorkspaceRowStyle(tall: true))
            .padding(.horizontal, -Gap.inside)
            .help(InterfaceLanguage.text("Go to this pane"))
            .accessibilityIdentifier("activity.open." + paneID.uuidString)
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: Gap.close) {
                        Text(rows.count == 1 ? InterfaceLanguage.text("1 subagent") : InterfaceLanguage.format("%@ subagents", String(rows.count)))
                            .font(style.uiFont(.label)).foregroundStyle(style.secondary)
                        Spacer(minLength: Gap.close)
                        WorkspaceButton("Clear List", role: .quiet, size: .small) { workers.clear(); InterfaceSounds.shared.play(.clearWorkers) }
                            .accessibilityIdentifier("activity.clear." + paneID.uuidString)
                            .help(InterfaceLanguage.text("Clear this list without stopping any agents."))
                    }
                    ForEach(rows) { row in
                        HStack(spacing: Gap.close) {
                            Text(verbatim: row.name)
                            Spacer(minLength: Gap.close)
                            Text(InterfaceLanguage.text(row.delegation ? "Delegating" : "Started")).foregroundStyle(style.secondary)
                        }
                        .frame(height: Height.small)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.leading, Gap.inside)
                .overlay(alignment: .leading) { WorkspaceRule(.quiet, vertical: true) }
                .padding(.leading, PortraitSize.row / 2).padding(.bottom, Gap.inside)
            }
            WorkspaceRule(.quiet)
        }
        .lineLimit(1).truncationMode(.middle)
    }
}
