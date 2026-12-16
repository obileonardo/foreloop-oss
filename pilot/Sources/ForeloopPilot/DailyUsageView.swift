import ForeloopCore
import SwiftUI

struct DailyUsageView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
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
        SheetFrame("Usage History", icon: .activity, width: \.sheet, height: SheetHeight.medium, onClose: { model.closeSheet() }) {
            DayStepper(day: $day)
        } content: {
            if let error {
                SheetNote(error, alert: true).padding(style.gaps.group)
            } else if let history {
                SheetPage {
                    SheetSection("Managed runs") {
                        if history.agents.isEmpty {
                            SheetNote("No managed usage records for this day.")
                        } else {
                            WorkspaceSegmentedPicker(label: "Group usage by", selection: $grouping,
                                                     options: Grouping.allCases.map { .init(value: $0, title: InterfaceLanguage.text($0.rawValue)) })
                                .fixedSize()
                            let groups = Dictionary(grouping: history.agents, by: groupKey)
                            VStack(spacing: 0) {
                                ForEach(groups.keys.sorted { groupName($0).localizedStandardCompare(groupName($1)) == .orderedAscending }, id: \.self) { key in
                                    if let records = groups[key] {
                                        totals(for: records, name: groupName(key))
                                    }
                                }
                            }
                        }
                    }
                    SheetSection("Account quota") {
                        if history.accounts.isEmpty { SheetNote("No provider reading for this day.") }
                        VStack(spacing: 0) {
                            ForEach(history.accounts, id: \.platform) { account in
                                line(account.platform.capitalized, note: account.sample.sampledAt.formatted(date: .omitted, time: .shortened),
                                     value: account.sample.windows.map {
                                         InterfaceLanguage.text(UsageWindowName.full(minutes: $0.windowMinutes)) + " "
                                             + InterfaceLanguage.format("%@ used", ($0.quotaPercent / 100).formatted(.percent.precision(.fractionLength(0...1))))
                                     }.joined(separator: " · "))
                            }
                        }
                    }
                    SheetNote("Quota shows the last account reading of the day. Project and agent totals use token counts reported for individual turns.")
                }
            } else {
                WorkspaceProgress(label: "Reading usage history")
            }
        }
        .task(id: day) { await refresh() }
        .onChange(of: model.channelRunRevision) { _, _ in Task { await refresh() } }
    }

    private func line(_ name: String, note: String?, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Gap.inside) {
            Text(verbatim: name).font(style.uiFont(.text, weight: .medium)).lineLimit(1).truncationMode(.middle)
            if let note { Text(verbatim: note).font(style.uiFont(.label)).foregroundStyle(style.secondary) }
            Spacer(minLength: Gap.close)
            Text(verbatim: value).font(style.uiFont(.text)).monospacedDigit().foregroundStyle(style.secondary).multilineTextAlignment(.trailing)
        }
        .textSelection(.enabled)
        .padding(.vertical, Gap.close)
        .overlay(alignment: .bottom) { WorkspaceRule() }
        .accessibilityElement(children: .combine)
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

    private func totals(for records: [ChannelStore.DailyUsage.AgentTotal], name: String) -> some View {
        let measured = records.reduce(0) { $0 + $1.measuredRuns }
        let missing = records.reduce(0) { $0 + $1.unmeasuredRuns }
        var parts: [String] = []
        if measured > 0 {
            let input = records.reduce(Decimal.zero) { $0 + Decimal($1.input) }
            let output = records.reduce(Decimal.zero) { $0 + Decimal($1.output) }
            parts.append(InterfaceLanguage.format("%@ in", input.formatted()) + " · " + InterfaceLanguage.format("%@ out", output.formatted()))
            parts.append(InterfaceLanguage.format(measured == 1 ? "%@ turn" : "%@ turns", measured.formatted()))
        }
        if missing > 0 { parts.append(InterfaceLanguage.format("%@ not reported", missing.formatted())) }
        return line(name, note: nil, value: parts.joined(separator: " · "))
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

/// One day back, one day on. The last day is today.
private struct DayStepper: View {
    @Binding var day: Date
    @Environment(\.workspaceStyle) private var style

    private var today: Bool { Calendar.current.isDateInToday(day) }

    var body: some View {
        HStack(spacing: Gap.hair) {
            Button { InterfaceSounds.shared.press { move(-1) } } label: {
                CapsaGlyph(icon: .chevronRight, size: style.glyphs.control).scaleEffect(x: -1)
            }
            .buttonStyle(WorkspaceButtonStyle(role: .quiet, iconOnly: true))
            .workspaceHelp("Previous day").accessibilityLabel(InterfaceLanguage.text("Previous day"))
            Text(verbatim: today ? InterfaceLanguage.text("Today") : day.formatted(date: .abbreviated, time: .omitted))
                .font(style.uiFont(.text, weight: .medium)).monospacedDigit().frame(minWidth: 96)
            WorkspaceIconButton(icon: .chevronRight, label: "Next day") { move(1) }.disabled(today)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(InterfaceLanguage.text("Day"))
    }

    private func move(_ days: Int) {
        if let next = Calendar.current.date(byAdding: .day, value: days, to: day) { day = min(next, .now) }
    }
}
