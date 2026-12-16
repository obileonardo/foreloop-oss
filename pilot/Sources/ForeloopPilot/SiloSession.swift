import ForeloopCore
import GhosttyTerminal
import SwiftUI

/// Where the active session's terminal runs, and the branch there, read the way the session bar reads them.
struct SiloSessionPlace: Equatable {
    let current: String
    let launch: String

    @MainActor init(space: SpaceRuntime, projectPath: String) {
        let launch = space.sessionDirectory ?? projectPath
        if let path = space.reportedDirectory, path.hasPrefix("/"),
           !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) {
            current = path
        } else {
            current = launch
        }
        self.launch = launch
    }

    var displayed: String { (current as NSString).abbreviatingWithTildeInPath }
}

// MARK: - Unified Space Header Block (D-058, D-066)

/// Unified top Space register inside One Silo's CRT glass: left square Space mark tile beside a crisp two-row
/// telemetry register (Row 1: Space, Git branch and session state; Row 2: active session path
/// plus actionable attention jump when an approval or failed Space needs focus). Eliminates duplicate global buttons
/// and duplicate quota readouts.
struct SiloHeaderBlock: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let branch: String?
    let place: SiloSessionPlace
    let compact: Bool
    @Environment(\.siloColors) private var colors

    var body: some View {
        let state = model.siloState(for: space, session: true)
        HStack(spacing: Gap.close) {
            Group {
                if browsing { SiloReturnTile(model: model) } else { markTile(state) }
            }
            .frame(width: SiloGrid.registerHeight(compact: compact))
            registerFields(state)
                .padding(.horizontal, Gap.inside)
                .padding(.vertical, compact ? Gap.tight : Gap.close)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(colors.panel.opacity(Light.full))
                .siloOutline(colors.rule.opacity(Light.full), width: 1)
            HeaderKeys(model: model).layoutPriority(1)
        }
    }

    private var browsing: Bool { model.page != nil }

    private func markTile(_ state: SiloTileState) -> some View {
        ZStack {
            colors.panel
            Canvas { context, size in
                var y: CGFloat = 3
                while y < size.height - 2 {
                    context.fill(Path(CGRect(x: 4, y: y, width: size.width - 8, height: 0.5)),
                                 with: .color(colors.rule.opacity(Light.soft)))
                    y += 3
                }
            }
            .accessibilityHidden(true)
            SpaceMark(spaceID: space.id, size: compact ? 22 : 25)
                .foregroundStyle(state.isFailure ? colors.alert : colors.ink)
                .shadow(color: (state.isFailure ? colors.alert : colors.halo).opacity(Light.mid), radius: 3)
            SiloCornerTicks(color: colors.rule.opacity(Light.half), length: 4.5)
                .padding(Gap.tight)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .siloOutline(state.isFailure ? colors.alert : colors.rule.opacity(Light.full), width: 1)
        .overlay(alignment: .topLeading) {
            if let key = model.spaceShortcut(for: space.id)?.label {
                Text(verbatim: key)
                    .font(SiloType.mono(.label, .bold))
                    .foregroundStyle(colors.ink)
                    .padding(.horizontal, Gap.tight)
                    .frame(height: 16)
                    .background(colors.bandFill)
                    .siloOutline(colors.rule.opacity(Light.strong), width: 0.75)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityHidden(true)
    }

    private func registerFields(_ state: SiloTileState) -> some View {
        let items = model.siloAttentionItems
        return VStack(alignment: .leading, spacing: 0) {
            // Row 1: the Space, its branch and what it is doing.
            HStack(alignment: .center, spacing: compact ? Gap.inside : DesignScale.silo.gaps.group) {
                field(InterfaceLanguage.text("Space"), space.definition.name, prominent: true)
                    .accessibilityAddTraits(.isHeader)
                    .layoutPriority(2)
                if let branch { field(InterfaceLanguage.text("Branch"), branch) }
                Spacer(minLength: Gap.close)
                stateChip(state)
            }

            Spacer(minLength: Gap.hair)
            WorkspaceRule(.quiet)
            Spacer(minLength: Gap.hair)

            // Row 2: Active session path, plus real actionable attention jump when a Space needs approval or failed.
            HStack(alignment: .center, spacing: Gap.inside) {
                Text(verbatim: InterfaceLanguage.text("Path").uppercased() + ":")
                    .font(SiloType.label(.label, .bold))
                    .tracking(Tracking.wide)
                    .foregroundStyle(colors.dim)
                    .fixedSize()
                Text(verbatim: place.displayed)
                    .font(SiloType.mono(.label, .medium))
                    .foregroundStyle(colors.ink.opacity(Light.full))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(place.current)
                Spacer(minLength: Gap.close)
                if let first = items.first {
                    SiloButton(action: { model.selectSpace(id: first.spaceID) }) { hovered, _, focused in
                        HStack(spacing: Gap.tight) {
                            CapsaGlyph(icon: first.waiting ? .clock : .alert, size: 10)
                            Text(verbatim: "\(first.name.uppercased()): \(first.reason.uppercased())")
                                .font(SiloType.mono(.label, .bold))
                                .tracking(Tracking.caps)
                                .lineLimit(1)
                        }
                        .foregroundStyle(first.waiting ? colors.wait : colors.alert)
                        .padding(.horizontal, Gap.close)
                        .frame(height: 20)
                        .background(hovered ? colors.selectFill : colors.ground.opacity(Light.strong))
                        .siloOutline(first.waiting ? colors.wait : colors.alert, width: 1)
                        .siloFocusRing(focused, outset: 1)
                    }
                    .accessibilityLabel("\(first.name): \(first.reason)")
                }
            }
        }
    }

    private func stateChip(_ state: SiloTileState) -> some View {
        HStack(spacing: Gap.tight) {
            Group {
                if state.isFailure { CapsaGlyph(icon: .alert, size: 12) }
                else if state == .ended(.finished) { CapsaGlyph(icon: .done, size: 12) }
                else if state.isWaiting { CapsaGlyph(icon: .clock, size: 12) }
                else if state.isRunning { Rectangle().fill(colors.barBright).frame(width: 8, height: 8) }
                else { Rectangle().strokeBorder(colors.dim, lineWidth: LineWeight.rule).frame(width: 8, height: 8) }
            }
            .foregroundStyle(state.isFailure ? colors.alert : state.isWaiting ? colors.wait : colors.ink)
            .accessibilityHidden(true)
            Text(verbatim: InterfaceLanguage.text(state.word).uppercased())
                .font(SiloType.mono(.label, .bold))
                .tracking(Tracking.caps)
                .foregroundStyle(state.isFailure ? colors.alert : state.isWaiting ? colors.wait : colors.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, Gap.close)
        .frame(height: 22)
        .background(state.isRunning ? colors.bandFill : colors.ground.opacity(Light.strong))
        .siloOutline(state.isFailure ? colors.alert : state.isRunning ? colors.rule.opacity(Light.full) : colors.rule.opacity(Light.half),
                     width: 1, form: state.outline)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(InterfaceLanguage.text("Session state"))
        .accessibilityValue(InterfaceLanguage.text(state.word))
    }

    private func field(_ key: String, _ value: String, prominent: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Gap.tight) {
            Text(verbatim: key.uppercased() + ":")
                .font(SiloType.label(.label, .bold))
                .tracking(Tracking.wide)
                .foregroundStyle(colors.dim)
                .fixedSize()
            Text(verbatim: prominent ? value.uppercased() : value)
                .font(prominent ? SiloType.mono(.label, .bold) : SiloType.mono(.label, .medium))
                .tracking(prominent ? Tracking.caps : 0)
                .foregroundStyle(colors.ink)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(key)
        .accessibilityValue(value)
    }
}

/// Solid lit capacity bar (drive CRT Love): filled phosphor bar with standby hatch when nothing is measured yet.
/// Over a page, the Space's tile turns into the key back to it.
struct SiloReturnTile: View {
    @ObservedObject var model: PilotModel
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        Button { model.workspaceSheet = nil } label: {
            VStack(spacing: Gap.tight) {
                CapsaGlyph(icon: .chevronRight, size: style.glyphs.header).scaleEffect(x: -1)
                Text(verbatim: InterfaceLanguage.text("Terminal")).tracking(0).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, Gap.tight)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(SiloTileStyle())
        .workspaceHelp("Back to the terminal", shortcut: "esc")
        .accessibilityLabel(InterfaceLanguage.text("Terminal"))
        .accessibilityIdentifier("workspace.terminal")
    }
}

private struct SiloTileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { TileBody(configuration: configuration) }

    private struct TileBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.workspaceStyle) private var style
        @Environment(\.isFocused) private var focused
        @State private var hovered = false

        var body: some View {
            let state = ControlState(hovered: hovered, pressed: configuration.isPressed, focused: focused)
            configuration.label
                .font(style.controlFont(.small)).textCase(.uppercase)
                .foregroundStyle(style.controlInk(.secondary, state))
                .background { ControlFace(role: .secondary, state: state) }
                .contentShape(Rectangle())
                .controlFocusRing(focused)
                .onHover { hovered = $0 }
                .focusEffectDisabled()
        }
    }
}

