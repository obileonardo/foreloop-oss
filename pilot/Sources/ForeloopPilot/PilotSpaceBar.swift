import AppKit
import ForeloopCore
import SwiftUI

/// The PRND housing stays on the window centreline. Explore and the session clock never rotate with it.
struct PilotSpaceBar: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle

    var body: some View {
        VStack(spacing: 0) {
            PilotSpaceWheel(model: model, style: style)
                .padding(.horizontal, 186)
                .frame(height: 86)
                .overlay(alignment: .trailing) {
                    PilotExploreButton(style: style, action: model.showExploreAgents)
                        .padding(.trailing, 18)
                }
            PilotFooter(model: model, style: style)
                .frame(maxHeight: .infinity)
                .overlay(alignment: .top) {
                    Rectangle().fill(style.pilotDot).frame(height: 1).padding(.horizontal, 18)
                        .accessibilityHidden(true)
                }
        }
        .background(Color.black)
    }
}

/// A Space tab as drawn, in any of its states: idle, hovered, active, focused, or with its CLI missing.
struct PilotSpaceTabFace: View {
    let spaceID: String
    let name: String
    let selected: Bool
    let hovered: Bool
    let focused: Bool
    let installed: Bool
    let shortcutLabel: String?
    let style: WorkspaceStyle
    var attention: SpaceAttention?
    var meter: SpaceMeterReading?
    var prominence: Double?
    var warning = false

    var body: some View {
        let light = prominence ?? (selected ? 1 : 0)
        let lit = focused || hovered ? 1.0 : light
        let longName = name.count > 14
        let gauge = meter.flatMap { $0.stale ? nil : $0 }
        HStack(spacing: 8) {
            if let gauge {
                PilotDial(meter: gauge, ink: style.ink, signal: style.focus, light: light, warning: warning)
                    .frame(width: 50, height: 50)
            } else {
                SpaceMark(spaceID: spaceID, size: longName ? 23 : 30, iconStyle: style.look.icons)
                    .frame(width: longName ? 27 : 42, height: 42)
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    if gauge != nil {
                        SpaceMark(spaceID: spaceID, size: 17, iconStyle: style.look.icons)
                    }
                    Text(verbatim: name)
                        .font(longName ? PilotType.body(13, weight: .semibold) : PilotType.tab(14, weight: .semibold))
                        .minimumScaleFactor(0.75).lineLimit(2).truncationMode(.tail)
                        .underline(focused, color: style.focus)
                }
                HStack(spacing: 6) {
                    if let shortcutLabel { Text(verbatim: shortcutLabel).foregroundStyle(style.secondary) }
                    if let attention {
                        CapsaGlyph(icon: AttentionPulse.glyph(for: attention), style: style.look.icons, size: 12)
                            .foregroundStyle(style.alert)
                    } else if !installed {
                        CapsaGlyph(icon: .download, style: style.look.icons, size: 12)
                    } else if let meter {
                        Text(verbatim: meter.stale ? InterfaceLanguage.text("Stale").uppercased() : windowTag(meter))
                            .foregroundStyle(warning ? style.alert : style.secondary)
                    }
                }
                .font(PilotType.value(10, weight: .semibold))
                .frame(height: 12)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, longName ? 18 : 19 + 24 * light)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(style.ink)
        .background {
            PilotHousing().fill(LinearGradient(colors: [
                Color(hex: style.pilot.rule).opacity(0.83 - lit * 0.54),
                Color(hex: style.pilot.trough).opacity(0.7 - lit * 0.65)
            ], startPoint: .top, endPoint: .bottom))
            if light > 0 && !longName {
                PilotCircuit(signal: style.focus, ink: style.ink)
                    .opacity(light)
                    .clipShape(PilotHousing())
            }
            if hovered || focused {
                PilotHousing().fill(style.focus.opacity(0.14))
            }
        }
        .contentShape(PilotHousing())
    }

    private func windowTag(_ meter: SpaceMeterReading) -> String {
        switch meter.kind {
        case .memory: return "RAM"
        case .quota(let window):
            if window.lowercased() == "weekly" { return "WK" }
            if window.hasSuffix("-hour") { return window.dropLast(5) + "H" }
            return "LIMIT"
        }
    }
}

/// The navigation trace on the cluster sits in the shoulders, clear of the dial and name.
private struct PilotCircuit: View {
    let signal: Color
    let ink: Color

