import ForeloopCore
import SwiftUI

/// The flight display has a single vertical scale on either side of the terminal.
/// Each quota window has its own moving index, reset time and accessible reading.
struct PilotQuotaTapes: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    let roomy: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let windows = PilotQuota(sample: model.activeUsage)
            if let memory = model.activeMemory {
                PilotTape(label: InterfaceLanguage.text("RAM"), unit: InterfaceLanguage.text("Used"), reading: PilotQuota.memory(memory), failed: false, style: style)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(InterfaceLanguage.text("Memory"))
                    .accessibilityValue(memory.spoken)
            } else {
                quota(windows, at: timeline.date)
            }
        }
        .padding(.leading, roomy ? 18 : 15)
        .padding(.trailing, 4)
        .padding(.top, 9)
        .padding(.bottom, 30)
    }

    private func quota(_ windows: PilotQuota, at date: Date) -> some View {
        let first = windows.short ?? windows.long
        let second = windows.short == nil ? nil : windows.long
        let limit = model.usageWarningPercent.map(Double.init)
        let failed = model.usageRefreshFailed
        func reading(_ window: UsageSample.Window) -> PilotTapeReading {
            PilotQuota.reading(window, limit: limit, sampledAt: model.activeUsage?.sampledAt, at: date)
        }
        func spoken(_ window: UsageSample.Window?) -> some View {
            let name = window.map { InterfaceLanguage.format("%@ window", usageWindowName($0.windowMinutes)) } ?? InterfaceLanguage.text("Plan usage")
            return Text(verbatim: name)
                .accessibilityValue(PilotQuota.spoken(window, limit: limit, failed: failed, at: date))
        }
        func tapeLabel(_ minutes: Int?) -> String {
            guard let minutes, minutes > 0 else { return InterfaceLanguage.text("Quota") }
            if minutes == 10_080 { return InterfaceLanguage.text("Week") }
            if minutes == 1_440 { return InterfaceLanguage.text("Day") }
            return usageWindowShortTag(minutes)
        }
        return PilotTape(label: tapeLabel(first?.windowMinutes), shortTag: usageWindowShortTag(first?.windowMinutes), unit: InterfaceLanguage.text("Used"), reading: first.map(reading),
                         failed: failed, style: style, other: second.map {
                             PilotTape.Window(label: tapeLabel($0.windowMinutes), shortTag: usageWindowShortTag($0.windowMinutes), reading: reading($0))
                         })
            .accessibilityRepresentation {
                VStack {
                    spoken(first)
                    if let second { spoken(second) }
                }
            }
    }
}

struct PilotContextTape: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let context = model.activeContext
            let reading = context?.usedPercent.map { used in
                let stale = context?.isStale(at: timeline.date) ?? false
                let age = sampleAge(nil, context: context, at: timeline.date, missing: "")
                return PilotQuota.context(used: used, stale: stale,
                                          age: stale ? age.replacingOccurrences(of: InterfaceLanguage.text("Stale") + " · ", with: "") : age)
            }
            let capacity = context?.windowTokens
            // Context runs out at the foot, so its decision zone is the lower half.
            PilotTape(label: InterfaceLanguage.text("Context"), unit: InterfaceLanguage.text("Left"), reading: reading, failed: false, style: style,
                      zone: PilotScale.contextZone, capacity: capacity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(InterfaceLanguage.text("Context left"))
                .accessibilityValue([PilotQuota.spokenContext(reading),
                                     capacity.map { InterfaceLanguage.format("Window capacity %@ tokens", $0.formatted()) }]
                    .compactMap { $0 }.joined(separator: ", "))
        }
        .padding(.leading, 4)
        .padding(.trailing, 18)
        .padding(.top, 9)
        .padding(.bottom, 30)
    }
}

struct PilotTape: View {
    struct Window {
        let label: String
        var shortTag: String? = nil
        let reading: PilotTapeReading
    }

