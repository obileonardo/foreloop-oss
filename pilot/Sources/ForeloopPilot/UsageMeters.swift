import ForeloopCore
import GhosttyTerminal
import SwiftUI

func instrumentLabel(_ title: String, style: WorkspaceStyle) -> some View {
    Text(title.uppercased())
        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
        .tracking(0.75)
        .foregroundStyle(style.secondary)
}

/// One quiet line in place of empty meter rows, saying why there's nothing to read.
func meterNote(_ text: String, style: WorkspaceStyle) -> some View {
    Text(text)
        .fixedSize(horizontal: false, vertical: true)
        .font(style.uiFont(size: 12))
    .foregroundStyle(style.secondary)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
}

func sampleAge(_ sample: UsageSample?, context: ContextSample?, at date: Date, missing: String) -> String {
    let contextDate = context?.usedPercent == nil ? nil : context?.sampledAt
    guard let sampledAt = sample?.sampledAt ?? contextDate else { return missing }
    let minutes = max(0, Int(date.timeIntervalSince(sampledAt) / 60))
    if sample?.isStale(at: date) ?? context?.isStale(at: date) ?? false { return "Stale · \(minutes)m ago" }
    return minutes == 0 ? "Just now" : "\(minutes)m ago"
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
            VStack(alignment: .leading, spacing: 8) {
                if let memory = model.activeMemory {
                    if screenInk?.fill != nil {
                        severanceMeterRow { memoryCells(memory) }
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 14) { memoryCells(memory) }
                            VStack(alignment: .leading, spacing: 8) { memoryCells(memory) }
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
                        VStack(spacing: 5) {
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
                        HStack(spacing: 14) {
                            readings
                            if sourceName != nil {
                                divider
                                metadata(at: timeline.date)
                            }
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            readings
                            if sourceName != nil { metadata(at: timeline.date) }
                        }
                    }
                }
                UsageWarningRows(model: model, style: style)
            }
        }
        .padding(.horizontal, screenInk == nil ? 16 : 12)
        .padding(.vertical, screenInk == nil ? 11 : 5)
        .background(screenInk == nil ? style.consoleReadout : Color.clear)
    }

    @ViewBuilder private func memoryCells(_ memory: SystemMemory) -> some View {
        cell(InterfaceLanguage.text("Memory"), value: InterfaceLanguage.format("%@ used", memory.percentText), percent: memory.usedPercent, spoken: memory.spoken, headline: true)
        if screenInk?.fill == nil { divider }
        cell(InterfaceLanguage.text("In use"), value: memory.localizedAmount)
        if screenInk?.fill == nil { divider }
        cell(InterfaceLanguage.text("Pressure"), value: memory.pressure?.name, alert: memory.pressure == .critical)
        if screenInk?.fill == nil { divider }
        cell("This Mac", value: "Live")
    }

    private var readings: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                quotaCells
                divider
                cell("Context", value: contextValue, percent: model.activeContext?.usedPercent)
            }
            VStack(alignment: .leading, spacing: 8) {
                quotaCells
                cell("Context", value: contextValue, percent: model.activeContext?.usedPercent)
            }
        }
    }

    private var quotaCells: some View {
        let windows = model.activeUsage?.windows ?? []
        return HStack(spacing: 14) {
            if windows.isEmpty {
                cell("Quota", value: nil)
            }
            ForEach(Array(windows.enumerated()), id: \.offset) { index, window in
                if index > 0 { divider }
                cell(usageWindowName(window.windowMinutes) + " quota", value: Self.used(window.quotaPercent),
                     percent: window.quotaPercent)
                    .help(window.reset.map { "Resets " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "")
            }
        }
    }

    /// Severance's quota bins, one per window, without a wrapper, so the row shares its width among every bin.
    @ViewBuilder private var binQuotaCells: some View {
        let windows = model.activeUsage?.windows ?? []
        if windows.isEmpty {
            cell("Quota", value: nil)
        }
        ForEach(Array(windows.enumerated()), id: \.offset) { _, window in
            cell(usageWindowName(window.windowMinutes) + " quota", value: Self.used(window.quotaPercent),
                 percent: window.quotaPercent, headline: windows.count > 1 && window == model.activeUsage?.headline)
                .help(window.reset.map { "Resets " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "")
        }
    }

    private var contextCell: some View {
        cell("Context", value: contextValue, percent: model.activeContext?.usedPercent)
    }

    /// Severance's reset and sample bins, flat like `binQuotaCells`.
    @ViewBuilder private func binMetadataCells(at date: Date) -> some View {
        let usage = model.activeUsage
        if let usage, let reset = usage.headline.reset {
            cell(usage.windows.count > 1 ? usageWindowName(usage.headline.windowMinutes) + " resets" : "Resets",
                 value: resetText(reset, at: date))
        }
        cell(sourceName ?? "Sample", value: sampleAge(model.activeUsage, context: model.activeContext,
                                                      at: date, missing: "No sample"))
    }

    private static func used(_ percent: Double) -> String {
        "\(percent.formatted(.number.precision(.fractionLength(0))))% used"
    }

    /// Lays out a row of Severance meter bins on a gentle CRT glass arc so Instruments feel projected inside the screen.
    private func severanceMeterRow<Row: View>(@ViewBuilder content: () -> Row) -> some View {
        HStack(spacing: 12, content: content)
            .padding(.bottom, 7)
            .coordinateSpace(.named("severanceMeterRow"))
    }

    private func cell(_ label: String, value: String?, percent: Double? = nil, alert: Bool = false,
                      spoken: String? = nil, headline: Bool = false) -> some View {
        Group {
            if let screenInk, let fill = screenInk.fill, let canvas = screenInk.canvas {
                SeveranceMeterBin(label: label, value: value ?? "Not available", percent: percent, headline: headline,
                                  text: alert ? style.alert : value == nil ? screenInk.secondary : screenInk.ink,
                                  ink: screenInk.ink, fill: fill, canvas: canvas)
            } else {
                plainCell(label, value: value, percent: percent, alert: alert)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(spoken ?? value ?? "Not available")
    }

    private func plainCell(_ label: String, value: String?, percent: Double?, alert: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label.uppercased())
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .tracking(0.55)
                .foregroundStyle(screenInk?.secondary ?? style.secondary)
            HStack(spacing: 9) {
                Text(value ?? "Not available")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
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
        return HStack(spacing: 14) {
            if let usage, let reset = usage.headline.reset {
                cell(usage.windows.count > 1 ? usageWindowName(usage.headline.windowMinutes) + " resets" : "Resets",
                     value: resetText(reset, at: date))
                divider
            }
            cell(sourceName ?? "Sample", value: sampleAge(model.activeUsage, context: model.activeContext,
                                                          at: date, missing: "No sample"))
        }
    }

    /// A rule between readings; Severance's bins stand apart by their gap alone, as the show's do.
    private var divider: some View {
        Rectangle().fill(screenInk?.fill == nil ? screenInk?.line ?? style.border : .clear)
            .frame(width: screenInk?.fill == nil ? 1 : 0, height: 19)
    }

    private var sourceName: String? {
        model.activeMeterSource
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

/// A window's name by its length: 5-hour, Weekly, Daily, or Usage limit when the platform gave none.
func usageWindowName(_ minutes: Int?) -> String {
    UsageWindowName.full(minutes: minutes)
}

/// The one value a Space's small meter shows in a bar, bin or tile: this Mac's memory for Shell, else the plan's window
/// nearest its limit. Spoken and printed with what it measures, so memory never reads as a quota.
struct SpaceMeterReading: Equatable {
    enum Kind: Equatable {
        case memory
        case quota(window: String)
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
        kind = .quota(window: usageWindowName(window.windowMinutes))
        percent = max(0, min(100, window.quotaPercent))
        stale = usage.isStale(at: date)
    }

    /// "82%" in a meter.
    var percentText: String { "\(Int(percent.rounded(.toNearestOrEven)))%" }

    /// The compact label always identifies whether a percentage measures RAM or a plan window.
    var windowTag: String {
        switch kind {
        case .memory: return "RAM"
        case .quota(let window):
            let name = window.lowercased()
            if name == "weekly" { return "WK" }
            if let number = name.split(separator: "-").first, Int(number) != nil {
                if name.hasSuffix("-hour") { return "\(number)H" }
                if name.hasSuffix("-day") { return "\(number)D" }
            }
            return "LIMIT"
        }
    }

    var shortText: String { "\(windowTag) \(percentText)" }

    /// After the Space's state in its tooltip and VoiceOver value: "82% memory used", "61% of weekly limit used".
    var spoken: String {
        switch kind {
        case .memory: "\(percentText) memory used"
        case .quota(let window):
            "\(percentText) of \(window == "Usage limit" ? "usage limit" : window.lowercased() + " limit") used"
                + (stale ? ", stale" : "")
        }
    }
}

struct SpaceUsageRing: View {
    let meter: SpaceMeterReading
    let tint: Color

    var body: some View {
        let fraction = min(1, max(0, meter.percent / 100))
        let opacity = meter.stale ? 0.5 : 1.0
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 1)
                .fill(tint.opacity(0.14))
            GeometryReader { geometry in
                Rectangle()
                    .fill(tint.opacity(opacity))
                    .frame(height: max(1, geometry.size.height * fraction))
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .padding(1.5)
            RoundedRectangle(cornerRadius: 1)
                .strokeBorder(tint.opacity(0.45), lineWidth: 1)
        }
        .frame(width: 10, height: 11)
        .accessibilityHidden(true)
    }
}

struct UsageWarningRows: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle

    var body: some View {
        let windows = model.exceededQuotaWindows
        if !windows.isEmpty || model.contextNearLimit {
            VStack(alignment: .leading, spacing: 4) {
                if !windows.isEmpty { Text("Quota threshold reached · \(windows.joined(separator: ", "))") }
                if model.contextNearLimit { Text("Context at 90% or above") }
            }
            .font(style.uiFont(size: 11.5, weight: .medium))
            .foregroundStyle(style.alert)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

@MainActor func spaceStatusLabel(_ space: SpaceRuntime, _ meter: SpaceMeterReading?) -> String {
    var status = space.isRunning ? "Session running" : space.resolution.isInstalled ? "Not started" : "CLI not installed"
    if let attention = space.attention { status = attention.label + " · " + status }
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

/// Name and reading share one curved glass bin. Both reverse their ink exactly where the percentage fill crosses them.
struct SeveranceMeterBin: View {
    let label: String
    let value: String
    let percent: Double?
    let headline: Bool
    let text: Color
    let ink: Color
    let fill: Color
    let canvas: Color
    var body: some View {
        let bin = CRTCurvedBox(bow: -1.1, cornerRadius: 2)
        let fraction = CGFloat(min(1, max(0, (percent ?? 0) / 100)))
        reading(labelColor: ink, valueColor: text)
            .frame(height: 23)
            .overlay {
                if fraction > 0 {
                    reading(labelColor: canvas, valueColor: canvas)
                        .frame(maxHeight: .infinity)
                        .background(fill)
                        .mask {
                            GeometryReader { bounds in
                                Rectangle().frame(width: bounds.size.width * fraction)
                            }
                        }
                        .accessibilityHidden(true)
                }
            }
            .clipShape(bin)
            .overlay { bin.stroke(ink, lineWidth: headline ? 1.5 : 1) }
            .onGlassArc(sag: 7, space: "severanceMeterRow", maxTilt: 0.95)
    }

    private func reading(labelColor: Color, valueColor: Color) -> some View {
        HStack(spacing: 0) {
            Text(verbatim: label.uppercased()).foregroundStyle(labelColor)
            Spacer(minLength: 8)
            Text(verbatim: value.uppercased()).foregroundStyle(valueColor)
        }
        .font(SeveranceFace.font(12))
        .tracking(0.5)
        .lineLimit(1)
        .padding(.horizontal, 8)
    }
}