    var body: some View {
        Canvas { context, size in
            let width = size.width
            let height = size.height
            for leading in [false, true] {
                var ctx = context
                if leading {
                    ctx.translateBy(x: width, y: height)
                    ctx.rotate(by: .degrees(180))
                }
                var network = Path()
                for lane in 0...3 {
                    let start = width - 48 + CGFloat(lane) * 10
                    network.move(to: CGPoint(x: start, y: -1))
                    network.addLine(to: CGPoint(x: start + 15, y: height * 0.49))
                    network.addLine(to: CGPoint(x: start - 6, y: height + 1))
                }
                for row in 0...4 {
                    let y = 6 + CGFloat(row) * 12
                    network.move(to: CGPoint(x: width - 45, y: y))
                    network.addLine(to: CGPoint(x: width, y: y + 8))
                }
                ctx.stroke(network, with: .color(ink.opacity(0.1)), lineWidth: 0.8)
                var route = Path()
                route.move(to: CGPoint(x: width - 45, y: 6))
                route.addLine(to: CGPoint(x: width - 33, y: height * 0.49))
                route.addLine(to: CGPoint(x: width - 23, y: height * 0.49 + 2))
                route.addLine(to: CGPoint(x: width - 30, y: height * 0.7))
                ctx.stroke(route, with: .color(signal.opacity(0.69)), lineWidth: 1.25)
                ctx.fill(Path(ellipseIn: CGRect(x: width - 32, y: height * 0.7 - 2, width: 4, height: 4)),
                         with: .color(signal))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Twenty calibrated segments. The indicator follows the reading, including on dim keys.
/// Only the light travels when the wheel moves. A stale reading has no needle.
private struct PilotDial: View {
    let meter: SpaceMeterReading
    let ink: Color
    let signal: Color
    let light: Double
    let warning: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            PilotDialArc(sweep: min(1, max(0, meter.percent / 100)), ink: ink, signal: signal,
                         light: light, warning: warning, reduceMotion: reduceMotion)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.38), value: meter.percent)
            Text(verbatim: meter.percentText)
                .font(.system(size: 14, weight: .medium).monospacedDigit()).lineLimit(1)
                .minimumScaleFactor(0.75).frame(width: 35)
        }
        .accessibilityHidden(true)
    }
}

private struct PilotDialArc: View, Animatable {
    nonisolated var sweep: Double
    let ink: Color
    let signal: Color
    let light: Double
    let warning: Bool
    let reduceMotion: Bool

    nonisolated var animatableData: Double {
        get { sweep }
        set { sweep = newValue }
    }

    var body: some View {
        Canvas { ctx, size in
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(centre.x, centre.y) - 1
            let highlight = light * sweep
            func point(_ value: Double, radius r: CGFloat) -> CGPoint {
                let angle = (135 + value * 270) * .pi / 180
                return CGPoint(x: centre.x + cos(angle) * r, y: centre.y + sin(angle) * r)
            }
            for index in 0..<20 {
                let n = Double(index) / 20
                var arc = Path()
                arc.addArc(center: centre, radius: radius - 1, startAngle: .degrees(135 + n * 270),
                           endAngle: .degrees(145.5 + n * 270), clockwise: false)
                let live = n < sweep
                let flashed = !reduceMotion && live && light > 0 && light < 1 && abs(n - highlight) < 0.085
                let color = flashed ? ink : live ? (light > 0.25 || warning ? signal : ink) : ink.opacity(0.23)
                ctx.stroke(arc, with: .color(color), lineWidth: flashed ? 4 : index % 5 == 0 ? 3 : 2)
            }
            var pointer = Path()
            pointer.move(to: point(sweep, radius: radius - 7))
            pointer.addLine(to: point(sweep, radius: radius + 1))
            ctx.stroke(pointer, with: .color(ink), lineWidth: 1.6)
        }
    }
}

