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
/// telemetry register (Row 1: Space, Git branch, CLI, session state badge and Tab counter; Row 2: active session path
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
        let state = model.siloState(for: space)
        HStack(spacing: 8) {
            markTile(state)
                .frame(width: SiloGrid.registerHeight(compact: compact))
            registerFields(state)
                .padding(.horizontal, compact ? 10 : 12)
                .padding(.vertical, compact ? 5 : 7)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(colors.panel.opacity(0.84))
                .siloOutline(colors.rule.opacity(0.85), width: 1)
        }
    }

    private func markTile(_ state: SiloTileState) -> some View {
        ZStack {
            colors.panel
            Canvas { context, size in
                var y: CGFloat = 3
                while y < size.height - 2 {
                    context.fill(Path(CGRect(x: 4, y: y, width: size.width - 8, height: 0.5)),
                                 with: .color(colors.rule.opacity(0.14)))
                    y += 3
                }
            }
            .accessibilityHidden(true)
            SpaceMark(spaceID: space.id, size: compact ? 22 : 25)
                .foregroundStyle(state.isFailure ? colors.alert : colors.ink)
                .shadow(color: (state.isFailure ? colors.alert : colors.halo).opacity(0.45), radius: 3)
            SiloCornerTicks(color: colors.rule.opacity(0.55), length: 4.5)
                .padding(3.5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .siloOutline(state.isFailure ? colors.alert : colors.rule.opacity(0.9), width: 1)
        .overlay(alignment: .topLeading) {
            if let key = model.spaceShortcut(for: space.id)?.label {
                Text(verbatim: key)
                    .font(SiloType.mono(8.5, .bold))
                    .foregroundStyle(colors.ink)
                    .padding(.horizontal, 4)
                    .frame(height: 16)
                    .background(colors.bandFill)
                    .siloOutline(colors.rule.opacity(0.75), width: 0.75)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityHidden(true)
    }

    private func registerFields(_ state: SiloTileState) -> some View {
        let tabIndex = space.tabs.firstIndex { $0.id == space.activeTabID }
        let items = model.siloAttentionItems
        return VStack(alignment: .leading, spacing: 0) {
            // Row 1: Space identity, branch, CLI, live state pill and tab index.
            HStack(alignment: .center, spacing: compact ? 10 : 18) {
                field(InterfaceLanguage.text("Space"), space.definition.name, prominent: true)
                    .accessibilityAddTraits(.isHeader)
                    .layoutPriority(2)
                if let branch { field(InterfaceLanguage.text("Branch"), branch) }
                if !compact { field("CLI", cli.uppercased()) }
                Spacer(minLength: 6)
                stateChip(state)
                if let tabIndex {
                    field(InterfaceLanguage.text("Tab"), "\(SiloGrid.twoDigits(tabIndex + 1))/\(SiloGrid.twoDigits(space.tabs.count))", prominent: true)
                        .accessibilityValue("\(tabIndex + 1) of \(space.tabs.count)")
                }
            }

            Spacer(minLength: 3)
            Rectangle().fill(colors.rule.opacity(0.28)).frame(height: 1).accessibilityHidden(true)
            Spacer(minLength: 3)

            // Row 2: Active session path, plus real actionable attention jump when a Space needs approval or failed.
            HStack(alignment: .center, spacing: 10) {
                Text(verbatim: InterfaceLanguage.text("Path").uppercased() + ":")
                    .font(SiloType.label(9.5, .bold))
                    .tracking(1.1)
                    .foregroundStyle(colors.dim)
                    .fixedSize()
                Text(verbatim: place.displayed)
                    .font(SiloType.mono(compact ? 10 : 10.5, .medium))
                    .foregroundStyle(colors.ink.opacity(0.9))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(place.current)
                Spacer(minLength: 8)
                if let first = items.first {
                    SiloButton(action: { model.selectSpace(id: first.spaceID) }) { hovered, _, focused in
                        HStack(spacing: 4) {
                            CapsaGlyph(icon: first.waiting ? .clock : .alert, size: 10)
                            Text(verbatim: "\(first.name.uppercased()): \(first.reason.uppercased())")
                                .font(SiloType.mono(9.5, .bold))
                                .tracking(0.5)
                                .lineLimit(1)
                        }
                        .foregroundStyle(first.waiting ? colors.wait : colors.alert)
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .background(hovered ? colors.selectFill : colors.ground.opacity(0.65))
                        .siloOutline(first.waiting ? colors.wait : colors.alert, width: 1)
                        .siloFocusRing(focused, outset: 1)
                    }
                    .accessibilityLabel("\(first.name): \(first.reason)")
                }
            }
        }
    }

    private func stateChip(_ state: SiloTileState) -> some View {
        HStack(spacing: 5) {
            Rectangle()
                .fill(state.isFailure ? colors.alert : state.isWaiting ? colors.wait : state.isRunning ? colors.barBright : colors.dim)
                .frame(width: 5, height: 5)
                .accessibilityHidden(true)
            Text(verbatim: InterfaceLanguage.text(state.word).uppercased())
                .font(SiloType.mono(9.5, .bold))
                .tracking(0.8)
                .foregroundStyle(state.isFailure ? colors.alert : state.isWaiting ? colors.wait : colors.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .frame(height: 22)
        .background(state.isRunning ? colors.bandFill : colors.ground.opacity(0.75))
        .siloOutline(state.isFailure ? colors.alert : state.isRunning ? colors.rule.opacity(0.85) : colors.rule.opacity(0.5),
                     width: 1, form: state.outline)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(InterfaceLanguage.text("Session state"))
        .accessibilityValue(InterfaceLanguage.text(state.word))
    }

    private var cli: String {
        guard let binary = space.resolution.binaryPath else { return InterfaceLanguage.text("Not installed") }
        return URL(fileURLWithPath: binary).lastPathComponent
    }

    private func field(_ key: String, _ value: String, prominent: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(verbatim: key.uppercased() + ":")
                .font(SiloType.label(9.5, .bold))
                .tracking(1)
                .foregroundStyle(colors.dim)
                .fixedSize()
            Text(verbatim: prominent ? value.uppercased() : value)
                .font(prominent ? SiloType.mono(compact ? 11 : 12, .bold) : SiloType.mono(compact ? 10.5 : 11.5, .medium))
                .tracking(prominent ? 0.5 : 0)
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
struct SiloCapacityTrack: View {
    let fraction: Double?
    let alert: Bool
    @Environment(\.siloColors) private var colors

    var body: some View {
        GeometryReader { geometry in
            let inner = CGRect(origin: .zero, size: geometry.size).insetBy(dx: 2, dy: 2)
            ZStack(alignment: .leading) {
                if let fraction {
                    Rectangle()
                        .fill(alert ? colors.alert : colors.barBright)
                        .frame(width: max(fraction > 0 ? 2 : 0, inner.width * min(1, max(0, fraction))),
                               height: max(0, inner.height))
                } else {
                    SiloHatch(pitch: 3.5, opacity: 0.34)
                }
            }
            .padding(2)
        }
        .background(colors.ground.opacity(0.88))
        .siloOutline(colors.rule.opacity(fraction == nil ? 0.6 : 0.95), width: 1)
        .accessibilityHidden(true)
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
                VStack(alignment: .leading, spacing: compact ? 8 : 10) {
                    countdownSection(at: timeline.date)
                    ladderAndRingSection
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    telemetryFoot(at: timeline.date)
                }
                .padding(compact ? 7 : 9)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(colors.panel.opacity(0.84))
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
        HStack(spacing: compact ? 4 : 6) {
            Text(verbatim: InterfaceLanguage.text("Instruments").uppercased())
                .font(SiloType.label(compact ? 9 : 10, .bold))
                .tracking(compact ? 0.5 : 1.5)
                .foregroundStyle(colors.ink)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 2)
            if model.isRefreshingUsage {
                Text(verbatim: InterfaceLanguage.text("Sync").uppercased())
                    .font(SiloType.mono(compact ? 8.5 : 9.5, .bold))
                    .foregroundStyle(colors.dim)
                    .accessibilityLabel("Refreshing usage")
            } else if model.activeSpaceReadsUsage {
                SiloButton(action: model.refreshUsage) { hovered, pressed, focused in
                    HStack(spacing: 4) {
                        CapsaGlyph(icon: .refresh, size: 9.5)
                        if !compact {
                            Text(verbatim: InterfaceLanguage.text("Sync").uppercased())
                                .font(SiloType.mono(9.5, .bold))
                                .tracking(0.6)
                        }
                    }
                    .foregroundStyle(pressed ? colors.ground : hovered ? colors.ink : colors.ink.opacity(0.88))
                    .padding(.horizontal, compact ? 5 : 6)
                    .frame(height: 20)
                    .background(pressed ? colors.plate : hovered ? colors.selectFill : colors.ground.opacity(0.55))
                    .siloOutline(hovered ? colors.ink : colors.rule.opacity(0.85), width: 1)
                    .overlay {
                        if focused {
                            Rectangle().inset(by: -2).strokeBorder(colors.focus, lineWidth: 1.25)
                        }
                    }
                }
                .disabled(!model.canRefreshUsage)
                .accessibilityLabel("Refresh usage")
                .help("Refresh usage")
            } else if model.activeMemory != nil {
                Text(verbatim: InterfaceLanguage.text("Live").uppercased())
                    .font(SiloType.mono(compact ? 8.5 : 9.5, .bold))
                    .tracking(compact ? 0.4 : 0.8)
                    .foregroundStyle(colors.barBright)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, compact ? 6 : 9)
        .frame(height: SiloGrid.terminalBandHeight)
        .background { SiloHeaderBandFill() }
    }

    /// Top module: Reset countdown (`r2-silo-meters-show-countdown`, mint & sage only) or Mac memory readout in Shell.
    @ViewBuilder
    private func countdownSection(at date: Date) -> some View {
        if let usage = model.activeUsage, let reset = usage.reset ?? usage.secondary?.reset {
            let windowMinutes = usage.reset != nil ? usage.windowMinutes : usage.secondary?.windowMinutes
            let countdown = SiloCountdown.remaining(until: reset, from: date)
            let label = "\(SiloGrid.windowName(minutes: windowMinutes).uppercased()) RESET"
            SiloCountdownBox(
                heading: label,
                primaryLabel: countdown.primaryLabel,
                primaryValue: countdown.primaryValue,
                secondaryLabel: countdown.secondaryLabel,
                secondaryValue: countdown.secondaryValue,
                tertiaryLabel: countdown.tertiaryLabel,
                tertiaryValue: countdown.tertiaryValue,
                alert: false,
                compact: compact
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(SiloGrid.windowName(minutes: windowMinutes)) reset")
            .accessibilityValue(siloResetText(reset, at: date))
        } else if let memory = model.activeMemory {
            let pressureText = (memory.pressure?.name ?? "N/R").prefix(3).uppercased()
            SiloCountdownBox(
                heading: "MAC MEMORY / GB",
                primaryLabel: InterfaceLanguage.text("Used").uppercased(),
                primaryValue: memory.usedGigabytesText,
                secondaryLabel: InterfaceLanguage.text("Total").uppercased(),
                secondaryValue: memory.totalGigabytesText,
                tertiaryLabel: "PRES",
                tertiaryValue: String(pressureText),
                alert: memory.pressure == .critical,
                compact: compact
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(InterfaceLanguage.text("Memory"))
            .accessibilityValue(memory.spoken)
        } else {
            SiloCountdownBox(
                heading: InterfaceLanguage.text("Reset timer").uppercased(),
                primaryLabel: InterfaceLanguage.text("HRS"),
                primaryValue: "--",
                secondaryLabel: InterfaceLanguage.text("MNS"),
                secondaryValue: "--",
                tertiaryLabel: InterfaceLanguage.text("SEC"),
                tertiaryValue: "--",
                alert: false,
                compact: compact,
                standby: true
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(InterfaceLanguage.text("Reset timer"))
            .accessibilityValue(InterfaceLanguage.text("No usage sample"))
        }
    }

    /// Middle module: 20-rung vertical quota ladder(s) beside the segmented context/memory ring gauge
    /// (`r2-silo-meters-show-ladder-ring`, mint & sage phosphor with restrained upper threshold cap).
    private var ladderAndRingSection: some View {
        let ladders = activeLadders
        let ring = activeRingReading
        let threshold = model.usageWarningPercent ?? 80
        let layout = compact ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            if !ladders.isEmpty {
                HStack(spacing: compact ? 8 : 6) {
                    ForEach(ladders) { item in
                        SiloQuotaLadder(label: item.label, percent: item.percent, alert: item.alert,
                                        thresholdPercent: threshold, compact: compact)
                    }
                }
                .frame(height: compact ? 112 : nil)
            }
            SiloContextRing(title: ring.title, percent: ring.percent, subtitle: ring.subtitle,
                            alert: ring.alert, compact: compact)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(compact ? 6 : 8)
        .background(colors.ground.opacity(0.62))
        .siloOutline(colors.rule.opacity(0.75), width: 1)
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
            var list = [LadderReading(id: "primary", label: SiloGrid.windowShortName(minutes: usage.windowMinutes),
                                      percent: usage.quotaPercent, alert: warn1)]
            if let secondary = usage.secondary {
                let warn2 = model.usageWarningPercent.map { secondary.quotaPercent >= Double($0) } ?? false
                list.append(LadderReading(id: "secondary", label: SiloGrid.windowShortName(minutes: secondary.windowMinutes),
                                          percent: secondary.quotaPercent, alert: warn2))
            }
            return list
        }
        return [LadderReading(id: "standby", label: "QTA", percent: nil, alert: false)]
    }

    private var activeRingReading: (title: String, percent: Double?, subtitle: String, alert: Bool) {
        if let context = model.activeContext {
            return ("CTX", context.usedPercent, "USED", model.contextNearLimit)
        }
        if let memory = model.activeMemory {
            return ("RAM", memory.usedPercent, memory.pressure?.name.uppercased() ?? "LIVE", memory.pressure == .critical)
        }
        return ("CTX", nil, "N/R", false)
    }

    private func telemetryFoot(at date: Date) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if let usage = model.activeUsage, let secondary = usage.secondary, let reset = secondary.reset {
                HStack(spacing: 4) {
                    Text(verbatim: "\(SiloGrid.windowShortName(minutes: secondary.windowMinutes)) RESET")
                        .font(SiloType.label(8.5, .bold))
                        .tracking(1.1)
                        .foregroundStyle(colors.dim)
                    Spacer(minLength: 4)
                    Text(verbatim: siloResetText(reset, at: date).uppercased())
                        .font(SiloType.mono(9.5, .semibold))
                        .foregroundStyle(colors.ink)
                        .lineLimit(1)
                }
            } else if model.activeUsage == nil && model.activeMemory == nil {
                Text(verbatim: model.meterAbsenceShort ?? (model.usageRefreshFailed ? InterfaceLanguage.text("Refresh unavailable") : InterfaceLanguage.text("No usage sample")))
                    .font(SiloType.mono(9.5))
                    .foregroundStyle(colors.dim)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(model.meterAbsenceNote ?? "")
            }

            Rectangle().fill(colors.rule.opacity(0.32)).frame(height: 1).accessibilityHidden(true)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(verbatim: model.activeMemory != nil ? InterfaceLanguage.text("Source").uppercased() : InterfaceLanguage.text("Synced").uppercased())
                    .font(SiloType.label(8.5, .bold))
                    .tracking(1.2)
                    .foregroundStyle(colors.dim)
                Spacer(minLength: 4)
                Text(verbatim: model.activeMemory != nil
                     ? "THIS MAC"
                     : sampleAge(model.activeUsage, context: model.activeContext, at: date, missing: InterfaceLanguage.text("None").uppercased()).uppercased())
                    .font(SiloType.mono(9.5, .semibold))
                    .foregroundStyle(colors.ink)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// Countdown module after `r2-silo-meters-show-countdown`, translated to mint and sage with 0 pt square boxes (D-036, D-058):
/// one primary lit filled box flanked by two smaller outlined boxes inside a single 1 px frame.
private struct SiloCountdownBox: View {
    let heading: String
    let primaryLabel: String
    let primaryValue: String
    let secondaryLabel: String
    let secondaryValue: String
    let tertiaryLabel: String
    let tertiaryValue: String
    let alert: Bool
    let compact: Bool
    var standby = false
    @Environment(\.siloColors) private var colors

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(verbatim: heading)
                    .font(SiloType.label(8.5, .bold))
                    .tracking(1.2)
                    .foregroundStyle(alert ? colors.alert : colors.dim)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            HStack(alignment: .bottom, spacing: compact ? 4 : 5) {
                // Primary big lit box
                VStack(spacing: 2) {
                    Text(verbatim: primaryLabel)
                        .font(SiloType.label(8, .bold))
                        .tracking(1.0)
                        .foregroundStyle(colors.dim)
                    Text(verbatim: primaryValue)
                        .font(SiloType.clock(compact ? 17 : 21, .bold))
                        .foregroundStyle(standby ? colors.dim : colors.ground)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity)
                        .frame(height: compact ? 28 : 34)
                        .background {
                            if standby {
                                colors.ground
                            } else if alert {
                                colors.alert
                            } else {
                                SiloPlateFill()
                            }
                        }
                        .siloOutline(standby ? colors.rule.opacity(0.6) : alert ? colors.alert : colors.plate, width: 1)
                }
                .frame(maxWidth: .infinity)

                // Two smaller outlined unit boxes
                smallUnitBox(label: secondaryLabel, value: secondaryValue)
                smallUnitBox(label: tertiaryLabel, value: tertiaryValue)
            }
        }
        .padding(compact ? 6 : 8)
        .background(colors.ground.opacity(0.68))
        .siloOutline(alert ? colors.alert : colors.rule.opacity(0.8), width: 1)
        .transaction { $0.animation = nil }
    }

    private func smallUnitBox(label: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(verbatim: label)
                .font(SiloType.label(8, .bold))
                .tracking(0.8)
                .foregroundStyle(colors.dim)
                .lineLimit(1)
            Text(verbatim: value)
                .font(SiloType.clock(compact ? 13 : 15, .semibold))
                .foregroundStyle(standby ? colors.dim : colors.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: compact ? 34 : 44, height: compact ? 22 : 26)
                .background(colors.ground)
                .siloOutline(colors.rule.opacity(standby ? 0.5 : 0.85), width: 1)
        }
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
    @Environment(\.siloColors) private var colors

    var body: some View {
        let lit = percent.map { SiloGrid.litCells(percent: $0, cells: 20) } ?? 0
        let thresholdRung = min(19, max(1, Int((Double(thresholdPercent) / 100.0 * 20.0).rounded(.down))))
        let valueText = percent.map { "\($0.formatted(.number.precision(.fractionLength(0))))%" } ?? "--"
        VStack(spacing: 4) {
            Text(verbatim: label)
                .font(SiloType.label(8.5, .bold))
                .tracking(1.0)
                .foregroundStyle(colors.dim)
                .lineLimit(1)

            GeometryReader { geometry in
                let rungs = 20
                let gap: CGFloat = 2
                let rungHeight = max(2, (geometry.size.height - CGFloat(rungs - 1) * gap) / CGFloat(rungs))
                VStack(spacing: gap) {
                    ForEach((0..<rungs).reversed(), id: \.self) { index in
                        let isLit = index < lit
                        let inHighZone = alert && index >= thresholdRung
                        let litColor: Color = inHighZone
                            ? colors.alert
                            : (index >= 12 ? colors.ink : colors.barBright)
                        Rectangle()
                            .fill(isLit ? litColor : colors.barTrack.opacity(0.65))
                            .overlay {
                                if !isLit {
                                    Rectangle().strokeBorder(colors.rule.opacity(0.32), lineWidth: 0.5)
                                }
                            }
                            .frame(height: rungHeight)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: compact ? 18 : 22)
            .padding(2)
            .background(colors.ground)
            .siloOutline(colors.rule.opacity(0.65), width: 1)

            Text(verbatim: valueText)
                .font(SiloType.mono(9, .bold))
                .foregroundStyle(alert ? colors.alert : percent == nil ? colors.dim : colors.ink)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) ladder")
        .accessibilityValue(percent.map { "\($0.formatted(.number.precision(.fractionLength(0))))% used" } ?? "No sample")
    }
}

/// Segmented phosphor ring gauge with gap, crosshair centre and short leader line to an outlined readout tag
/// (`r2-silo-meters-show-ladder-ring`, mint and sage only).
private struct SiloContextRing: View {
    let title: String
    let percent: Double?
    let subtitle: String
    let alert: Bool
    let compact: Bool
    @Environment(\.siloColors) private var colors

    var body: some View {
        let valueText = percent.map { "\($0.formatted(.number.precision(.fractionLength(0))))%" } ?? "--"
        VStack(spacing: 6) {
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
                    let fillColor: Color = isLit ? (alert ? colors.alert : colors.ink) : colors.rule.opacity(0.24)
                    context.fill(seg, with: .color(fillColor))
                }

                // Inner reference circle and crosshair centre.
                let guideR = innerRadius * 0.68
                context.stroke(
                    Path(ellipseIn: CGRect(x: center.x - guideR, y: center.y - guideR, width: guideR * 2, height: guideR * 2)),
                    with: .color(colors.rule.opacity(0.45)),
                    lineWidth: 0.75
                )
                var cross = Path()
                let arm = guideR * 0.55
                cross.move(to: CGPoint(x: center.x - arm, y: center.y))
                cross.addLine(to: CGPoint(x: center.x + arm, y: center.y))
                cross.move(to: CGPoint(x: center.x, y: center.y - arm))
                cross.addLine(to: CGPoint(x: center.x, y: center.y + arm))
                context.stroke(cross, with: .color(colors.rule.opacity(0.65)), lineWidth: 0.75)

                // Short leader ending in a small square node at top-right rim.
                let nodeAngle = -40.0 * Double.pi / 180.0
                let p0 = CGPoint(x: center.x + cos(nodeAngle) * (radius + 1), y: center.y + sin(nodeAngle) * (radius + 1))
                let p1 = CGPoint(x: min(size.width - 4, p0.x + 8), y: max(4, p0.y - 6))
                var leader = Path()
                leader.move(to: p0)
                leader.addLine(to: p1)
                context.stroke(leader, with: .color(colors.rule.opacity(0.85)), lineWidth: 0.9)
                context.fill(Path(CGRect(x: p1.x - 1.5, y: p1.y - 1.5, width: 3, height: 3)),
                             with: .color(alert ? colors.alert : colors.ink))
            }
            .frame(minHeight: compact ? 64 : 92, maxHeight: compact ? 92 : 126)
            .accessibilityHidden(true)

            // Outlined readout tag below ring
            HStack(spacing: 4) {
                Text(verbatim: title)
                    .font(SiloType.label(8.5, .bold))
                    .tracking(1.1)
                    .foregroundStyle(colors.dim)
                Text(verbatim: valueText)
                    .font(SiloType.mono(10.5, .bold))
                    .foregroundStyle(alert ? colors.alert : percent == nil ? colors.dim : colors.ink)
                if !compact {
                    Text(verbatim: subtitle)
                        .font(SiloType.mono(8.5, .medium))
                        .foregroundStyle(colors.dim)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 22)
            .background(colors.ground)
            .siloOutline(alert ? colors.alert : colors.rule.opacity(0.8), width: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title == "RAM" ? "Memory ring" : "Context ring")
        .accessibilityValue(percent.map { "\($0.formatted(.number.precision(.fractionLength(0))))% used" } ?? "Not reported")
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
                .accessibilityLabel("\(grid.columns) columns by \(grid.rows) rows")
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
                SiloTabHeaders(model: model, space: space)
            }
            HStack(spacing: 0) {
                if gutter > 0 {
                    SiloRowGutter(terminal: space.terminalState, digits: 4,
                                  padding: CGFloat(style.look.padding))
                        .padding(.vertical, 3)
                        .frame(width: gutter)
                    Rectangle().fill(colors.rule.opacity(0.28)).frame(width: 1).accessibilityHidden(true)
                }
                TerminalSlot()
                    .padding(.vertical, 3)
                Rectangle().fill(colors.rule.opacity(0.28)).frame(width: 1).accessibilityHidden(true)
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
            HStack(spacing: 8) {
                Text(verbatim: "+/--")
                    .font(SiloType.mono(9.5, .bold))
                    .foregroundStyle(colors.dim)
                    .accessibilityHidden(true)
                Spacer(minLength: 4)
                if let terminal = space.terminalState {
                    SiloGridValue(terminal: terminal, font: SiloType.mono(compact ? 10 : 10.5, .semibold))
                        .foregroundStyle(colors.dim)
                }
            }
            .padding(.horizontal, 10)
            Text(verbatim: space.definition.name.uppercased() + " " + InterfaceLanguage.text("Terminal").uppercased())
                .font(SiloType.label(10, .bold))
                .tracking(1.8)
                .foregroundStyle(colors.ink)
                .lineLimit(1)
                .accessibilityLabel("\(space.definition.name) terminal")
                .accessibilityAddTraits(.isHeader)
        }
        .frame(height: SiloGrid.terminalBandHeight)
    }
}

/// Key-cell terminal tabs anchored on a crisp 1 px rule below the terminal's lit title band.
struct SiloTabHeaders: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    @Environment(\.siloColors) private var colors

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Rectangle().fill(colors.rule.opacity(0.55)).frame(height: 1).accessibilityHidden(true)
            HStack(alignment: .center, spacing: 6) {
                if space.tabs.isEmpty {
                    HStack(spacing: 6) {
                        SiloPaneMark()
                        SiloCaps(InterfaceLanguage.text("No session"), font: SiloType.mono(11, .semibold), tracking: 0.9)
                            .foregroundStyle(colors.dim)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: SiloGrid.tabStripHeight, alignment: .leading)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal) {
                            HStack(alignment: .center, spacing: 5) {
                                ForEach(Array(space.tabs.enumerated()), id: \.element.id) { index, tab in
                                    SiloTabHeader(model: model, space: space, tab: tab, position: index + 1).id(tab.id)
                                }
                                SiloButton(action: { model.selectSpace(id: space.id); model.newTab() }) { hovered, _, focused in
                                    HStack(spacing: 4) {
                                        CapsaGlyph(icon: .plus, size: 12)
                                        if model.spacePair == nil {
                                            Text(verbatim: InterfaceLanguage.text("New Tab").uppercased()).font(SiloType.mono(11, .semibold)).tracking(0.8)
                                        }
                                    }
                                    .foregroundStyle(hovered || focused ? colors.ink : colors.dim)
                                    .padding(.horizontal, 8)
                                    .frame(height: SiloGrid.tabHeight)
                                    .background(hovered ? colors.panel : .clear)
                                    .siloOutline(hovered ? colors.ink : colors.rule.opacity(0.6), width: 1, form: .dashed)
                                    .siloFocusRing(focused, outset: 1)
                                }
                                .accessibilityLabel(InterfaceLanguage.text("New Tab"))
                                .help(Text(verbatim: "New Tab (\(model.shortcut(.newTab).label))"))
                            }
                            .padding(.horizontal, 6)
                            .frame(height: SiloGrid.tabStripHeight)
                        }
                        .scrollIndicators(.hidden)
                        .onChange(of: space.activeTabID, initial: true) { _, id in
                            if let id { proxy.scrollTo(id) }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: SiloGrid.tabStripHeight)
        .background(colors.ground.opacity(0.7))
    }
}

private struct SiloTabHeader: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let tab: TerminalTab
    let position: Int
    @Environment(\.siloColors) private var colors
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let selected = tab.id == space.activeTabID
        let folder = space.folderLabel(for: tab.selectedPaneID, among: space.tabs.map(\.selectedPaneID))
        HStack(spacing: 4) {
            SiloButton(action: { model.selectSpace(id: space.id); model.selectTab(tab.id) }) { hovered, _, focused in
                HStack(spacing: 6) {
                    Text(verbatim: "\(SiloGrid.twoDigits(position)) \(folder.uppercased())\(selected ? " >>" : "")")
                        .font(SiloType.mono(11, .semibold))
                        .tracking(0.5)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(selected ? colors.select : hovered || focused ? colors.ink : colors.dim)
                .padding(.leading, 8)
                .frame(height: SiloGrid.tabHeight)
                .siloFocusRing(focused, outset: 1)
            }
            .accessibilityLabel("\(folder) \(position)")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .tabPreview(tab, in: space, model: model)
            .draggable(tab.id.uuidString)
            SiloButton(action: { model.selectSpace(id: space.id); model.closeTab(tab.id) }) { hovered, _, focused in
                CapsaGlyph(icon: .close, size: 12)
                    .foregroundStyle(hovered || focused ? colors.ink : colors.dim)
                    .frame(width: 24, height: 24)
                    .siloFocusRing(focused, outset: 0)
            }
            .accessibilityLabel("Close tab \(position)")
            .help("Close tab \(position)")
        }
        .padding(.trailing, 3)
        .frame(width: model.spacePair == nil ? 196 : 137, height: SiloGrid.tabHeight)
        .background(selected ? colors.selectFill : colors.panel.opacity(0.5))
        .siloOutline(selected ? colors.select : contrast == .increased ? colors.rule : colors.rule.opacity(0.55),
                     width: selected ? 1.25 : 1)
        .dropDestination(for: String.self) { items, _ in
            guard let token = items.first, let source = UUID(uuidString: token) else { return false }
            return space.moveTab(source, to: tab.id)
        }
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
                SiloDiamondRail(color: colors.rule.opacity(0.55), brightColor: colors.ink.opacity(0.75),
                                step: 7, showArrows: true)
                if let bar = terminal.scrollbar, bar.total > bar.len, bar.total > 0 {
                    let usable = max(0, height - 20)
                    let fraction = CGFloat(bar.len) / CGFloat(bar.total)
                    let thumb = min(usable, max(16, usable * fraction))
                    let travel = max(0, usable - thumb)
                    let position = CGFloat(bar.offset) / CGFloat(max(1, bar.total - bar.len))
                    Rectangle().fill(colors.plate.opacity(0.9))
                        .frame(width: 3, height: thumb)
                        .offset(y: 10 + travel * min(1, max(0, position)))
                }
            }
            .frame(width: geometry.size.width, height: height, alignment: .top)
        }
        .frame(width: 14)
        .padding(.vertical, 4)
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
                Text(verbatim: model.spaceSwitchKeys + " " + InterfaceLanguage.text("Space").uppercased())
                    .foregroundStyle(colors.ink.opacity(0.9))
                if !compact {
                    Spacer(minLength: 4)
                    Text(verbatim: model.shortcut(.newTab).label + " " + InterfaceLanguage.text("Tab").uppercased())
                        .foregroundStyle(colors.dim)
                }
            }
            .frame(width: compact ? 136 : 190)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(InterfaceLanguage.text("Keys"))
            .accessibilityValue("\(model.spaceSwitchKeys) switches Space, \(model.shortcut(.newTab).label) opens a tab")

            cell(prominent: true) {
                Text(verbatim: projectName.uppercased())
                    .foregroundStyle(colors.ink)
                if let branch {
                    separator
                    Text(verbatim: branch)
                        .foregroundStyle(colors.dim)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                Text(verbatim: attention.uppercased())
                    .foregroundStyle(model.siloPendingApprovalCount > 0 ? colors.alert : colors.dim)
                    .fixedSize()
            }
            .accessibilityElement(children: .combine)

            cell(prominent: false) {
                TimelineView(.periodic(from: .now, by: 30)) { timeline in
                    HStack(spacing: 6) {
                        if showsInstruments {
                            Text(verbatim: model.activeMemory != nil ? InterfaceLanguage.text("Mac memory").uppercased() : "CLI: \(cli.uppercased())")
                                .foregroundStyle(colors.dim)
                            Spacer(minLength: 4)
                            Text(verbatim: model.activeMemory != nil ? InterfaceLanguage.text("Live").uppercased()
                                 : model.activeUsage.map { $0.isStale(at: timeline.date) ? InterfaceLanguage.text("Stale").uppercased() : InterfaceLanguage.text("Live").uppercased() } ?? InterfaceLanguage.text("Idle").uppercased())
                                .foregroundStyle(colors.ink.opacity(0.9))
                                .fixedSize()
                        } else if let memory = model.activeMemory {
                            Text(verbatim: "RAM \(percent(memory.usedPercent))")
                                .foregroundStyle(colors.ink)
                            Spacer(minLength: 4)
                            Text(verbatim: InterfaceLanguage.text("Live").uppercased()).foregroundStyle(colors.barBright)
                        } else if let usage = model.activeUsage {
                            Text(verbatim: "\(SiloGrid.windowShortName(minutes: usage.windowMinutes)) \(percent(usage.quotaPercent))")
                                .foregroundStyle(colors.ink)
                            if !compact, let secondary = usage.secondary {
                                Text(verbatim: "\(SiloGrid.windowShortName(minutes: secondary.windowMinutes)) \(percent(secondary.quotaPercent))")
                                    .foregroundStyle(colors.dim)
                            }
                            Spacer(minLength: 4)
                            Text(verbatim: sampleAge(model.activeUsage, context: model.activeContext, at: timeline.date, missing: InterfaceLanguage.text("None").uppercased()).uppercased())
                                .foregroundStyle(colors.dim)
                        } else {
                            Text(verbatim: InterfaceLanguage.text("No usage").uppercased()).foregroundStyle(colors.dim)
                            Spacer(minLength: 4)
                            Text(verbatim: InterfaceLanguage.text("Idle").uppercased()).foregroundStyle(colors.dim)
                        }
                    }
                }
            }
            .frame(width: instrumentsWidth)
            .accessibilityElement(children: .combine)
        }
        .frame(height: compact ? SiloGrid.compactFooterHeight : SiloGrid.footerHeight)
    }

    private var projectName: String {
        let name = URL(fileURLWithPath: model.activeProjectPath).lastPathComponent
        return name.isEmpty ? InterfaceLanguage.text("No project") : name
    }

    private var cli: String {
        guard let binary = space.resolution.binaryPath else { return InterfaceLanguage.text("None").uppercased() }
        return URL(fileURLWithPath: binary).lastPathComponent
    }

    private var separator: some View {
        Text(verbatim: ":")
            .foregroundStyle(colors.rule.opacity(0.75))
            .accessibilityHidden(true)
    }

    private func percent(_ value: Double) -> String { "\(value.formatted(.number.precision(.fractionLength(0))))%" }

    private var attention: String {
        let pending = model.siloPendingApprovalCount
        if pending == 0 { return InterfaceLanguage.text("Nothing waiting") }
        return "\(pending) \(pending == 1 ? "approval" : "approvals") waiting"
    }

    private func cell<Content: View>(prominent: Bool, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 6) { content() }
            .font(SiloType.mono(compact ? 9.5 : 10.5, .semibold))
            .tracking(0.4)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(prominent ? colors.bandFill.opacity(0.92) : colors.bandInactive.opacity(0.95))
            .siloOutline(prominent ? colors.rule.opacity(0.8) : colors.rule.opacity(0.55), width: 1)
    }
}
