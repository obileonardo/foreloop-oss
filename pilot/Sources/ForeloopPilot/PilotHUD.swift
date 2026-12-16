import AppKit
import ForeloopCore
import SwiftUI

// The session, terminal and both scales share one bowed display. The wheel sits below the glass.
// Only the peripheral marks follow the curve. Terminal text and input stay on their original square grid.
struct PilotLayout: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    let width: CGFloat
    @State private var entrance: PilotEntrance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: PilotModel, style: WorkspaceStyle, width: CGFloat) {
        self.model = model
        self.style = style
        self.width = width
        // Unlit only when Roadster was just chosen and motion is allowed; otherwise it opens settled.
        let enters = model.pilotEntrancePending && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        _entrance = State(initialValue: enters ? PilotEntrance(glow: 0, fill: 0) : PilotEntrance())
    }

    private var showsInstruments: Bool { model.showSidebar && !model.showThemeInspector }
    private var browsing: Bool { model.page != nil }

    var body: some View {
        let roomy = PilotMetrics.isRoomy(width: width)
        let bow = min(50, max(22, width * 0.033))
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                PilotSessionBand(model: model, space: model.activeSpace, style: style, roomy: roomy, bow: bow)
                    .id(model.activeSpaceID)
                    .padding(.horizontal, Gap.inside)
                    .padding(.top, bow + Gap.hair)
                HStack(spacing: 0) {
                    if showsInstruments {
                        PilotQuotaTapes(model: model, style: style, roomy: roomy)
                            .id(model.activeSpaceID)
                            .frame(width: PilotMetrics.bankWidth(roomy: roomy))
                            .padding(.top, -bow * 0.69)
                            .padding(.bottom, bow * 0.5)
                    }
                    PilotRuledTerminal(model: model, space: model.activeSpace, style: style)
                        .padding(.leading, showsInstruments ? Gap.tight : style.gaps.group)
                        .padding(.trailing, showsInstruments ? Gap.close : style.gaps.group)
                        .padding(.top, Gap.tight)
                        .padding(.bottom, bow * 0.5 + Gap.tight)
                    if showsInstruments {
                        PilotContextTape(model: model, style: style)
                            .id(model.activeSpaceID)
                            .frame(width: PilotMetrics.bankWidth(roomy: roomy))
                            .padding(.top, -bow * 0.69)
                            .padding(.bottom, bow * 0.5)
                    }
                }
                .opacity(browsing ? 0 : 1)
                .behindWorkspaceModal(browsing)
            }
            .background {
                if !browsing {
                    PilotGlass(style: style, showsInstruments: showsInstruments, bow: bow)
                        .opacity(Light.half + 0.45 * entrance.glow)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .clipShape(PilotDisplay(bow: bow))
            .padding(.horizontal, Gap.close)
            .padding(.top, Gap.hair)
            Group {
                if !showsInstruments { CompactMeters(model: model, style: style) }
                PilotSpaceBar(model: model, style: style)
                    .frame(height: PilotMetrics.barHeight)
            }
            .opacity(browsing ? 0 : 1)
            .behindWorkspaceModal(browsing)
        }
        .overlay {
            // Over a page the display runs the full height, under the same header.
            Color.clear
                .anchorPreference(key: PageSlotKey.self, value: .bounds) { $0 }
                .padding(.top, bow + Gap.hair + PilotMetrics.sessionBandHeight + Gap.close)
                .padding(.horizontal, Gap.close)
                .padding(.bottom, Gap.close)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        .background {
            if browsing {
                PilotGlass(style: style, showsInstruments: false, bow: bow)
                    .clipShape(PilotDisplay(bow: bow))
                    .padding(.horizontal, Gap.close).padding(.top, Gap.hair).padding(.bottom, Gap.close)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .background(Color.black)
        .environment(\.pilotEntrance, entrance)
        .onAppear {
            guard model.pilotEntrancePending else { return }
            model.pilotEntrancePending = false
            guard entrance != PilotEntrance() else { return }
            if reduceMotion {
                entrance = PilotEntrance()
            } else {
                withAnimation(PilotMotion.glow) { entrance.glow = 1 }
                withAnimation(PilotMotion.fill) { entrance.fill = 1 }
            }
        }
    }
}

/// The reference surface curves around the viewer. Its upper edge dips more than
/// the lower one, so the instruments on the wings are taller than the centre.
struct PilotDisplay: Shape {
    let bow: CGFloat

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let depth = min(bow, h * 0.1)
        var p = Path()
        p.move(to: CGPoint(x: 4, y: 0))
        p.addQuadCurve(to: CGPoint(x: w - 4, y: 0), control: CGPoint(x: w / 2, y: depth * 2))
        p.addQuadCurve(to: CGPoint(x: w, y: 5), control: CGPoint(x: w, y: 0))
        p.addLine(to: CGPoint(x: w, y: h - depth * 0.5 - 5))
        p.addQuadCurve(to: CGPoint(x: w - 4, y: h - depth * 0.5),
                       control: CGPoint(x: w, y: h - depth * 0.5))
        p.addQuadCurve(to: CGPoint(x: 4, y: h - depth * 0.5),
                       control: CGPoint(x: w / 2, y: h + depth * 0.5))
        p.addQuadCurve(to: CGPoint(x: 0, y: h - depth * 0.5 - 5),
                       control: CGPoint(x: 0, y: h - depth * 0.5))
        p.addLine(to: CGPoint(x: 0, y: 5))
        p.addQuadCurve(to: CGPoint(x: 4, y: 0), control: .zero)
        p.closeSubpath()
        return p
    }
}

struct PilotGlass: View {
    let style: WorkspaceStyle
    let showsInstruments: Bool
    let bow: CGFloat
    var showsSessionRule = true
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        ZStack {
            PilotDisplay(bow: bow).fill(style.terminal)
            // The terminal is a live, unscaled surface. Keep the edge reflections out of its cells.
            if !opaque {
                HStack(spacing: 0) {
                    let lit = Gradient(colors: [style.ink.opacity(Light.faint), .clear])
                    let amount: CGFloat = showsInstruments ? 102 : 20
                    LinearGradient(gradient: lit, startPoint: .leading, endPoint: .trailing).frame(width: amount)
                    Spacer(minLength: 0)
                    LinearGradient(gradient: lit, startPoint: .trailing, endPoint: .leading).frame(width: amount)
                }
                .clipShape(PilotDisplay(bow: bow))
            }
            lines
        }
    }

    /// Every line follows the top or the bottom edge, so only those two strips are drawn.
    private var lines: some View {
        EdgeCanvas(depth: { _ in EdgeInsets(top: bow + 40, leading: 0, bottom: bow * 0.5 + 18, trailing: 0) }) { context, size in
            let w = size.width, h = size.height, mid = w / 2
            let ink = style.ink, red = style.signal
            context.clip(to: PilotDisplay(bow: bow).path(in: CGRect(origin: .zero, size: size)))
            func arc(_ y: CGFloat, _ rise: CGFloat, _ inset: CGFloat = 0) -> Path {
                let ratio = max(0, 1 - inset / mid)
                var p = Path()
                p.move(to: CGPoint(x: inset, y: y - rise * ratio * ratio))
                p.addQuadCurve(to: CGPoint(x: w - inset, y: y - rise * ratio * ratio),
                               control: CGPoint(x: mid, y: y + rise * ratio * ratio))
                return p
            }
            // A broad graphite lip catches light along the glass. The inner red line
            // follows the same contour as the project, Space and live readings.
            if !opaque {
                for i in 0..<16 {
                    let offset = CGFloat(i) * 2
                    let weight = pow(1 - Double(i) / 16, 2)
                    context.stroke(arc(bow + offset + 1, bow), with: .color(ink.opacity(0.127 * weight)), lineWidth: LineWeight.strong)
                    context.stroke(arc(h - offset * 0.45, bow * 0.5), with: .color(ink.opacity(0.07 * weight)), lineWidth: LineWeight.rule)
                }
            }
            let bright = contrast == .increased
            let crown = arc(bow + 1, bow)
            context.stroke(crown, with: .linearGradient(Gradient(colors: [ink.opacity(Light.low), ink.opacity(Light.faint),
                ink.opacity(Light.low), ink.opacity(Light.faint), ink.opacity(Light.low)]), startPoint: .zero, endPoint: CGPoint(x: w, y: 0)),
                lineWidth: bright ? LineWeight.strong : LineWeight.rule)
            if showsSessionRule {
                let rule = arc(bow + 35, bow * 0.96, 18)
                context.stroke(rule, with: .color(red.opacity(bright ? Light.full : Light.half)), lineWidth: LineWeight.rule)
                for end in [CGFloat.zero, 1] {
                    context.stroke(rule.trimmedPath(from: end == 0 ? 0 : 0.968, to: end == 0 ? 0.032 : 1),
                                   with: .color(red), lineWidth: LineWeight.strong)
                }
            }
            context.stroke(arc(h - 3, bow * 0.5, 9), with: .color(red.opacity(bright ? Light.full : Light.mid)), lineWidth: LineWeight.rule)
        }
    }
}

