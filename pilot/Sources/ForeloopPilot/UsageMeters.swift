import ForeloopCore
import GhosttyTerminal
import SwiftUI

/// One quiet line in place of empty meter rows, saying why there's nothing to read.
func meterNote(_ text: String, style: WorkspaceStyle) -> some View {
    Text(text)
        .fixedSize(horizontal: false, vertical: true)
        .font(style.uiFont(.label))
    .foregroundStyle(style.secondary)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
}

func sampleAge(_ sample: UsageSample?, context: ContextSample?, at date: Date, missing: String) -> String {
    let contextDate = context?.usedPercent == nil ? nil : context?.sampledAt
    guard let sampledAt = sample?.sampledAt ?? contextDate else { return missing }
    let minutes = max(0, Int(date.timeIntervalSince(sampledAt) / 60))
    if sample?.isStale(at: date) ?? context?.isStale(at: date) ?? false { return InterfaceLanguage.format("Stale · %@", InterfaceLanguage.format("%@ min ago", String(minutes))) }
    return minutes == 0 ? InterfaceLanguage.text("Just now") : InterfaceLanguage.format("%@ min ago", String(minutes))
}

/// Colours for meters drawn straight onto a screen with no readout panel: the Severance screen (D-030).
struct MeterInk {
    let ink: Color
    let secondary: Color
    let line: Color
    /// Severance draws each reading as one of the show's bins (#94): the lit fill and the dark text over it.
    var fill: Color? = nil
    var canvas: Color? = nil
}

