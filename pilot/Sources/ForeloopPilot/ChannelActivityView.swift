import ForeloopCore
import SwiftUI

/// Per-member information for this Channel only. A file claim says who owns a path,
/// while an edit's recorded outcome says whether Foreloop actually applied it.
struct ChannelActivityView: View {
    let tickets: [ChannelStore.Ticket]
    let runs: [UUID: ChannelStore.Run]
    let result: ChannelStore.Run?
    let claims: [String]
    let style: WorkspaceStyle
    @State private var expanded = false

    private var active: [ChannelStore.Ticket] {
        tickets.filter {
            let state = runs[$0.id]?.state
            return state == .running || state == .waiting
        }
    }

    var body: some View {
        let live = active
        let latest = tickets.compactMap { runs[$0.id] }.max { $0.started < $1.started }
        if latest != nil || result != nil || !claims.isEmpty {
            VStack(alignment: .leading, spacing: Gap.close) {
                Button { expanded.toggle() } label: {
                    HStack(spacing: Gap.close) {
                        if !live.isEmpty { CapsaGlyph(icon: .play, size: style.glyphs.inline).accessibilityHidden(true) }
                        Text(InterfaceLanguage.text("Activity"))
                            .font(style.uiFont(.text, weight: .semibold))
                        Spacer(minLength: Gap.hair)
                        if !live.isEmpty {
                            Text(InterfaceLanguage.format("%@ open", String(live.count)))
                                .font(style.monoFont(.label))
                        } else if let latest {
                            Text(InterfaceLanguage.text(latest.state.rawValue))
                                .font(style.uiFont(.label)).foregroundStyle(style.secondary).lineLimit(1)
                        }
                        CapsaGlyph(icon: expanded ? .chevron : .chevronRight, size: style.glyphs.inline).foregroundStyle(style.secondary)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: Height.small).contentShape(Rectangle())
                }
                .buttonStyle(WorkspaceBareStyle())
                .accessibilityValue(InterfaceLanguage.text(expanded ? "Expanded" : "Collapsed"))
                if expanded {
                    ForEach(live) { ticket in
                        if let run = runs[ticket.id] {
                            label(run.state.rawValue)
                            Text(verbatim: ticket.text).lineLimit(3)
                            if let reason = run.waitReason { Text(verbatim: reason).foregroundStyle(style.secondary) }
                        }
                    }
                    if live.isEmpty, let latest, latest.id != result?.id,
                       let task = tickets.first(where: { $0.id == latest.ticketID }) {
                        label(latest.state.rawValue)
                        Text(verbatim: task.text).lineLimit(3)
                    }
                    if !claims.isEmpty {
                        label("Owned paths")
                        paths(claims)
                    }
                    if let result {
                        label("Last successful run")
                        if let task = tickets.first(where: { $0.id == result.ticketID }) {
                            Text(verbatim: task.text).fontWeight(.medium).lineLimit(2)
                        }
                        if let reply = result.reply {
                            Text(verbatim: reply).lineLimit(5).textSelection(.enabled)
                        }
                        if let edit = result.edit {
                            label(edit.state.rawValue)
                            paths(edit.paths)
                        }
                        if let usage = result.usage {
                            HStack(spacing: Gap.inside) {
                                counter("Input tokens", usage.inputTokens)
                                counter("Output tokens", usage.outputTokens)
                            }
                        } else {
                            Text(InterfaceLanguage.text("Usage unavailable")).foregroundStyle(style.secondary)
                        }
                    }
                }
            }
            .font(style.uiFont(.text))
            .padding(.horizontal, Gap.inside).padding(.vertical, Gap.tight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { if !live.isEmpty { style.controlOutline.fill(style.selectTint) } }
            .overlay { style.controlOutline.strokeBorder(style.quietRule, lineWidth: LineWeight.rule).allowsHitTesting(false) }
        }
    }

    private func label(_ key: String) -> some View {
        FieldLabel(key).accessibilityAddTraits(.isHeader)
    }

    private func counter(_ key: String, _ number: Int) -> some View {
        VStack(alignment: .leading, spacing: Gap.hair) {
            label(key)
            Text(verbatim: number.formatted()).font(style.monoFont(.text, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.78)
        }
        .accessibilityElement(children: .combine)
    }

    private func paths(_ list: [String]) -> some View {
        ForEach(list, id: \.self) { path in
            Text(verbatim: path).font(style.monoFont(.label)).lineLimit(1)
                .truncationMode(.middle).help(path).textSelection(.enabled)
        }
    }
}
