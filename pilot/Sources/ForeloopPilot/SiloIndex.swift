import ForeloopCore
import SwiftUI

extension PilotModel {
    /// What Foreloop knows about a Space, as Silo shows it: waiting on the person's approval (a paste or an install),
    /// a failed install, an install running, or the session's own state.
    func siloState(for space: SpaceRuntime) -> SiloTileState {
        let pasteWaiting = pasteApprovals.all.contains { !$0.quick && $0.spaceName == space.definition.name }
        let installWaiting = pendingInstall?.spaceID == space.id
        return SiloTileState.resolve(
            installed: space.resolution.isInstalled || space.id == SpaceBar.permanentID,
            installing: installingSpaceIDs.contains(space.id),
            tabs: space.tabs.count,
            open: space.terminalStatus == .open,
            waiting: pasteWaiting || installWaiting ? InterfaceLanguage.text("Approval") : nil,
            failure: installNotices[space.id] == nil ? nil : InterfaceLanguage.text("Install failed"))
    }
}

/// Attention item surfaced in One Silo's session strip, title bar and footer.
struct SiloAttentionItem: Identifiable {
    let id: String
    let spaceID: String
    let name: String
    let reason: String
    let waiting: Bool
}

extension PilotModel {
    /// Count of real pending approvals or actionable space waits (paste, install, managed approvals), never inflated
    /// by high usage quotas (D-066).
    var siloPendingApprovalCount: Int {
        let managedPending = approvals.filter { $0.state == .pending }.count
        let spaceWaits = barSpaces.filter {
            let state = siloState(for: $0)
            return state.isWaiting || state.isFailure
        }.count
        return managedPending + spaceWaits
    }

    /// Actionable Space items surfaced in One Silo's header when an approval or install failure needs attention.
    var siloAttentionItems: [SiloAttentionItem] {
        var items: [SiloAttentionItem] = []
        for space in barSpaces {
            let state = siloState(for: space)
            switch state {
            case .waiting(let reason):
                items.append(SiloAttentionItem(id: space.id, spaceID: space.id, name: space.definition.name, reason: reason, waiting: true))
            case .failed(let reason):
                items.append(SiloAttentionItem(id: space.id, spaceID: space.id, name: space.definition.name, reason: reason, waiting: false))
            default: break
            }
        }
        return items
    }
}

/// One Silo's horizontal Space bar (D-058, from Citadel bracket tabs): joined outlined cells `[1] SHELL`, `[2] CODEX`,
/// the selected cell filled with diagonal hatching, a running Space marked by a lit bar inside its cell, an unavailable
/// agent drawn with dotted brackets, and Explore Agents in the separate `[+]` cell at right.
struct SiloSpaceBar: View {
    @ObservedObject var model: PilotModel
    let compact: Bool
    var body: some View {
        let spaces = model.barSpaces
        let more = model.agentCatalogue.filter { !model.isInBar($0.id) }.count
        HStack(spacing: 8) {
            GeometryReader { bank in
                let layout = SpaceKeyWidths(available: bank.size.width, count: spaces.count,
                                            minimum: SiloGrid.spaceCellWidth(compact: compact), gap: -1)
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(spacing: -1) {
                            ForEach(Array(spaces.enumerated()), id: \.element.id) { index, space in
                                let selected = space.id == model.activeSpaceID
                                SiloBracketSpaceCell(space: space, index: index + 1,
                                                     state: model.siloState(for: space), selected: selected,
                                                     meter: model.spaceMeter(for: space.id),
                                                     compact: compact, width: layout.cell) {
                                    model.selectSpace(id: space.id)
                                }
                                .spaceKeyDetails(space, model: model)
                                .zIndex(selected ? 2 : 0)
                                .id(space.id)
                            }
                        }
                        .frame(height: bank.size.height)
                        .padding(2)
                    }
                    .padding(-2)
                    .scrollIndicators(.hidden)
                    .onChange(of: model.activeSpaceID, initial: true) { _, id in proxy.scrollTo(id, anchor: .center) }
                    .onChange(of: layout) { _, _ in proxy.scrollTo(model.activeSpaceID, anchor: .center) }
                }
            }

            SiloExploreBracketCell(more: more, compact: compact, action: model.showExploreAgents)
        }
        .frame(height: SiloGrid.spaceCellHeight(compact: compact))
    }
}

private struct SiloBracketSpaceCell: View {
    @ObservedObject var space: SpaceRuntime
    let index: Int
    let state: SiloTileState
    let selected: Bool
    let meter: SpaceMeterReading?
    let compact: Bool
    let width: CGFloat
    let action: () -> Void
    @Environment(\.siloColors) private var colors
    @Environment(\.colorSchemeContrast) private var contrast

    private var unavailable: Bool { state == .unavailable }