/// Roadster's sizes, from study B's measured spec (roadster-spec 11 B).
enum PilotMetrics {
    /// The session band under it.
    static let sessionBandHeight: CGFloat = 32
    /// The Space tabs, notched rule and session footer.
    static let barHeight: CGFloat = 112
    /// Width for the narrow instrument gallery in the Roadster probe.
    static let tapeWidth: CGFloat = 64
    /// Below this width the window is at or near its minimum: the columns narrow and the keys drop.
    static func isRoomy(width: CGFloat) -> Bool { width >= 1180 }
    /// Including 8 pt outside the glass per side, keep the original combined width of 236 or 220 pt.
    static func bankWidth(roomy: Bool) -> CGFloat { roomy ? 113 : 105 }

    /// Where a side panel (Projects, files, Looks) sits beside the HUD: flush with the bands, under the title bar.
    static func panelInsets(_ edge: Edge, height: CGFloat) -> EdgeInsets { EdgeInsets() }

    /// The dim behind a modal: the study's scrim, the ground at about two thirds.
    static func scrim(_ style: WorkspaceStyle) -> Color {
        style.isDark ? Color.black.opacity(Light.half) : Color(hex: style.pilot.ground).opacity(Light.strong)
    }
}

/// Expanded names and tabular data distinguish controls from measurements.
enum PilotType {
    /// The width every word is set at: SF Pro Expanded, Apple's own drawn wide width, as the car's face is extended
    /// (Elvis's pick, D-043). It replaces the standard width the typography pass (#45) settled on after synthetic
    /// stretching read as warped; Expanded is drawn, not stretched. This is the one place to change it.
    static let wordWidth: Font.Width = .expanded