/// The meter readings opened under the terminal: this Mac's memory in the Shell Space; elsewhere each window the plan
/// reports, named by its length (5-hour, Weekly), with context and where the numbers came from.
struct InlineMeters: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    var screenInk: MeterInk? = nil

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            VStack(alignment: .leading, spacing: Gap.close) {
                if let memory = model.activeMemory {
                    if screenInk?.fill != nil {
                        severanceMeterRow { memoryCells(memory) }
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: style.gaps.group) { memoryCells(memory) }
                            VStack(alignment: .leading, spacing: Gap.close) { memoryCells(memory) }
                        }
                    }
                } else if let note = model.meterAbsenceNote {
                    meterNote(note, style: style)
                } else if screenInk?.fill != nil {
                    // Severance's bins share the row evenly on a curved CRT arc matching the rules above and below.
                    ViewThatFits(in: .horizontal) {
                        severanceMeterRow {
                            binQuotaCells
                            contextCell
                            if sourceName != nil { binMetadataCells(at: timeline.date) }
                        }
                        VStack(spacing: Gap.tight) {
                            severanceMeterRow {
                                binQuotaCells
                                contextCell
                            }
                            if sourceName != nil {
                                severanceMeterRow { binMetadataCells(at: timeline.date) }
                            }
                        }
                    }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: style.gaps.group) {
                            readings
                            if sourceName != nil {
                                divider
                                metadata(at: timeline.date)
                            }
                        }
                        VStack(alignment: .leading, spacing: Gap.inside) {
                            readings
                            if sourceName != nil { metadata(at: timeline.date) }
                        }
                    }
                }
                UsageWarningRows(model: model, style: style)
            }
        }
        .padding(.horizontal, screenInk == nil ? style.gaps.group : Gap.inside)
        .padding(.vertical, screenInk == nil ? Gap.inside : Gap.tight)
        .background(screenInk == nil ? style.consoleReadout : Color.clear)
    }

    @ViewBuilder private func memoryCells(_ memory: SystemMemory) -> some View {
        cell(InterfaceLanguage.text("Memory"), value: InterfaceLanguage.format("%@ used", memory.percentText), percent: memory.usedPercent, spoken: memory.spoken, headline: true)
        if screenInk?.fill == nil { divider }
        cell(InterfaceLanguage.text("In use"), value: memory.localizedAmount)
        if screenInk?.fill == nil { divider }
        cell(InterfaceLanguage.text("Pressure"), value: memory.pressure.map { InterfaceLanguage.text($0.name) }, alert: memory.pressure == .critical)
        if screenInk?.fill == nil { divider }
        cell(InterfaceLanguage.text("This Mac"), value: InterfaceLanguage.text("Live"))
    }

    private var readings: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: style.gaps.group) {
                quotaCells
                divider
                cell(InterfaceLanguage.text("Context"), value: contextValue, percent: model.activeContext?.usedPercent)
            }
            VStack(alignment: .leading, spacing: Gap.close) {
                quotaCells
                cell(InterfaceLanguage.text("Context"), value: contextValue, percent: model.activeContext?.usedPercent)
            }
        }
    }

    private var quotaCells: some View {
        let windows = model.activeUsage?.windows ?? []
        return HStack(spacing: style.gaps.group) {
            if windows.isEmpty {
                cell(InterfaceLanguage.text("Quota"), value: nil)
            }
            ForEach(Array(windows.enumerated()), id: \.offset) { index, window in
                if index > 0 { divider }
                cell(InterfaceLanguage.format("%@ quota", usageWindowName(window.windowMinutes)), value: Self.used(window.quotaPercent),
                     percent: window.quotaPercent)
                    .help(window.reset.map { InterfaceLanguage.format("Resets %@", $0.formatted(date: .abbreviated, time: .shortened)) } ?? "")
            }
        }
    }

    /// Severance's quota bins, one per window, without a wrapper, so the row shares its width among every bin.
    @ViewBuilder private var binQuotaCells: some View {
        let windows = model.activeUsage?.windows ?? []
        if windows.isEmpty {
            cell(InterfaceLanguage.text("Quota"), value: nil)
        }
        ForEach(Array(windows.enumerated()), id: \.offset) { _, window in
            cell(usageWindowName(window.windowMinutes), value: Self.used(window.quotaPercent),
                 percent: window.quotaPercent, headline: windows.count > 1 && window == model.activeUsage?.headline)
                .help(window.reset.map { InterfaceLanguage.format("Resets %@", $0.formatted(date: .abbreviated, time: .shortened)) } ?? "")
        }
    }

    private var contextCell: some View {
        cell(InterfaceLanguage.text("Context"), value: contextValue, percent: model.activeContext?.usedPercent)
    }

    /// Severance's reset and sample bins, flat like `binQuotaCells`.
    @ViewBuilder private func binMetadataCells(at date: Date) -> some View {
        let usage = model.activeUsage
        if let usage, let reset = usage.headline.reset {
            cell(usage.windows.count > 1 ? InterfaceLanguage.format("%@ resets", usageWindowName(usage.headline.windowMinutes)) : InterfaceLanguage.text("Resets"),
                 value: resetText(reset, at: date))
        }
        cell(sourceName ?? InterfaceLanguage.text("Sample"), value: sampleAge(model.activeUsage, context: model.activeContext,
                                                                             at: date, missing: InterfaceLanguage.text("No sample")))
    }

    private static func used(_ percent: Double) -> String {
        InterfaceLanguage.format("%@ used", "\(percent.formatted(.number.precision(.fractionLength(0))))%")
    }

    /// Lays out a row of Severance meter bins on a gentle CRT glass arc so Instruments feel projected inside the screen.
    private func severanceMeterRow<Row: View>(@ViewBuilder content: () -> Row) -> some View {
        HStack(spacing: Gap.inside, content: content)
            .padding(.bottom, Gap.close)
            .coordinateSpace(.named("severanceMeterRow"))
    }

    private func cell(_ label: String, value: String?, percent: Double? = nil, alert: Bool = false,
                      spoken: String? = nil, headline: Bool = false) -> some View {
        Group {
            if let screenInk, let fill = screenInk.fill, let canvas = screenInk.canvas {
                SeveranceMeterBin(label: label, value: value ?? InterfaceLanguage.text("No sample"), percent: percent, headline: headline,
                                  text: alert ? style.alert : value == nil ? screenInk.secondary : screenInk.ink,
                                  ink: screenInk.ink, fill: fill, canvas: canvas)
            } else {
                plainCell(label, value: value, percent: percent, alert: alert)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(spoken ?? value ?? InterfaceLanguage.text("Not available"))
    }

    private func plainCell(_ label: String, value: String?, percent: Double?, alert: Bool) -> some View {
        VStack(alignment: .leading, spacing: Gap.tight) {
            Text(label.uppercased())
                .font(style.monoFont(.label, weight: .semibold))
                .tracking(Tracking.caps)
                .foregroundStyle(screenInk?.secondary ?? style.secondary)
            HStack(spacing: Gap.close) {
                Text(value ?? InterfaceLanguage.text("Not available"))
                    .font(style.monoFont(.label, weight: .medium))
                    .foregroundStyle(alert ? style.alert
                                     : value == nil ? screenInk?.secondary ?? style.secondary : screenInk?.ink ?? style.ink)
                if let percent {
                    SegmentedMeter(percent: percent, style: style, fill: screenInk?.ink, track: screenInk?.line)
                        .frame(width: 78)
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func metadata(at date: Date) -> some View {
        // The reset that matters is the one of the window nearest its limit, which stops work first.
        let usage = model.activeUsage
        return HStack(spacing: style.gaps.group) {
            if let usage, let reset = usage.headline.reset {
                cell(usage.windows.count > 1 ? InterfaceLanguage.format("%@ resets", usageWindowName(usage.headline.windowMinutes)) : InterfaceLanguage.text("Resets"),
                     value: resetText(reset, at: date))
                divider
            }
            cell(sourceName ?? InterfaceLanguage.text("Sample"), value: sampleAge(model.activeUsage, context: model.activeContext,
                                                                                 at: date, missing: InterfaceLanguage.text("No sample")))
        }
    }

    /// A rule between readings; Severance's bins stand apart by their gap alone, as the show's do.
    private var divider: some View {
        Rectangle().fill(screenInk?.fill == nil ? screenInk?.line ?? style.border : .clear)
            .frame(width: screenInk?.fill == nil ? 1 : 0, height: 19)
    }

    private var sourceName: String? {
        if let plan = model.activePlan {
            return model.activeSpace.definition.name + " · " + plan.rawValue
        }
        return model.activeMeterSource
    }

    private var contextValue: String? {
        guard let percent = model.activeContext?.usedPercent else { return nil }
        return "\(percent.formatted(.number.precision(.fractionLength(0...1))))%"
    }
}

/// A reset as a person reads it, short enough for a narrow panel: the time alone within the next 20 hours, the weekday
/// and time within six days, else the date and time. A weekly reset six days out never reads as a time later today.
func resetText(_ reset: Date, at date: Date) -> String {
    let seconds = reset.timeIntervalSince(date)
    if seconds < 20 * 3_600 { return reset.formatted(date: .omitted, time: .shortened) }
    if seconds < 6 * 86_400 { return reset.formatted(.dateTime.weekday(.abbreviated).hour().minute()) }
    return reset.formatted(.dateTime.day().month(.abbreviated)) + " " + reset.formatted(date: .omitted, time: .shortened)
}

/// A window's localized name by its length: 5-hour, Weekly, Daily, or Usage limit when the platform gave none.
func usageWindowName(_ minutes: Int?) -> String {
    guard let minutes, minutes > 0 else { return InterfaceLanguage.text("Usage limit") }
    if minutes == 10_080 { return InterfaceLanguage.text("Weekly") }
    if minutes == 1_440 { return InterfaceLanguage.text("Daily") }
    if minutes == 300 { return InterfaceLanguage.text("5-hour") }
    if minutes.isMultiple(of: 1_440) { return InterfaceLanguage.format("%@-day", String(minutes / 1_440)) }
    if minutes.isMultiple(of: 60) { return InterfaceLanguage.format("%@-hour", String(minutes / 60)) }
    return InterfaceLanguage.format("%@-min", String(minutes))
}

/// A window's localized compact tag for bars, bins, ladders and tapes: 5H, WK, 1D, LIMIT.
func usageWindowShortTag(_ minutes: Int?) -> String {
    guard let minutes, minutes > 0 else { return InterfaceLanguage.text("LIMIT") }
    if minutes == 10_080 { return InterfaceLanguage.text("WK") }
    if minutes.isMultiple(of: 1_440) { return InterfaceLanguage.format("%@D", String(minutes / 1_440)) }
    if minutes.isMultiple(of: 60) { return InterfaceLanguage.format("%@H", String(minutes / 60)) }
    return InterfaceLanguage.format("%@M", String(minutes))
}

/// The one value a Space's small meter shows in a bar, bin or tile: this Mac's memory for Shell, else the plan's window
/// nearest its limit. Spoken and printed with what it measures, so memory never reads as a quota.
struct SpaceMeterReading: Equatable {
    enum Kind: Equatable {
        case memory
        case quota(minutes: Int?)
    }

    let kind: Kind
    let percent: Double
    let stale: Bool

    init(memory: SystemMemory) {
        kind = .memory
        percent = max(0, min(100, memory.usedPercent))
        stale = false
    }

    init(usage: UsageSample, at date: Date) {
        let window = usage.headline
        kind = .quota(minutes: window.windowMinutes)
        percent = max(0, min(100, window.quotaPercent))
        stale = usage.isStale(at: date)
    }

    /// "82%" in a meter.
    var percentText: String { "\(Int(percent.rounded(.toNearestOrEven)))%" }

    /// The compact label always identifies whether a percentage measures RAM or a plan window.
    var windowTag: String {
        switch kind {
        case .memory: InterfaceLanguage.text("RAM")
        case .quota(let minutes): usageWindowShortTag(minutes)
        }
    }

    var shortText: String { "\(windowTag) \(percentText)" }

    /// After the Space's state in its tooltip and VoiceOver value: "82% memory used", "61% of weekly limit used".
    var spoken: String {
        switch kind {
        case .memory:
            return InterfaceLanguage.format("%@ memory used", percentText)
        case .quota(let minutes):
            let base: String
            if let minutes, minutes > 0 {
                base = InterfaceLanguage.format("%@ of %@ limit used", percentText, usageWindowName(minutes).lowercased())
            } else {
                base = InterfaceLanguage.format("%@ of usage limit used", percentText)
            }
            return stale ? InterfaceLanguage.format("%@, stale", base) : base
        }
    }
}

struct UsageWarningRows: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle

    var body: some View {
        let windows = model.exceededQuotaWindows
        if !windows.isEmpty || model.contextNearLimit {
            VStack(alignment: .leading, spacing: Gap.tight) {
                if !windows.isEmpty { Text(InterfaceLanguage.text("Quota threshold reached") + " · " + windows.joined(separator: ", ")) }
                if model.contextNearLimit { Text(verbatim: InterfaceLanguage.text("Context at 90% or above")) }
            }
            .font(style.uiFont(.text, weight: .medium))
            .foregroundStyle(style.alert)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

@MainActor func spaceStatusLabel(_ space: SpaceRuntime, _ meter: SpaceMeterReading?) -> String {
    var status = InterfaceLanguage.text(space.isRunning ? "Session running" : !space.panes.isEmpty ? "Session ended" : space.resolution.isInstalled ? "Not started" : "CLI not installed")
    if let attention = space.attention { status = InterfaceLanguage.text(attention.label) + " · " + status }
    guard let meter else { return status }
    return status + " · " + meter.spoken
}

private struct SegmentedMeter: View {
    let percent: Double
    let style: WorkspaceStyle
    var fill: Color? = nil
    var track: Color? = nil
    var height: CGFloat = 9

    var body: some View {
        GeometryReader { geometry in
            let gap: CGFloat = 1
            let columnWidth = max(0, (geometry.size.width - 23 * gap) / 24)
            HStack(spacing: gap) {
                ForEach(0..<24, id: \.self) { index in
                    let fraction = min(1, max(0, percent * 0.24 - Double(index)))
                    Rectangle().fill(track ?? style.border)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(fill ?? style.focus)
                                .frame(height: geometry.size.height * fraction)
                        }
                        .frame(width: columnWidth)
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Name and reading share one curved glass bin, over a bar along its floor. The bar stays clear of the words.
struct SeveranceMeterBin: View {
    let label: String
    let value: String
    let percent: Double?
    let headline: Bool
    let text: Color
    let ink: Color
    let fill: Color
    let canvas: Color
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        let bin = CRTCurvedBox(bow: -1.1, cornerRadius: 2)
        let fraction = CGFloat(min(1, max(0, (percent ?? 0) / 100)))
        HStack(spacing: 0) {
            Text(verbatim: label.uppercased()).foregroundStyle(ink)
            Spacer(minLength: Gap.close)
            Text(verbatim: value.uppercased()).foregroundStyle(text)
        }
        .font(SeveranceFace.font(style.compact ? .label : .text))
        .tracking(Tracking.caps)
        .lineLimit(1)
        .padding(.horizontal, Gap.close)
        .padding(.bottom, percent == nil ? 0 : Gap.tight)
        .frame(height: Height.small)
        .background(alignment: .bottomLeading) {
            if percent != nil {
                GeometryReader { bounds in
                    Rectangle().fill(fill).frame(width: bounds.size.width * fraction, height: Gap.tight + 1)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
        .clipShape(bin)
        .overlay { bin.stroke(ink, lineWidth: headline ? LineWeight.frame : LineWeight.rule) }
        .onGlassArc(sag: 7, space: "severanceMeterRow", maxTilt: 0.95)
    }
}
