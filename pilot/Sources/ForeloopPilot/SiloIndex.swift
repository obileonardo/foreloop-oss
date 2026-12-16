import ForeloopCore
import SwiftUI

extension PilotModel {
    /// What Foreloop knows about a Space, as Silo shows it: waiting on the person's approval (a paste or an install),
    /// a failed install, an install running, or the session's own state.
    /// `session` asks about the terminal on screen; a Space whose other tabs still run is otherwise running.
    func siloState(for space: SpaceRuntime, session: Bool = false) -> SiloTileState {
        let pasteWaiting = pasteApprovals.all.contains { !$0.quick && $0.spaceName == space.definition.name }
        let installWaiting = pendingInstall?.spaceID == space.id
        return SiloTileState.resolve(
            installed: space.resolution.isInstalled || space.id == SpaceBar.permanentID,
            installing: installingSpaceIDs.contains(space.id),
            tabs: space.tabs.count,
            open: space.hasTerminalGrid,
            waiting: pasteWaiting || installWaiting ? InterfaceLanguage.text("Approval") : nil,
            failure: installNotices[space.id] == nil ? nil : InterfaceLanguage.text("Install failed"),
            ended: session || !space.isRunning ? space.activePane.flatMap { space.ended[$0.id] } : nil)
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
    var pendingApprovalCount: Int {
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
        HStack(spacing: Gap.close) {
            GeometryReader { bank in
                let layout = SpaceKeyWidths(available: bank.size.width, count: spaces.count,
                                            minimum: SiloGrid.spaceCellWidth(compact: compact), gap: -1)
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(spacing: -LineWeight.rule) {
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
                        .padding(Gap.hair)
                    }
                    .padding(-Gap.hair)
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
            HStack(spacing: Gap.close) {
                VStack(alignment: .leading, spacing: compact ? LineWeight.rule : Gap.hair) {
                    HStack(spacing: Gap.tight) {
                        bracketIndex
                        Text(verbatim: space.definition.name.uppercased())
                            .font(SiloType.mono(compact ? .label : .text, selected ? .bold : .semibold))
                            .tracking(Tracking.caps)
                            .foregroundStyle(nameColor)
                            .lineLimit(1).minimumScaleFactor(0.88)
                        if let glyph = state.glyph {
                            CapsaGlyph(icon: glyph.icon, size: 10)
                                .foregroundStyle(stateColor)
                        }
                    }
                    HStack(spacing: Gap.tight) {
                        Text(verbatim: subline)
                            .font(SiloType.mono(.label, .medium))
                            .tracking(Tracking.caps)
                            .foregroundStyle(stateColor)
                            .lineLimit(1).minimumScaleFactor(0.88)
                        Spacer(minLength: 0)
                        if width < 226, let meter { reading(meter, inline: true) }
                    }
                }
                if width >= 226, let meter { reading(meter, inline: false) }
            }
            .padding(.leading, width < 132 ? Gap.close : compact ? Gap.close : Gap.inside)
            .padding(.trailing, space.attention != nil ? DesignScale.silo.gaps.group : compact ? Gap.close : Gap.inside)
            .padding(.vertical, compact ? Gap.hair : Gap.tight)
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
                        colors.ground.opacity(Light.strong)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if state.isRunning {
                    Rectangle()
                        .fill(selected ? colors.barBright : colors.rule.opacity(Light.full))
                        .frame(height: 2)
                        .padding(.horizontal, Gap.tight)
                        .padding(.bottom, Gap.hair)
                        .accessibilityHidden(true)
                }
            }
            .siloOutline(borderColor, width: selected ? 1.25 : 1, form: state.outline)
            .siloFocusRing(focused, outset: 1)
        }
        .accessibilityLabel(InterfaceLanguage.format("%@ Space", space.definition.name))
        .accessibilityValue(state.needsAttention ? "\(state.line), \(spaceStatusLabel(space, meter))"
                            : spaceStatusLabel(space, meter))
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var bracketIndex: some View {
        Text(verbatim: "[\(index)]")
            .font(SiloType.mono(.label, .bold))
            .foregroundStyle(selected ? colors.ink : colors.dim)
            .padding(.horizontal, unavailable ? Gap.hair : 0)
            .overlay {
                if unavailable {
                    Rectangle().inset(by: 0.5).stroke(colors.rule.opacity(Light.strong), style: StrokeStyle(lineWidth: LineWeight.rule, dash: [1.5, 2]))
                }
            }
            .accessibilityHidden(true)
    }

    private var nameColor: Color {
        if state.isFailure { return colors.alert }
        if state.isWaiting { return colors.wait }
        if unavailable { return colors.dim }
        return selected ? colors.ink : colors.ink.opacity(Light.full)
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
        return selected ? colors.ink.opacity(Light.full) : colors.rule.opacity(unavailable ? Light.half : Light.strong)
    }

    private var subline: String {
        switch state {
        case .waiting(let reason): return reason.uppercased()
        case .failed(let reason): return reason.uppercased()
        case .installing: return InterfaceLanguage.text("Installing").uppercased()
        case .unavailable: return InterfaceLanguage.text("Not installed").uppercased()
        case .starting: return InterfaceLanguage.text("Starting").uppercased()
        case .idle: return InterfaceLanguage.text("Idle").uppercased()
        case .ended(let outcome): return InterfaceLanguage.text(outcome.word).uppercased()
        case .running(let tabs): return tabs > 1 ? InterfaceLanguage.format("%@ tabs", String(tabs)).uppercased() : InterfaceLanguage.text("Running").uppercased()
        }
    }

    private func reading(_ meter: SpaceMeterReading, inline: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: inline ? Gap.tight : Gap.close) {
            Text(verbatim: meter.stale ? InterfaceLanguage.text("Stale").uppercased() : meter.windowTag)
                .font(SiloType.mono(inline ? .label : .label, .medium))
                .foregroundStyle(colors.dim)
            if !meter.stale {
                Text(verbatim: meter.percentText)
                    .font(SiloType.mono(inline ? .label : .title, .bold))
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
            HStack(spacing: Gap.close) {
                Text(verbatim: "[+]")
                    .font(SiloType.mono(.label, .bold))
                    .foregroundStyle(hovered || focused ? colors.select : colors.ink)
                Text(verbatim: more > 0 ? InterfaceLanguage.text("Explore").uppercased() : InterfaceLanguage.text("Explore Agents").uppercased())
                    .font(SiloType.mono(.label, .bold))
                    .foregroundStyle(colors.ink)
                if more > 0 {
                    WorkspaceRule(.quiet, vertical: true).frame(height: 14)
                    Text(verbatim: InterfaceLanguage.format("%@ more", String(more)).uppercased())
                        .font(SiloType.mono(.label, .medium))
                        .foregroundStyle(colors.dim)
                }
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, compact ? Gap.inside : DesignScale.silo.gaps.group)
            .frame(maxHeight: .infinity)
            .background(pressed ? colors.selectFill : hovered ? colors.panel : colors.ground.opacity(Light.half))
            .siloOutline(hovered ? colors.ink : colors.rule.opacity(Light.full), width: 1, form: .dashed)
            .siloFocusRing(focused, outset: 1)
        }
        .help(InterfaceLanguage.text("Explore agents: add agents to the bar or install their CLIs"))
        .accessibilityLabel(InterfaceLanguage.text("Explore agents"))
        .accessibilityValue(more > 0 ? "\(more) more available" : "All agents are in the bar")
    }
}