// MARK: - Instruments Column (D-058: Reset Countdown + 20-Rung Quota Ladders + Segmented Context Ring)

struct SiloInstruments: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let compact: Bool
    @Environment(\.siloColors) private var colors

    var body: some View {
        let tickInterval: TimeInterval = hasSubDayReset ? 1 : 30
        VStack(spacing: 0) {
            instrumentsTitleBand
            TimelineView(.periodic(from: .now, by: tickInterval)) { timeline in
                VStack(alignment: .leading, spacing: compact ? Gap.close : Gap.inside) {
                    if model.activeUsage == nil, model.activeMemory == nil, model.activeContext == nil {
                        WorkspaceEmpty(icon: .activity, title: model.usageRefreshFailed ? "Refresh failed" : "No reading yet",
                                       message: (compact ? model.meterAbsenceShort : model.meterAbsenceNote) ?? "Plan and context show here after the next answer.") { EmptyView() }
                            .padding(Gap.close)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(colors.ground)
                            .siloOutline(colors.rule, width: 1, form: .dashed)
                    } else {
                        countdownSection(at: timeline.date)
                        ladderAndRingSection
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        telemetryFoot(at: timeline.date)
                    }
                }
                .padding(Gap.close)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(colors.panel.opacity(Light.full))
        .siloOutline(colors.rule, width: 1)
    }

    private var hasSubDayReset: Bool {
        guard let reset = primaryResetDate else { return false }
        return reset.timeIntervalSinceNow > 0 && reset.timeIntervalSinceNow < 86_400
    }

    private var primaryResetDate: Date? {
        model.activeUsage?.reset ?? model.activeUsage?.secondary?.reset
    }

    private var instrumentsTitleBand: some View {
        HStack(spacing: compact ? Gap.tight : Gap.close) {
            Text(verbatim: InterfaceLanguage.text("Instruments").uppercased())
                .font(SiloType.label(.label, .bold))
                .tracking(compact ? Tracking.caps : Tracking.wide)
                .foregroundStyle(colors.ink)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Gap.hair)
            if model.isRefreshingUsage {
                WorkspaceProgress().accessibilityLabel(InterfaceLanguage.text("Refreshing usage"))
            } else if model.activeSpaceReadsUsage {
                WorkspaceIconButton(icon: .refresh, label: "Refresh usage", size: .small, action: model.refreshUsage)
                    .disabled(!model.canRefreshUsage)
            } else if model.activeMemory != nil {
                Text(verbatim: InterfaceLanguage.text("Live").uppercased())
                    .font(SiloType.mono(.label, .bold))
                    .tracking(compact ? Tracking.caps : Tracking.caps)
                    .foregroundStyle(colors.barBright)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, Gap.close)
        .frame(height: SiloGrid.terminalBandHeight)
        .background { SiloHeaderBandFill() }
    }

    /// Top module: Reset countdown (`r2-silo-meters-show-countdown`, mint & sage only) or Mac memory readout in Shell.
    @ViewBuilder
    private func countdownSection(at date: Date) -> some View {
        if let usage = model.activeUsage, let reset = usage.reset ?? usage.secondary?.reset {
            let windowMinutes = usage.reset != nil ? usage.windowMinutes : usage.secondary?.windowMinutes
            let countdown = SiloCountdown.remaining(until: reset, from: date)
            let window = InterfaceLanguage.format("%@ reset", InterfaceLanguage.text(SiloGrid.windowName(minutes: windowMinutes)))
            SiloCountdownBox(
                heading: window.uppercased(),
                shortHeading: InterfaceLanguage.format("%@ reset", usageWindowShortTag(windowMinutes)).uppercased(),
                primaryLabel: InterfaceLanguage.text(countdown.primaryLabel),
                primaryValue: countdown.primaryValue,
                secondaryLabel: InterfaceLanguage.text(countdown.secondaryLabel),
                secondaryValue: countdown.secondaryValue,
                tertiaryLabel: InterfaceLanguage.text(countdown.tertiaryLabel),
                tertiaryValue: countdown.tertiaryValue,
                alert: false,
                compact: compact
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(window)
            .accessibilityValue(siloResetText(reset, at: date))
        } else if let memory = model.activeMemory {
            SiloCountdownBox(
                heading: InterfaceLanguage.text("Memory").uppercased() + " / GB",
                primaryLabel: InterfaceLanguage.text("Used").uppercased(),
                primaryValue: memory.usedGigabytesText,
                secondaryLabel: InterfaceLanguage.text("Total").uppercased(),
                secondaryValue: memory.totalGigabytesText,
                alert: memory.pressure == .critical,
                compact: compact
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(InterfaceLanguage.text("Memory"))
            .accessibilityValue(memory.spoken)
        }
    }

    /// Middle module: 20-rung vertical quota ladder(s) beside the segmented context/memory ring gauge
    /// (`r2-silo-meters-show-ladder-ring`, mint & sage phosphor with restrained upper threshold cap).
    private var ladderAndRingSection: some View {
        let ladders = activeLadders
        let ring = activeRingReading
        let threshold = model.usageWarningPercent ?? 80
        let layout = compact || ring.percent == nil ? AnyLayout(VStackLayout(spacing: Gap.close)) : AnyLayout(HStackLayout(spacing: Gap.close))
        return layout {
            if !ladders.isEmpty {
                HStack(spacing: Gap.inside) {
                    ForEach(ladders) { item in
                        SiloQuotaLadder(label: item.label, percent: item.percent, alert: item.alert,
                                        thresholdPercent: threshold, compact: compact, wide: ring.percent == nil)
                    }
                }
                .frame(height: compact && ring.percent != nil ? 112 : nil)
            }
            if ring.percent == nil {
                // Nothing to draw a ring from, so the ladders take its room and the register keeps one line for it.
                WorkspaceRule(.quiet)
                HStack(spacing: Gap.tight) {
                    Text(verbatim: ring.title.uppercased()).font(SiloType.label(.label, .bold)).foregroundStyle(colors.dim).lineLimit(1)
                    Spacer(minLength: Gap.tight)
                    Text(verbatim: "--").font(SiloType.mono(.label, .bold)).foregroundStyle(colors.dim)
                }
                .help(InterfaceLanguage.text("Context shows here after the next answer."))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(ring.title)
                .accessibilityValue(InterfaceLanguage.text("No reading yet"))
            } else {
                SiloContextRing(title: ring.title, percent: ring.percent,
                                alert: ring.alert, compact: compact)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(Gap.close)
        .background(colors.ground.opacity(Light.half))
        .siloOutline(colors.rule.opacity(Light.strong), width: 1)
    }

    private struct LadderReading: Identifiable {
        let id: String
        let label: String
        let percent: Double?
        let alert: Bool
    }

    private var activeLadders: [LadderReading] {
        if model.activeMemory != nil { return [] }
        if let usage = model.activeUsage {
            let warn1 = model.usageWarningPercent.map { usage.quotaPercent >= Double($0) } ?? false
            var list = [LadderReading(id: "primary", label: usageWindowShortTag(usage.windowMinutes),
                                      percent: usage.quotaPercent, alert: warn1)]
            if let secondary = usage.secondary {
                let warn2 = model.usageWarningPercent.map { secondary.quotaPercent >= Double($0) } ?? false
                list.append(LadderReading(id: "secondary", label: usageWindowShortTag(secondary.windowMinutes),
                                          percent: secondary.quotaPercent, alert: warn2))
            }
            return list
        }
        return []
    }

    private var activeRingReading: (title: String, percent: Double?, alert: Bool) {
        if let context = model.activeContext {
            return (InterfaceLanguage.text("Context"), context.usedPercent, model.contextNearLimit)
        }
        if let memory = model.activeMemory {
            return (InterfaceLanguage.text("Memory"), memory.usedPercent, memory.pressure == .critical)
        }
        return (InterfaceLanguage.text("Context"), nil, false)
    }

    private func resetLine(_ label: String, _ time: String) -> some View {
        HStack(spacing: Gap.tight) {
            Text(verbatim: label).font(SiloType.label(.label, .bold)).tracking(compact ? 0 : Tracking.wide).foregroundStyle(colors.dim)
            Spacer(minLength: Gap.tight)
            Text(verbatim: time).font(SiloType.mono(.label, .semibold)).foregroundStyle(colors.ink)
        }
        .lineLimit(1).fixedSize(horizontal: false, vertical: true)
    }

    private func telemetryFoot(at date: Date) -> some View {
        VStack(alignment: .leading, spacing: Gap.tight) {
            if let usage = model.activeUsage, let secondary = usage.secondary, let reset = secondary.reset {
                // A long word for "resets" gives way before the time does.
                let window = usageWindowShortTag(secondary.windowMinutes)
                ViewThatFits(in: .horizontal) {
                    resetLine(window + " " + InterfaceLanguage.text("Resets").uppercased(), siloResetText(reset, at: date).uppercased())
                    resetLine(window, siloResetText(reset, at: date).uppercased())
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(window + " " + InterfaceLanguage.text("Resets"))
                .accessibilityValue(siloResetText(reset, at: date))
            } else if model.activeUsage == nil && model.activeMemory == nil {
                Text(verbatim: model.meterAbsenceShort ?? (model.usageRefreshFailed ? InterfaceLanguage.text("Refresh unavailable") : InterfaceLanguage.text("No usage sample")))
                    .font(SiloType.mono(.label))
                    .foregroundStyle(colors.dim)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(model.meterAbsenceNote ?? "")
            }

            WorkspaceRule(.quiet)

            HStack(alignment: .firstTextBaseline, spacing: Gap.tight) {
                Text(verbatim: model.activeMemory != nil ? InterfaceLanguage.text("Source").uppercased() : InterfaceLanguage.text("Synced").uppercased())
                    .font(SiloType.label(.label, .bold))
                    .tracking(Tracking.wide)
                    .foregroundStyle(colors.dim)
                Spacer(minLength: Gap.tight)
                Text(verbatim: model.activeMemory != nil
                     ? InterfaceLanguage.text("This Mac").uppercased()
                     : sampleAge(model.activeUsage, context: model.activeContext, at: date, missing: InterfaceLanguage.text("None").uppercased()).uppercased())
                    .font(SiloType.mono(.label, .semibold))
                    .foregroundStyle(colors.ink)
                    .lineLimit(1).minimumScaleFactor(0.88)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// Countdown module after `r2-silo-meters-show-countdown`, translated to mint and sage with 0 pt square boxes (D-036, D-058):
/// one primary lit filled box flanked by two smaller outlined boxes inside a single 1 px frame.
private struct SiloCountdownBox: View {
    let heading: String
    /// Used where the full heading would be cut.
    var shortHeading: String? = nil
    let primaryLabel: String
    let primaryValue: String
    let secondaryLabel: String
    let secondaryValue: String
    var tertiaryLabel: String? = nil
    var tertiaryValue: String? = nil
    let alert: Bool
    let compact: Bool
    @Environment(\.siloColors) private var colors

    var body: some View {
        VStack(alignment: .leading, spacing: Gap.close) {
            HStack(spacing: Gap.tight) {
                ViewThatFits(in: .horizontal) {
                    Text(verbatim: heading).fixedSize()
                    Text(verbatim: shortHeading ?? heading).lineLimit(1)
                }
                .font(SiloType.label(.label, .bold))
                .tracking(Tracking.wide)
                .foregroundStyle(alert ? colors.alert : colors.dim)
                Spacer(minLength: 0)
            }
            HStack(spacing: Gap.tight) {
                box(primaryLabel, primaryValue, lit: true)
                box(secondaryLabel, secondaryValue)
                if let tertiaryLabel, let tertiaryValue { box(tertiaryLabel, tertiaryValue) }
            }
        }
        .padding(Gap.close)
        .background(colors.ground.opacity(Light.strong))
        .siloOutline(alert ? colors.alert : colors.rule.opacity(Light.full), width: 1)
        .transaction { $0.animation = nil }
    }

    /// One size for every unit; the largest unit is the lit one.
    private func box(_ label: String, _ value: String, lit: Bool = false) -> some View {
        VStack(spacing: Gap.hair) {
            Text(verbatim: label)
                .font(SiloType.label(.label, .bold)).tracking(Tracking.caps)
                .foregroundStyle(colors.dim).lineLimit(1)
            Text(verbatim: value)
                .font(SiloType.clock(compact ? .title : .heading, .semibold)).monospacedDigit()
                .foregroundStyle(lit ? colors.ground : colors.ink)
                .lineLimit(1).minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
                .frame(height: Height.control)
                .background { if lit { if alert { colors.alert } else { SiloPlateFill() } } else { colors.ground } }
                .siloOutline(lit ? (alert ? colors.alert : colors.plate) : colors.rule, width: 1)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Vertical 20-rung quota ladder (`r2-silo-meters-show-ladder-ring`, D-066): lit from the bottom up in Silo's
/// phosphor mint-emerald, with only the rungs above the warning threshold shifting to muted phosphor rose-crimson
/// so high usage reads immediately without turning an entire column into harsh neon red.
private struct SiloQuotaLadder: View {
    let label: String
    let percent: Double?
    let alert: Bool
    var thresholdPercent: Int = 80
    let compact: Bool
    /// With no ring beside them the ladders share the module's whole width.
    var wide = false
    @Environment(\.siloColors) private var colors

    var body: some View {
        let lit = percent.map { SiloGrid.litCells(percent: $0, cells: 20) } ?? 0
        let thresholdRung = min(19, max(1, Int((Double(thresholdPercent) / 100.0 * 20.0).rounded(.down))))
        let valueText = percent.map { "\($0.formatted(.number.precision(.fractionLength(0))))%" } ?? "--"
        VStack(spacing: Gap.tight) {
            Text(verbatim: label)
                .font(SiloType.label(.label, .bold))
                .tracking(Tracking.wide)
                .foregroundStyle(colors.dim)
                .lineLimit(1)

            GeometryReader { geometry in
                let rungs = 20
                let gap: CGFloat = compact ? 1 : 2
                let rungHeight = max(1, (geometry.size.height - CGFloat(rungs - 1) * gap) / CGFloat(rungs))
                VStack(spacing: gap) {
                    ForEach((0..<rungs).reversed(), id: \.self) { index in
                        let isLit = index < lit
                        let inHighZone = alert && index >= thresholdRung
                        let litColor: Color = inHighZone
                            ? colors.alert
                            : (index >= 12 ? colors.ink : colors.barBright)
                        Rectangle()
                            .fill(isLit ? litColor : colors.barTrack.opacity(Light.strong))
                            .overlay {
                                if !isLit {
                                    Rectangle().strokeBorder(colors.rule.opacity(Light.mid), lineWidth: LineWeight.fine)
                                }
                            }
                            .frame(height: rungHeight)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: wide ? nil : compact ? 18 : 22)
            .frame(maxWidth: wide ? .infinity : nil)
            .padding(Gap.hair)
            .background(colors.ground)
            .siloOutline(colors.rule.opacity(Light.strong), width: 1)

            Text(verbatim: valueText)
                .font(SiloType.mono(.label, .bold))
                .foregroundStyle(alert ? colors.alert : percent == nil ? colors.dim : colors.ink)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(InterfaceLanguage.format("%@ ladder", label))
        .accessibilityValue(percent.map { InterfaceLanguage.format("%@ used", "\($0.formatted(.number.precision(.fractionLength(0))))%") } ?? InterfaceLanguage.text("No sample"))
    }
}

/// Segmented phosphor ring gauge with gap, crosshair centre and short leader line to an outlined readout tag
/// (`r2-silo-meters-show-ladder-ring`, mint and sage only).
private struct SiloContextRing: View {
    let title: String
    let percent: Double?
    let alert: Bool
    let compact: Bool
    @Environment(\.siloColors) private var colors

    var body: some View {
        let valueText = percent.map { "\($0.formatted(.number.precision(.fractionLength(0))))%" } ?? InterfaceLanguage.text("Not yet")
        VStack(spacing: Gap.close) {
            Canvas { context, size in
                let diameter = min(size.width, size.height) - 8
                guard diameter > 24 else { return }
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = diameter / 2
                let innerRadius = radius * 0.72

                // 24 segmented arcs spanning 300 degrees (leaving a clean 60-degree gap at bottom right).
                let segmentCount = 24
                let startDeg: Double = 120
                let sweepDeg: Double = 300
                let stepDeg = sweepDeg / Double(segmentCount)
                let gapDeg = 3.2
                let litCount = percent.map { SiloGrid.litCells(percent: $0, cells: segmentCount) } ?? 0

                for idx in 0..<segmentCount {
                    let a0 = Angle.degrees(startDeg + Double(idx) * stepDeg)
                    let a1 = Angle.degrees(startDeg + Double(idx + 1) * stepDeg - gapDeg)
                    var seg = Path()
                    seg.addArc(center: center, radius: radius, startAngle: a0, endAngle: a1, clockwise: false)
                    seg.addArc(center: center, radius: innerRadius, startAngle: a1, endAngle: a0, clockwise: true)
                    seg.closeSubpath()
                    let isLit = idx < litCount
                    let fillColor: Color = isLit ? (alert ? colors.alert : colors.ink) : colors.rule.opacity(Light.low)
                    context.fill(seg, with: .color(fillColor))
                }

                // Inner reference circle and crosshair centre.
                let guideR = innerRadius * 0.68
                context.stroke(
                    Path(ellipseIn: CGRect(x: center.x - guideR, y: center.y - guideR, width: guideR * 2, height: guideR * 2)),
                    with: .color(colors.rule.opacity(Light.mid)),
                    lineWidth: LineWeight.rule
                )
                var cross = Path()
                let arm = guideR * 0.55
                cross.move(to: CGPoint(x: center.x - arm, y: center.y))
                cross.addLine(to: CGPoint(x: center.x + arm, y: center.y))
                cross.move(to: CGPoint(x: center.x, y: center.y - arm))
                cross.addLine(to: CGPoint(x: center.x, y: center.y + arm))
                context.stroke(cross, with: .color(colors.rule.opacity(Light.strong)), lineWidth: LineWeight.rule)

                // Short leader ending in a small square node at top-right rim.
                let nodeAngle = -40.0 * Double.pi / 180.0
                let p0 = CGPoint(x: center.x + cos(nodeAngle) * (radius + 1), y: center.y + sin(nodeAngle) * (radius + 1))
                let p1 = CGPoint(x: min(size.width - 4, p0.x + 8), y: max(4, p0.y - 6))
                var leader = Path()
                leader.move(to: p0)
                leader.addLine(to: p1)
                context.stroke(leader, with: .color(colors.rule.opacity(Light.full)), lineWidth: LineWeight.rule)
                context.fill(Path(CGRect(x: p1.x - 1.5, y: p1.y - 1.5, width: 3, height: 3)),
                             with: .color(alert ? colors.alert : colors.ink))
            }
            .frame(minHeight: compact ? 64 : 92, maxHeight: compact ? 92 : 126)
            .accessibilityHidden(true)

            // What it measures over what it reads, each on its own line so neither is ever cut.
            VStack(spacing: 0) {
                Text(verbatim: title.uppercased())
                    .font(SiloType.label(.label, .bold))
                    .foregroundStyle(colors.dim)
                    .minimumScaleFactor(0.75)
                Text(verbatim: valueText)
                    .font(SiloType.clock(.title, .semibold)).monospacedDigit()
                    .foregroundStyle(alert ? colors.alert : colors.ink)
            }
            .lineLimit(1)
            .padding(.vertical, Gap.tight)
            .frame(maxWidth: .infinity)
            .background(colors.ground)
            .siloOutline(alert ? colors.alert : colors.rule, width: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(percent.map { InterfaceLanguage.format("%@ used", "\($0.formatted(.number.precision(.fractionLength(0))))%") } ?? InterfaceLanguage.text("Not reported"))
    }
}

/// Shared reset formatter across One Silo.
func siloResetText(_ reset: Date, at date: Date) -> String {
    let seconds = reset.timeIntervalSince(date)
    guard seconds > 0 else { return "now" }
    if seconds < 86_400 {
        let minutes = Int(seconds / 60)
        return minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m"
    }
    return reset.formatted(.dateTime.weekday(.abbreviated).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
}

/// The terminal's grid as columns by rows, once it has measured it.
struct SiloGridValue: View {
    @ObservedObject var terminal: TerminalViewState
    let font: Font

    var body: some View {
        if let grid = terminal.surfaceSize {
            Text(verbatim: "\(grid.columns) × \(grid.rows)")
                .font(font)
                .lineLimit(1)
                .fixedSize()
                .accessibilityLabel(InterfaceLanguage.format("%@ columns by %@ rows", String(grid.columns), String(grid.rows)))
        }
    }
}

// MARK: - Framed Terminal Pane (D-058: lit centred title band over 1 px frame + key-cell tabs + sparse row gutter)

struct SiloTerminalPane: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle
    var compact = false
    @Environment(\.siloColors) private var colors

    var body: some View {
        let gutter = SiloGrid.rowGutterWidth(compact: compact)
        VStack(spacing: 0) {
            if model.spacePair == nil || model.showSpaceOverview {
                terminalTitleBand
                TerminalTabStrip(model: model, space: space)
            }
            HStack(spacing: 0) {
                if gutter > 0 {
                    SiloRowGutter(terminal: space.terminalState,
                                  padding: CGFloat(style.look.padding))
                        .padding(.vertical, Gap.hair)
                        .frame(width: gutter)
                    WorkspaceRule(.quiet, vertical: true)
                }
                TerminalSlot()
                    .padding(.vertical, Gap.hair)
                WorkspaceRule(.quiet, vertical: true)
                if let terminal = space.terminalState {
                    SiloScrollRail(terminal: terminal)
                } else {
                    Color.clear.frame(width: 14)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .siloOutline(colors.rule, width: 1)
    }

    /// Deep phosphor schematic title band: centred caps title over the 1 px terminal frame (`r2-silo-window-cryo-schematic`, D-066).
    private var terminalTitleBand: some View {
        ZStack {
            SiloHeaderBandFill()
            HStack(spacing: Gap.close) {
                Spacer(minLength: Gap.tight)
                if let terminal = space.terminalState {
                    SiloGridValue(terminal: terminal, font: SiloType.mono(.label, .semibold))
                        .foregroundStyle(colors.dim)
                }
            }
            .padding(.horizontal, Gap.inside)
            Text(verbatim: space.definition.name.uppercased() + " " + InterfaceLanguage.text("Terminal").uppercased())
                .font(SiloType.label(.label, .bold))
                .tracking(Tracking.wide)
                .foregroundStyle(colors.ink)
                .lineLimit(1)
                .accessibilityLabel(space.definition.name + " " + InterfaceLanguage.text("Terminal"))
                .accessibilityAddTraits(.isHeader)
        }
        .frame(height: SiloGrid.terminalBandHeight)
    }
}

/// The Silo diamond-dotted scroll rail beside the terminal with a crisp centred thumb.
struct SiloScrollRail: View {
    @ObservedObject var terminal: TerminalViewState
    @Environment(\.siloColors) private var colors

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            ZStack(alignment: .top) {
                SiloDiamondRail(color: colors.rule.opacity(Light.half), brightColor: colors.ink.opacity(Light.strong),
                                step: 7, showArrows: true)
                if let bar = terminal.scrollbar, bar.total > bar.len, bar.total > 0 {
                    let usable = max(0, height - 20)
                    let fraction = CGFloat(bar.len) / CGFloat(bar.total)
                    let thumb = min(usable, max(16, usable * fraction))
                    let travel = max(0, usable - thumb)
                    let position = CGFloat(bar.offset) / CGFloat(max(1, bar.total - bar.len))
                    Rectangle().fill(colors.plate.opacity(Light.full))
                        .frame(width: 3, height: thumb)
                        .offset(y: 10 + travel * min(1, max(0, position)))
                }
            }
            .frame(width: geometry.size.width, height: height, alignment: .top)
        }
        .frame(width: 14)
        .padding(.vertical, Gap.tight)
        .accessibilityHidden(true)
    }
}

// MARK: - Three-Cell Deep Phosphor Status Footer (D-058, D-066)

struct SiloFooters: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let branch: String?
    let place: SiloSessionPlace
    let instrumentsWidth: CGFloat
    let gap: CGFloat
    let compact: Bool
    var showsInstruments: Bool = true
    @Environment(\.siloColors) private var colors

    var body: some View {
        HStack(spacing: gap) {
            cell(prominent: false) {
                Text(verbatim: model.spaceSwitchHint.uppercased())
                    .foregroundStyle(colors.ink)
            }
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(InterfaceLanguage.text("Keys"))
            .accessibilityValue(model.spaceSwitchHint)

            cell(prominent: model.pendingApprovalCount > 0) {
                Text(verbatim: attention.uppercased())
                    .foregroundStyle(model.pendingApprovalCount > 0 ? colors.alert : colors.dim)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)

            if !showsInstruments { cell(prominent: false) {
                TimelineView(.periodic(from: .now, by: 30)) { timeline in
                    HStack(spacing: Gap.close) {
                        if let memory = model.activeMemory {
                            Text(verbatim: "RAM \(percent(memory.usedPercent))")
                                .foregroundStyle(colors.ink)
                            Spacer(minLength: Gap.tight)
                            Text(verbatim: InterfaceLanguage.text("Live").uppercased()).foregroundStyle(colors.barBright)
                        } else if let usage = model.activeUsage {
                            Text(verbatim: "\(SiloGrid.windowShortName(minutes: usage.windowMinutes)) \(percent(usage.quotaPercent))")
                                .foregroundStyle(colors.ink)
                            if !compact, let secondary = usage.secondary {
                                Text(verbatim: "\(SiloGrid.windowShortName(minutes: secondary.windowMinutes)) \(percent(secondary.quotaPercent))")
                                    .foregroundStyle(colors.dim)
                            }
                            Spacer(minLength: Gap.tight)
                            Text(verbatim: sampleAge(model.activeUsage, context: model.activeContext, at: timeline.date, missing: InterfaceLanguage.text("None").uppercased()).uppercased())
                                .foregroundStyle(colors.dim)
                        } else {
                            Text(verbatim: InterfaceLanguage.text("No usage").uppercased()).foregroundStyle(colors.dim)
                            Spacer(minLength: Gap.tight)
                            Text(verbatim: InterfaceLanguage.text("Idle").uppercased()).foregroundStyle(colors.dim)
                        }
                    }
                }
            }
            .frame(width: instrumentsWidth)
            .accessibilityElement(children: .combine) }
        }
        .frame(height: compact ? SiloGrid.compactFooterHeight : SiloGrid.footerHeight)
    }

    private func percent(_ value: Double) -> String { "\(value.formatted(.number.precision(.fractionLength(0))))%" }

    private var attention: String {
        let pending = model.pendingApprovalCount
        if pending == 0 { return InterfaceLanguage.text("Nothing waiting") }
        return "\(pending) \(pending == 1 ? "approval" : "approvals") waiting"
    }

    private func cell<Content: View>(prominent: Bool, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: Gap.close) { content() }
            .font(SiloType.mono(.label, .semibold))
            .tracking(Tracking.caps)
            .lineLimit(1)
            .padding(.horizontal, Gap.close)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(prominent ? colors.bandFill.opacity(Light.full) : colors.bandInactive.opacity(Light.full))
            .siloOutline(prominent ? colors.rule.opacity(Light.full) : colors.rule.opacity(Light.half), width: 1)
    }
}