    /// State words in capitals (RUNNING, SELECT, ACTIVE): standard-width SF Pro Semibold, never smaller than 10 pt.
    static func micro(_ size: CGFloat = 10) -> Font { .system(size: max(10, size), weight: .semibold) }
    /// A reading's label in title case (Project, Branch, Resets): SF Pro Regular, set in a quieter tone.
    static func label(_ size: CGFloat = 11.5) -> Font { .system(size: size, weight: .regular).width(wordWidth) }
    /// A reading's value when it is a word or a name (foreloop, Roadster, Midnight Glass): SF Pro Semibold.
    static func reading(_ size: CGFloat = 11.5, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight).width(wordWidth)
    }
    /// Titles and the Space's name: SF Pro Semibold or Bold.
    static func title(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight).width(wordWidth)
    }
    /// The Space tabs and Explore agents: SF Pro Medium, Semibold for the active one.
    static func tab(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight).width(wordWidth)
    }
    /// The session clock, set as the Track Mode lap times are (01:38.902): SF Pro Medium with tabular digits.
    static let clock: Font = .system(size: 17, weight: .medium).width(wordWidth).monospacedDigit()
    /// Values, ticks and readouts: crisp standard-width SF Mono with tabular digits.
    static func value(_ size: CGFloat = 12, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced).monospacedDigit()
    }
    static func body(_ size: CGFloat, weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }
}