/// Explore stays pinned to the right. Its outline is reserved for keyboard focus.
private struct PilotExploreButton: View {
    let style: WorkspaceStyle
    let action: () -> Void
    @State private var hovered = false
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                CapsaGlyph(icon: .plus, style: style.look.icons, size: 13)
                Text(verbatim: InterfaceLanguage.text("Explore agents"))
                    .font(PilotType.tab(12.5))
                    .lineLimit(1)
            }
            .foregroundStyle(style.ink)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(hovered ? style.elevated : .clear)
            .overlay {
                if focused { Rectangle().inset(by: -2).strokeBorder(style.focus, lineWidth: 2) }
            }
            .contentShape(Rectangle())
            .fixedSize()
        }
        .buttonStyle(.plain)
        .focused($focused)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .help(InterfaceLanguage.text("Explore agents: add agents to the bar or install their CLIs"))
        .accessibilityLabel(InterfaceLanguage.text("Explore agents"))
    }
}

private struct PilotFooter: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle

    var body: some View {
        HStack(spacing: 0) {
            PilotSessionClock(space: model.activeSpace, style: style)
            Spacer(minLength: 12)
            TimelineView(.periodic(from: .now, by: 30)) { timeline in
                Text(verbatim: note(at: timeline.date))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if model.canRefreshUsage {
                WorkspaceIconButton(icon: .refresh, label: InterfaceLanguage.text("Refresh usage"), style: style, size: 20) {
                    model.refreshUsage()
                }
                .padding(.leading, 6)
            }
            PilotDot(style: style)
            Text(verbatim: switchKeys)
                .lineLimit(1)
                .fixedSize()
        }
        .font(PilotType.label(11))
        .foregroundStyle(style.secondary)
        .padding(.horizontal, 20)
    }

    /// When the active Space's usage was sampled, or one line saying why it has none.
    private func note(at date: Date) -> String {
        if model.isRefreshingUsage { return InterfaceLanguage.text("Refreshing usage") }
        if model.usageRefreshFailed { return InterfaceLanguage.text("Usage refresh failed") }
        if let absence = model.meterAbsenceNote { return absence }
        if let memory = model.activeMemory { return InterfaceLanguage.format("This Mac: %@ in use", memory.localizedAmount) }
        let context = model.activeContext
        let sampledAt = model.activeUsage?.sampledAt ?? (context?.usedPercent == nil ? nil : context?.sampledAt)
        guard let sampledAt else { return InterfaceLanguage.text("No usage sample") }
        let minutes = max(0, Int(date.timeIntervalSince(sampledAt) / 60))
        return minutes == 0 ? InterfaceLanguage.text("Usage sampled just now") : InterfaceLanguage.format("Usage sampled %@ min ago", String(minutes))
    }

    /// "⌃1 to ⌃6 switch Space" while the bar's keys run in order, else the command palette's key (#66).
    private var switchKeys: String {
        let count = min(model.barSpaceIDs.count, WorkspaceCommand.spaceCommands.count)
        let keys = WorkspaceCommand.spaceCommands.prefix(count).map(model.shortcut)
        guard count > 1, let first = keys.first, let last = keys.last,
              keys.enumerated().allSatisfy({ Set($1.modifiers) == Set(first.modifiers) && $1.key == String($0 + 1) })
        else { return InterfaceLanguage.format("%@ switch Space", model.shortcut(.commandPalette).label) }
        return InterfaceLanguage.format("%@ switch Space", "\(first.label)…\(last.label)")
    }
}

/// How long the active Space's session has run, from its first terminal opening (`SpaceRuntime.sessionStartedAt`).
/// Before a session starts it reads dashes.
private struct PilotSessionClock: View {
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let elapsed = space.sessionStartedAt.map { max(0, Int(timeline.date.timeIntervalSince($0))) }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                // A quiet label and a lit time, as the Track Mode panels set Last over 01:38.902 (study-v3).
                PilotLabel(text: InterfaceLanguage.text("Session"), size: 11, style: style)
                Text(verbatim: elapsed.map(Self.clock) ?? "--:--:--")
                    .font(PilotType.clock)
                    .foregroundStyle(elapsed == nil ? style.secondary : style.ink)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(InterfaceLanguage.text("Session time"))
            .accessibilityValue(elapsed.map(Self.spoken) ?? InterfaceLanguage.text("No session running"))
        }
    }

    static func clock(_ seconds: Int) -> String {
        String(format: "%02d:%02d:%02d", seconds / 3_600, seconds / 60 % 60, seconds % 60)
    }

    static func spoken(_ seconds: Int) -> String {
        let hours = seconds / 3_600, minutes = seconds / 60 % 60
        return hours > 0 ? "\(hours) hours \(minutes) minutes" : "\(minutes) minutes \(seconds % 60) seconds"
    }
}