    let label: String
    var shortTag: String? = nil
    let unit: String
    let reading: PilotTapeReading?
    let failed: Bool
    let style: WorkspaceStyle
    var zone: ClosedRange<Double> = PilotScale.quotaZone
    var capacity: Int? = nil
    var other: Window? = nil
    @Environment(\.pilotEntrance) private var entrance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let full = proxy.size.height >= 280
            let values = AnimatablePair(reading?.value ?? 0, other?.reading.value ?? 0)
            VStack(spacing: 6) {
                VStack(spacing: 2) {
                    PilotKey(text: other == nil ? label : InterfaceLanguage.text("Quota"), color: style.ink, size: full ? 12 : 10)
                    PilotKey(text: reading == nil && !failed ? InterfaceLanguage.text("No sample") : "% " + unit, color: style.secondary)
                }
                .frame(height: full ? 34 : 26)
                PilotFlightScale(values: values, label: shortTag ?? label, reading: reading, other: other,
                                 context: zone == PilotScale.contextZone, tones: style.pilot)
                    // Interpolate a changed reading only while it represents the same live instrument.
                    .animation(reduceMotion ? nil : WorkspaceMotion.enter(MotionStep.panel), value: values)
                    .id([reading == nil ? "" : label, other?.label ?? ""])
                    .opacity(entrance.fill)
                VStack(spacing: 8) {
                    if failed {
                        status(InterfaceLanguage.text("Refresh failed"), warns: true)
                    } else if let reading {
                        foot(label, reading)
                        if let other { foot(other.label, other.reading) }
                        if let capacity { capacityLabel(capacity) }
                    } else {
                        if let capacity { capacityLabel(capacity) }
                    }
                }
                .frame(height: full ? 82 : 44, alignment: .top)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    private func capacityLabel(_ capacity: Int) -> some View {
        Text(verbatim: InterfaceLanguage.format("%@ max", capacity.formatted(.number.notation(.compactName))))
            .font(PilotType.value(11)).foregroundStyle(style.secondary)
            .help(InterfaceLanguage.format("Context window: %@ tokens", capacity.formatted()))
    }

    private func foot(_ name: String, _ sample: PilotTapeReading) -> some View {
        VStack(spacing: 2) {
            let prefix = other == nil ? "" : name + " "
            status(prefix + InterfaceLanguage.text(sample.footLabel), warns: sample.warns)
            if !sample.footValue.isEmpty {
                Text(verbatim: sample.footValue)
                    .font(PilotType.value(11, weight: .medium))
                    .foregroundStyle(style.ink)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
        }
    }

    private func status(_ text: String, warns: Bool) -> some View {
        HStack(spacing: 2) {
            if warns {
                CapsaGlyph(icon: .alert, style: style.look.icons, size: 10, layout: .roadster)
                    .accessibilityHidden(true)
            }
            Text(verbatim: text.uppercased())
                .font(PilotType.micro()).lineLimit(1).minimumScaleFactor(0.85)
        }
        .foregroundStyle(warns ? style.alert : style.secondary)
    }
}

/// Graduations face the centre like the two primary flight tapes. A single scale serves both
/// quota windows. Close indices split vertically, with short leaders to their exact tick positions.
private struct PilotFlightScale: View, @preconcurrency Animatable {
    var values: AnimatablePair<Double, Double>
    let label: String
    let reading: PilotTapeReading?
    let other: PilotTape.Window?
    let context: Bool
    let tones: PilotTones
    @Environment(\.colorSchemeContrast) private var contrast

    var animatableData: AnimatablePair<Double, Double> {
        get { values }
        set { values = newValue }
    }

    var body: some View {
        let ink = Color(hex: tones.ink)
        let secondary = Color(hex: tones.secondary)
        let ground = Color(hex: tones.ground)
        let alert = Color(hex: tones.alert)
        let stronger = contrast == .increased
        let fine = Color(hex: stronger ? tones.secondary : tones.bracket)
        Canvas { canvas, size in
            let width = size.width
            let small = width < 75 || size.height < 180
            let half: CGFloat = small ? 12 : 17
            let span = size.height - 2 * half
            guard span > 32, width > 42 else { return }
            let axis = width - 10
            func x(_ point: CGFloat) -> CGFloat { context ? width - point : point }
            func y(_ percent: Double) -> CGFloat { (half + span * (1 - percent / 100)).rounded() }
            func line(_ a: CGPoint, _ b: CGPoint, _ color: Color, _ weight: CGFloat = 1) {
                var path = Path()
                path.move(to: a)
                path.addLine(to: b)
                canvas.stroke(path, with: .color(color), lineWidth: weight)
            }
            let firstY = y(values.first)
            let secondY = y(values.second)
            let gap = 2 * half + 4
            var firstTab = firstY
            var secondTab = secondY
            if other != nil && abs(secondY - firstY) < gap {
                let upper = max(half, min(size.height - half - gap, (firstY + secondY - gap) / 2))
                firstTab = firstY <= secondY ? upper : upper + gap
                secondTab = firstY <= secondY ? upper + gap : upper
            }
            let limit = reading?.threshold
            let labelEvery = span > 210 ? 10 : 20
            let step = span >= 400 ? 1 : span >= 180 ? 2 : 5
            for tick in 0...100 where tick.isMultiple(of: step) || tick.isMultiple(of: 5) {
                let level = y(Double(tick))
                let major = tick.isMultiple(of: labelEvery)
                guard reading != nil || major else { continue }
                let length: CGFloat = major ? 12 : tick.isMultiple(of: 5) ? 8 : 4
                let edge = level + 0.5
                line(CGPoint(x: x(axis - length), y: edge), CGPoint(x: x(axis), y: edge), major && reading != nil ? ink : fine)
                let clearsFirst = abs(level - firstTab) > half + 8
                let clearsSecond = other == nil || abs(level - secondTab) > half + 8
                if major && reading != nil && clearsFirst && clearsSecond {
                    let number = Text(verbatim: String(tick)).font(PilotType.value(small ? 10 : 12, weight: .regular))
                    canvas.draw(number.foregroundStyle(secondary), at: CGPoint(x: x(axis - 19), y: level),
                                anchor: context ? .leading : .trailing)
                }
            }
            // Until something is measured the scale stays unlit and unnumbered; its heading says so.
            guard let reading else { return }

            func marker(_ value: Double, _ caption: String, warning: Bool, at position: CGFloat, tick: CGFloat) {
                let w = width - 8
                let box = CGRect(x: min(x(0), x(w)), y: position - half, width: w, height: half * 2)
                let plate = Path(roundedRect: box, cornerRadius: 5)
                let colors = Gradient(stops: [.init(color: stronger ? ink : secondary, location: 0),
                                              .init(color: ink, location: 0.65)])
                canvas.fill(plate, with: .linearGradient(colors, startPoint: CGPoint(x: x(0), y: position),
                                                         endPoint: CGPoint(x: x(w), y: position)))
                let guide = warning ? alert : ink
                let end = CGPoint(x: x(width - 1), y: tick + 0.5)
                line(CGPoint(x: x(w - 0.5), y: position + 0.5), end, guide, 1.5)
                if warning {
                    line(CGPoint(x: x(5), y: box.maxY - 1), CGPoint(x: x(w - 5), y: box.maxY - 1), alert, 2)
                }
                // The triangle faces outward on both sides of the display.
                var arrow = Path()
                arrow.move(to: CGPoint(x: x(w - 15), y: position))
                arrow.addLine(to: CGPoint(x: x(w - 7), y: position - 5))
                arrow.addLine(to: CGPoint(x: x(w - 7), y: position + 5))
                arrow.closeSubpath()
                canvas.fill(arrow, with: .color(ground))

                let digits = String(Int(value.rounded()))
                let dual = other != nil
                let fontSize: CGFloat = small ? 16 : dual && digits.count == 3 ? 18 : 22
                let number = Text(verbatim: digits).font(.system(size: fontSize, weight: .bold).monospacedDigit())
                if dual {
                    let name = caption.uppercased()
                    let mark = Text(verbatim: name).font(PilotType.micro())
                    canvas.draw(mark.foregroundStyle(ground), at: CGPoint(x: x(15), y: position))
                }
                let center = ((dual ? 26 : 2) + w - 17) / 2
                canvas.draw(number.foregroundStyle(ground), at: CGPoint(x: x(center), y: position))
            }
            marker(values.first, label, warning: reading.warns, at: firstTab, tick: firstY)
            if let other {
                marker(values.second, other.shortTag ?? other.label, warning: other.reading.warns, at: secondTab, tick: secondY)
            }
            if let limit {
                let point = CGPoint(x: x(width - 4), y: y(limit))
                canvas.fill(PilotDiamond.path(center: point, width: 6, height: 7), with: .color(ink))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The car's diamond, for needle heads and markers (D-043): a square turned 45 degrees, or a rhombus when its width and
/// height differ, as the Roadster's needle head is (study-v3: about 18 by 16 px).
enum PilotDiamond {
    static func path(center: CGPoint, width: CGFloat, height: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: center.x, y: center.y - height / 2))
        path.addLine(to: CGPoint(x: center.x + width / 2, y: center.y))
        path.addLine(to: CGPoint(x: center.x, y: center.y + height / 2))
        path.addLine(to: CGPoint(x: center.x - width / 2, y: center.y))
        path.closeSubpath()
        return path
    }
}

/// A diamond marker as a view: the active Layout tile's mark.
struct PilotDiamondMark: Shape {
    func path(in rect: CGRect) -> Path {
        PilotDiamond.path(center: CGPoint(x: rect.midX, y: rect.midY), width: rect.width, height: rect.height)
    }
}