    var body: some View {
        SiloButton(action: action) { hovered, pressed, focused in
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: compact ? 1 : 3) {
                    HStack(spacing: 5) {
                        bracketIndex
                        Text(verbatim: space.definition.name.uppercased())
                            .font(SiloType.mono(compact ? 11.5 : 13, selected ? .bold : .semibold))
                            .tracking(0.35)
                            .foregroundStyle(nameColor)
                            .lineLimit(1).minimumScaleFactor(0.88)
                        if let glyph = state.glyph {
                            CapsaGlyph(icon: glyph.icon, size: 10)
                                .foregroundStyle(stateColor)
                        }
                    }
                    HStack(spacing: 4) {
                        Text(verbatim: subline)
                            .font(SiloType.mono(compact ? 10 : 11, .medium))
                            .tracking(0.2)
                            .foregroundStyle(stateColor)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if width < 226, let meter { reading(meter, inline: true) }
                    }
                }
                if width >= 226, let meter { reading(meter, inline: false) }
            }
            .padding(.leading, width < 132 ? 6 : compact ? 9 : 13)
            .padding(.trailing, space.attention != nil ? 20 : compact ? 9 : 13)
            .padding(.vertical, compact ? 3 : 4)
            .frame(width: width, alignment: .leading)
            .frame(maxHeight: .infinity)
            .background {
                ZStack {
                    if pressed {
                        colors.selectFill
                    } else if selected {
                        colors.selectFill
                        SiloHatch(pitch: 5, opacity: contrast == .increased ? 0.12 : 0.20)
                    } else if hovered {
                        colors.panel
                    } else {
                        colors.ground.opacity(0.75)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if state.isRunning {
                    Rectangle()
                        .fill(selected ? colors.barBright : colors.rule.opacity(0.85))
                        .frame(height: 2)
                        .padding(.horizontal, 4)
                        .padding(.bottom, 2)
                        .accessibilityHidden(true)
                }
            }
            .siloOutline(borderColor, width: selected ? 1.25 : 1, form: state.outline)
            .siloFocusRing(focused, outset: 1)
        }
        .accessibilityLabel("\(space.definition.name) Space")
        .accessibilityValue(state.needsAttention ? "\(state.line), \(spaceStatusLabel(space, meter))"
                            : spaceStatusLabel(space, meter))
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var bracketIndex: some View {
        Text(verbatim: "[\(index)]")
            .font(SiloType.mono(compact ? 10 : 10.5, .bold))
            .foregroundStyle(selected ? colors.ink : colors.dim)
            .padding(.horizontal, unavailable ? 2 : 0)
            .overlay {
                if unavailable {
                    Rectangle().inset(by: 0.5).stroke(colors.rule.opacity(0.7), style: StrokeStyle(lineWidth: 0.75, dash: [1.5, 2]))
                }
            }
            .accessibilityHidden(true)
    }

    private var nameColor: Color {
        if state.isFailure { return colors.alert }
        if state.isWaiting { return colors.wait }
        if unavailable { return colors.dim }
        return selected ? colors.ink : colors.ink.opacity(0.88)
    }

    private var stateColor: Color {
        switch state {
        case .waiting: colors.wait
        case .failed: colors.alert
        default: colors.dim
        }
    }

    private var borderColor: Color {
        if state.isFailure { return colors.alert }
        if state.isWaiting { return colors.wait }
        return selected ? colors.ink.opacity(0.78) : colors.rule.opacity(unavailable ? 0.52 : 0.75)
    }

    private var subline: String {
        switch state {
        case .waiting(let reason): return reason.uppercased()
        case .failed(let reason): return reason.uppercased()
        case .installing: return InterfaceLanguage.text("Installing").uppercased()
        case .unavailable: return InterfaceLanguage.text("Not installed").uppercased()
        case .starting: return InterfaceLanguage.text("Starting").uppercased()
        case .idle: return InterfaceLanguage.text("Idle").uppercased()
        case .running(let tabs): return tabs > 1 ? "\(tabs) TABS" : InterfaceLanguage.text("Running").uppercased()
        }
    }

    private func reading(_ meter: SpaceMeterReading, inline: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: inline ? 4 : 7) {
            Text(verbatim: meter.stale ? "STALE" : meter.windowTag)
                .font(SiloType.mono(inline ? 10 : 11, .medium))
                .foregroundStyle(colors.dim)
            if !meter.stale {
                Text(verbatim: meter.percentText)
                    .font(SiloType.mono(inline ? 11 : 16, .bold))
                    .foregroundStyle(selected ? colors.ink : colors.barBright)
            }
        }
        .fixedSize()
        .accessibilityHidden(true)
    }
}

/// Separate `[+]` Explore Agents cell at the trailing end of the Space bar.
private struct SiloExploreBracketCell: View {
    let more: Int
    let compact: Bool
    let action: () -> Void
    @Environment(\.siloColors) private var colors

    var body: some View {
        SiloButton(action: action) { hovered, pressed, focused in
            HStack(spacing: compact ? 6 : 9) {
                Text(verbatim: "[+]")
                    .font(SiloType.mono(compact ? 10.5 : 11, .bold))
                    .foregroundStyle(hovered || focused ? colors.select : colors.ink)
                Text(verbatim: more > 0 ? InterfaceLanguage.text("Explore").uppercased() : InterfaceLanguage.text("Explore Agents").uppercased())
                    .font(SiloType.mono(compact ? 11 : 12, .bold))
                    .foregroundStyle(colors.ink)
                if more > 0 {
                    Rectangle().fill(colors.rule).frame(width: 1, height: 14).accessibilityHidden(true)
                    Text(verbatim: "\(more) MORE")
                        .font(SiloType.mono(compact ? 10 : 11, .medium))
                        .foregroundStyle(colors.dim)
                }
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, compact ? 10 : 16)
            .frame(maxHeight: .infinity)
            .background(pressed ? colors.selectFill : hovered ? colors.panel : colors.ground.opacity(0.6))
            .siloOutline(hovered ? colors.ink : colors.rule.opacity(0.8), width: 1, form: .dashed)
            .siloFocusRing(focused, outset: 1)
        }
        .help("Explore agents: add agents to the bar or install their CLIs")
        .accessibilityLabel(InterfaceLanguage.text("Explore agents"))
        .accessibilityValue(more > 0 ? "\(more) more available" : "All agents are in the bar")
    }
}