/// The same roles at the scale's steps.
extension PilotType {
    private static func size(_ step: DesignScale.TypeStep) -> CGFloat { DesignScale.roadster.size(step) }
    static func micro(_ step: DesignScale.TypeStep) -> Font { micro(size(step)) }
    static func label(_ step: DesignScale.TypeStep) -> Font { label(size(step)) }
    static func reading(_ step: DesignScale.TypeStep, weight: Font.Weight = .semibold) -> Font { reading(size(step), weight: weight) }
    static func title(_ step: DesignScale.TypeStep, weight: Font.Weight = .semibold) -> Font { title(size(step), weight: weight) }
    static func tab(_ step: DesignScale.TypeStep, weight: Font.Weight = .medium) -> Font { tab(size(step), weight: weight) }
    static func value(_ step: DesignScale.TypeStep, weight: Font.Weight = .medium) -> Font { value(size(step), weight: weight) }
    static func body(_ step: DesignScale.TypeStep, weight: Font.Weight = .regular) -> Font { body(size(step), weight: weight) }
}

extension WorkspaceStyle {
    /// Roadster uses the same surfaces and measured contrast pairs in every Look.
    var pilot: PilotTones { .roadster }
    /// The dotted floor's micro-points: a quiet neutral below the rule.
    var pilotDot: Color { Color(hex: pilot.rule) }
}

/// The glass and indices fade in together when switching to Roadster.
/// Reduce Motion opens the settled state immediately.
enum PilotMotion {
    static let glow = WorkspaceMotion.enter(MotionStep.panel)
    static let fill = WorkspaceMotion.enter(MotionStep.menu).delay(0.04)
}

/// How far the entrance has come: 0 before it starts, 1 when settled (and always 1 outside it).
struct PilotEntrance: Equatable {
    var glow: Double = 1
    var fill: Double = 1
}

private struct PilotEntranceKey: EnvironmentKey {
    static let defaultValue = PilotEntrance()
}

extension EnvironmentValues {
    var pilotEntrance: PilotEntrance {
        get { self[PilotEntranceKey.self] }
        set { self[PilotEntranceKey.self] = newValue }
    }
}

/// A micro label: standard-width capitals tracked cleanly, as SELECT and ACTIVE sit over names in the Roadster frames.
/// Callers give it a VoiceOver name through the element it belongs to.
struct PilotKey: View {
    let text: String
    let color: Color
    var size: CGFloat = 10

    var body: some View {
        let effective = max(10, size)
        Text(verbatim: text.uppercased())
            .font(PilotType.micro(effective))
            .tracking(effective * 0.1)
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
    }
}

/// A reading's label in title case, as the Roadster labels Brake, Regen and Charge Limit: regular, in
/// the secondary tone so the value beside it carries the weight. Callers give it a VoiceOver name through the element
/// it belongs to.
struct PilotLabel: View {
    let text: String
    var color: Color?
    var size: CGFloat = 11.5
    let style: WorkspaceStyle

    var body: some View {
        Text(verbatim: text)
            .font(PilotType.label(size))
            .foregroundStyle(color ?? style.secondary)
            .lineLimit(1)
            .fixedSize()
    }
}

/// The separator between readings in a band: a small square, as the Roadster sets between P R N D and the charge, at
/// about a quarter of the type's cap height (study-v3: 9 px beside a 34 px cap). Decorative: VoiceOver reads each
/// reading on its own.
struct PilotDot: View {
    let style: WorkspaceStyle
    var spacing: CGFloat = Gap.inside
    @Environment(\.displayScale) private var scale

    var body: some View {
        let side = max(1, (2.5 * scale).rounded()) / max(1, scale)
        Rectangle()
            .fill(style.secondary)
            .frame(width: side, height: side)
            .padding(.horizontal, spacing)
            .accessibilityHidden(true)
    }
}
