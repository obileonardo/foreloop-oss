import ForeloopCore
import SwiftUI

struct DailyUsageView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @Environment(\.severanceProgramSize) private var programSize
    private enum Grouping: String, CaseIterable, Identifiable {
        case platform = "Platform"
        case project = "Project"
        case agent = "Agent"
        var id: Self { self }
    }

    @State private var grouping = Grouping.agent
    @State private var day = Date.now
    @State private var history: ChannelStore.DailyUsage?
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                SurfaceTitle("Usage History", style: style, icon: .activity)
                Spacer()
                DatePicker("Day", selection: $day, in: ...Date.now, displayedComponents: .date)
                WorkspaceIconButton(icon: .close, label: "Close Usage History", style: style, size: 27) {
                    model.workspaceSheet = nil
                }
            }
            .padding(16)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let error { Text(error).foregroundStyle(style.alert) }
                    else if let history {
                        Text("Managed runs").font(style.uiFont(size: 14, weight: .semibold))
                        if history.agents.isEmpty { Text("No managed usage records for this day.").foregroundStyle(style.secondary) }
                        if !history.agents.isEmpty {
                            WorkspaceSegmentedPicker(label: "Group usage by", selection: $grouping,
                                                     options: Grouping.allCases.map { .init(value: $0, title: $0.rawValue) },
                                                     style: style, fitsOptionLabels: true)
                            let groups = Dictionary(grouping: history.agents, by: groupKey)
                            ForEach(groups.keys.sorted { groupName($0).localizedStandardCompare(groupName($1)) == .orderedAscending }, id: \.self) { key in
                                if let records = groups[key] {
                                    totals(for: records, name: groupName(key))
                                }
                            }
                        }
                        Divider()
                        Text("Account quota").font(style.uiFont(size: 14, weight: .semibold))
                        if history.accounts.isEmpty { Text("No provider reading for this day.").foregroundStyle(style.secondary) }
                        ForEach(history.accounts, id: \.platform) { account in
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(account.platform.capitalized) · \(account.sample.sampledAt.formatted(date: .omitted, time: .shortened))")
                                    .font(style.uiFont(size: 12, weight: .semibold))
                                Text(account.sample.windows.map {
                                    "\(UsageWindowName.full(minutes: $0.windowMinutes)) \($0.quotaPercent.formatted(.number.precision(.fractionLength(0...1))))% used"
                                }.joined(separator: " · "))
                            }
                        }
                        Text("Quota shows the last account reading of the day. Project and agent totals use token counts reported for individual turns.")
                            .foregroundStyle(style.secondary)
                    } else { ProgressView() }
                }
                .font(style.uiFont(size: 12)).frame(maxWidth: .infinity, alignment: .leading).padding(20)
            }
        }
        .foregroundStyle(style.ink).background(style.sidebar)
        .frame(width: min(620, programSize?.width ?? 620), height: min(420, programSize?.height ?? 420))
        .task(id: day) { await refresh() }
        .onChange(of: model.channelRunRevision) { _, _ in Task { await refresh() } }
        .onExitCommand { model.workspaceSheet = nil }
    }

    private func groupKey(_ record: ChannelStore.DailyUsage.AgentTotal) -> String {
        switch grouping {
        case .platform: record.platform
        case .project: record.project
        case .agent: record.agentID.uuidString
        }
    }

    private func groupName(_ key: String) -> String {
        switch grouping {
        case .platform: key.capitalized
        case .project: key
        case .agent: model.agentRoster.profiles.first(where: { $0.id.uuidString == key })?.name ?? key
        }
    }

    @ViewBuilder
    private func totals(for records: [ChannelStore.DailyUsage.AgentTotal], name: String) -> some View {
        let measured = records.reduce(0) { $0 + $1.measuredRuns }
        let missing = records.reduce(0) { $0 + $1.unmeasuredRuns }
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(style.uiFont(size: 12, weight: .semibold)).textSelection(.enabled)
            if measured > 0 {
                let input = records.reduce(Decimal.zero) { $0 + Decimal($1.input) }
                let output = records.reduce(Decimal.zero) { $0 + Decimal($1.output) }
                let count = measured == 1 ? "1 measured turn" : "\(measured) measured turns"
                Text("\(input.formatted()) input · \(output.formatted()) output tokens · \(count)")
            }
            if missing > 0 { Text(missing == 1 ? "Usage unavailable for 1 attempt." : "Usage unavailable for \(missing) attempts.") }
        }
    }

    private func refresh() async {
        let selected = day
        guard let store = model.channelStore else { error = "Usage history storage is unavailable."; return }
        do {
            let result = try await Task.detached { try store.dailyUsage(on: selected) }.value
            guard !Task.isCancelled, day == selected else { return }
            history = result
            error = nil
        } catch { if day == selected { self.error = error.localizedDescription } }
    }
}
