import AppKit
import ForeloopCore
import GhosttyTerminal
import SwiftUI

// Silo's shared visual primitives (D-036, D-037, #38): theme-aware phosphor palettes, CRT glass and drafting optics,
// razor-sharp vector typography, square 0 pt borders and double rules, diamond rails, drive platter emblems,
// two-tone focus rings, and square in-window Layout / Theme popovers.

/// Where the Silo CRT glass sits, so its scanlines, vignette and faint sheen can be laid over the AppKit terminal.
struct SiloGlassKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if let next = nextValue() { value = next }
    }
}

/// Resolved SwiftUI colours for the active Silo theme.
struct SiloColors: Equatable {
    let theme: SiloTheme
    let tokens: SiloPaletteTokens

    init(_ theme: SiloTheme = .relicRegister) {
        self.theme = theme
        self.tokens = SiloPalette.tokens(for: theme)
    }

    var ground: Color { Color(hex: tokens.ground) }
    var glassEdge: Color { Color(hex: tokens.glassEdge) }
    var glassCentre: Color { Color(hex: tokens.glassCentre) }
    var housingTop: Color { Color(hex: tokens.housingTop) }
    var housingBottom: Color { Color(hex: tokens.housingBottom) }
    var panel: Color { Color(hex: tokens.panel) }
    var bandFill: Color { Color(hex: tokens.bandFill) }
    var bandInactive: Color { Color(hex: tokens.bandInactive) }
    var halo: Color { Color(hex: tokens.halo) }
    var ink: Color { Color(hex: tokens.ink) }
    var dim: Color { Color(hex: tokens.dim) }
    var rule: Color { Color(hex: tokens.rule) }
    var plate: Color { Color(hex: tokens.plate) }
    var plateTop: Color { Color(hex: tokens.plateTop) }
    var plateBottom: Color { Color(hex: tokens.plateBottom) }
    var plate2: Color { Color(hex: tokens.plate2) }
    var plate2Top: Color { Color(hex: tokens.plate2Top) }
    var plate2Bottom: Color { Color(hex: tokens.plate2Bottom) }
    var plateDim: Color { Color(hex: tokens.plateDim) }
    var plateHover: Color { Color(hex: tokens.plateHover) }
    var select: Color { Color(hex: tokens.select) }
    var selectFill: Color { Color(hex: tokens.selectFill) }
    var wait: Color { Color(hex: tokens.wait) }
    var focus: Color { Color(hex: tokens.focus) }
    var alert: Color { Color(hex: tokens.alert) }
    var barBright: Color { Color(hex: tokens.barBright) }
    var barTrack: Color { Color(hex: tokens.barTrack) }
}

private struct SiloThemeKey: EnvironmentKey {
    static let defaultValue: SiloTheme = .relicRegister
}

extension EnvironmentValues {
    var siloTheme: SiloTheme {
        get { self[SiloThemeKey.self] }
        set { self[SiloThemeKey.self] = newValue }
    }

    var siloColors: SiloColors {
        SiloColors(siloTheme)
    }
}

/// Convenience default Relic palette accessor for specimens and defaults.
enum SiloInk {
    static func colors(for theme: SiloTheme) -> SiloColors { SiloColors(theme) }
    static var ground: Color { Color(hex: SiloPalette.ground) }
    static var panel: Color { Color(hex: SiloPalette.panel) }
    static var bandFill: Color { Color(hex: SiloPalette.bandFill) }
    static var bandInactive: Color { Color(hex: SiloPalette.bandInactive) }
    static var halo: Color { Color(hex: SiloPalette.halo) }
    static var ink: Color { Color(hex: SiloPalette.ink) }
    static var dim: Color { Color(hex: SiloPalette.dim) }
    static var rule: Color { Color(hex: SiloPalette.rule) }
    static var plate: Color { Color(hex: SiloPalette.plate) }
    static var plate2: Color { Color(hex: SiloPalette.plate2) }
    static var plateHover: Color { Color(hex: SiloPalette.plateHover) }
    static var select: Color { Color(hex: SiloPalette.select) }
    static var selectFill: Color { Color(hex: SiloPalette.selectFill) }
    static var wait: Color { Color(hex: SiloPalette.wait) }
    static var focus: Color { Color(hex: SiloPalette.focus) }
    static var alert: Color { Color(hex: SiloPalette.alert) }
}

/// The glowing CRT glass behind the One Silo screen (D-058): inset with subtle CRT corners inside the dark console
/// housing, carrying radial phosphor depth and faint scanlines behind chrome and terminal text.
struct SiloCRTGlass: View {
    var theme: SiloTheme = .relicRegister
    var cornerRadius: CGFloat = 16
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let colors = SiloColors(theme)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            if contrast == .increased {
                colors.ground
            } else {
                EllipticalGradient(
                    colors: [colors.glassCentre, colors.glassEdge],
                    center: UnitPoint(x: 0.50, y: 0.44),
                    startRadiusFraction: 0.0,
                    endRadiusFraction: 0.84
                )
            }
            if contrast != .increased && !reduceTransparency {
                Canvas { context, size in
                    var y: CGFloat = 0
                    while y < size.height {
                        context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 0.5)),
                                     with: .color(.black.opacity(0.085)))
                        y += 2.5
                    }
                }
            }
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(colors.rule.opacity(contrast == .increased ? 0.85 : 0.34), lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}

/// Laid over the Silo CRT glass, the terminal included: subtle outer corner vignette, faint top-left glass sheen, and
/// a soft dark inner recess matching the CRT aperture corners. Never takes a click, and steps back for Increase
/// Contrast and Reduce Transparency.
struct SiloGlassOverlay: View {
    var theme: SiloTheme = .relicRegister
    var cornerRadius: CGFloat = 16
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let colors = SiloColors(theme)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            if contrast != .increased {
                EllipticalGradient(
                    gradient: Gradient(stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .clear, location: 0.66),
                        .init(color: .black.opacity(0.28), location: 1.0),
                    ]),
                    center: .center,
                    startRadiusFraction: 0,
                    endRadiusFraction: 0.84
                )
            }
            if !reduceTransparency && contrast != .increased {
                EllipticalGradient(
                    colors: [colors.ink.opacity(0.03), .clear],
                    center: UnitPoint(x: 0.24, y: 0.06),
                    startRadiusFraction: 0,
                    endRadiusFraction: 0.42
                )
            }
            // Soft dark inner recess where the curved CRT glass meets the dark console housing.
            shape.stroke(.black.opacity(0.55), lineWidth: 10).blur(radius: 6)
            shape.strokeBorder(colors.rule.opacity(contrast == .increased ? 0.85 : 0.26), lineWidth: 1)
        }
        .clipShape(shape)
        .drawingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// How bright a lit plate is. The Relic Database lights its three plates at three levels: the side plate brightest, the
/// middle one a step dimmer, the far plate palest (D-042).
enum SiloPlateLevel {
    case bright, dim, pale
}

/// Deep luminous phosphor header band (`r2-silo-window-cryo-schematic`, D-066): rich emerald-slate CRT fill with
/// crisp top phosphor highlight, subtle film grain and a ruled foot line so large title bands (Terminal, Instruments,
/// Looks, Settings, Layout) live optically inside the CRT glass instead of slapping bright grey slabs over it.
struct SiloHeaderBandFill: View {
    var active: Bool = true
    var theme: SiloTheme? = nil
    @Environment(\.siloTheme) private var envTheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let colors = SiloColors(theme ?? envTheme)
        (active ? colors.bandFill : colors.bandInactive)
            .overlay {
                if contrast != .increased {
                    LinearGradient(
                        colors: [colors.rule.opacity(active ? 0.18 : 0.06), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(active ? colors.rule.opacity(0.75) : colors.rule.opacity(0.32))
                    .frame(height: 1)
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(active ? colors.rule.opacity(0.85) : colors.rule.opacity(0.42))
                    .frame(height: 1)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A lit plate: one flat phosphor fill with fine film grain, as the show's plates are, a darker foot line and a soft
/// halo on the rectangle itself (never rasterizing foreground text). Increase Contrast keeps the flat fill only.
struct SiloPlateFill: View {
    var level: SiloPlateLevel = .bright
    var theme: SiloTheme? = nil
    @Environment(\.siloTheme) private var envTheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(secondary: Bool = false, theme: SiloTheme? = nil) {
        self.level = secondary ? .pale : .bright
        self.theme = theme
    }

    init(level: SiloPlateLevel, theme: SiloTheme? = nil) {
        self.level = level
        self.theme = theme
    }

    var body: some View {
        let colors = SiloColors(theme ?? envTheme)
        let flat = switch level {
        case .bright: colors.plate
        case .dim: colors.plateDim
        case .pale: colors.plate2
        }
        flat
            .overlay {
                if contrast != .increased { SiloGrain(dark: colors.ground, light: colors.ink) }
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(colors.ground.opacity(0.22)).frame(height: 1)
            }
            .shadow(color: contrast == .increased ? .clear : colors.halo.opacity(0.24), radius: 4, y: 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Fine, fixed film grain: the same specks every time, so nothing shimmers when a plate redraws.
struct SiloGrain: View {
    let dark: Color
    let light: Color

    var body: some View {
        Canvas { context, size in
            var seed: UInt32 = 0x5EED_1234
            func next() -> CGFloat {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                return CGFloat(seed >> 8) / CGFloat(1 << 24)
            }
            let count = Int(size.width * size.height / 9)
            var darkSpecks = Path()
            var lightSpecks = Path()
            for index in 0..<count {
                let speck = CGRect(x: next() * size.width, y: next() * size.height, width: 0.75, height: 0.75)
                if index.isMultiple(of: 3) { lightSpecks.addRect(speck) } else { darkSpecks.addRect(speck) }
            }
            context.fill(darkSpecks, with: .color(dark.opacity(0.10)))
            context.fill(lightSpecks, with: .color(light.opacity(0.12)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The drive's standby fill: a fine 45-degree hatch for a panel or bar with nothing to show yet.
struct SiloHatch: View {
    var pitch: CGFloat = 4
    var opacity: Double = 0.28
    @Environment(\.siloColors) private var colors

    var body: some View {
        Canvas { context, size in
            var lines = Path()
            var x = -size.height
            while x < size.width {
                lines.move(to: CGPoint(x: x, y: size.height))
                lines.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += pitch
            }
            context.stroke(lines, with: .color(colors.rule.opacity(opacity)), lineWidth: 0.6)
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Crisp vector typography helpers for Silo. Never rasterized, never distorted by tight vertical boxes or mismatched
/// scale factors. Expanded width is reserved strictly for hero titles and wordmarks (>= 12.5 pt) where it reads clean.
enum SiloType {
    static let hasSilom = NSFont(name: "Silom", size: 13) != nil

    /// Hero display titles and wordmarks (>= 12.5 pt): crisp expanded SF Pro.
    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: max(12, size), weight: weight).width(.expanded)
    }

    /// Small technical labels and keys (9-11.5 pt): crisp native SF Pro without stretched-stroke distortion.
    static func label(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: max(9, size), weight: weight)
    }

    /// Space and register names: Silom squared caps at optical >= 11.5 pt, falling back to bold SF Mono.
    static func name(_ size: CGFloat, theme: SiloTheme = .relicRegister) -> Font {
        _ = theme
        let clamped = max(11.5, size)
        return hasSilom ? .custom("Silom", fixedSize: clamped)
            : .system(size: clamped, weight: .bold, design: .monospaced)
    }

    /// Condensed tabular digits for the title bar live clock and reset countdown boxes.
    static func clock(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: max(12, size), weight: weight).width(.condensed).monospacedDigit()
    }

    /// Values, paths, telemetry readouts and terminal metadata: razor-sharp SF Mono with tabular digits.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: max(9, size), weight: weight, design: .monospaced)
    }
}

/// Words in Silo's capitals, read by VoiceOver as written.
struct SiloCaps: View {
    let text: String
    let font: Font
    var tracking: CGFloat = 0

    init(_ text: String, font: Font, tracking: CGFloat = 0) {
        self.text = text
        self.font = font
        self.tracking = tracking
    }

    var body: some View {
        Text(verbatim: text.uppercased())
            .font(font)
            .tracking(tracking)
            .lineLimit(1)
            .accessibilityLabel(text)
    }
}

/// The PACT panes' header mark before a name: `+/--`.
struct SiloPaneMark: View {
    var color: Color? = nil
    @Environment(\.siloColors) private var colors

    var body: some View {
        Text(verbatim: "+/--")
            .font(SiloType.mono(10.5, .semibold))
            .foregroundStyle(color ?? colors.dim)
            .accessibilityHidden(true)
    }
}

/// How a line is drawn: solid, or dashed and dotted to carry a state by form.
extension SiloTileState.Outline {
    func stroke(_ width: CGFloat) -> StrokeStyle {
        switch self {
        case .solid: StrokeStyle(lineWidth: width)
        case .dashed: StrokeStyle(lineWidth: width, dash: [5, 3])
        case .dotted: StrokeStyle(lineWidth: width, dash: [1.5, 2.5])
        }
    }
}

extension SiloTileState.Glyph {
    var icon: WorkspaceIcon {
        switch self {
        case .clock: .clock
        case .alert: .alert
        case .download: .download
        }
    }
}

extension View {
    /// A pure square 0 pt outline of `width` inside the view's edge, in a state's form.
    func siloOutline(_ color: Color, width: CGFloat = 1.25, form: SiloTileState.Outline = .solid) -> some View {
        overlay {
            Rectangle().inset(by: width / 2).stroke(color, style: form.stroke(width))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// Silo's architectural double rule around a panel: a crisp 1.25 pt outer rule, a 3 pt gap and a delicate
    /// 0.75 pt inner hairline, with optional recessed panel glass behind the contents.
    func siloDoubleOutline(_ color: Color? = nil, filled: Bool = false, theme: SiloTheme? = nil) -> some View {
        modifier(SiloDoubleOutlineModifier(color: color, filled: filled, explicitTheme: theme))
    }

    /// The drive's selection: a double outline, two thin lines with a hairline gap, around an unchanged tile (D-042).
    /// Selection is carried by the form, not only the colour, so it still reads in Increase Contrast.
    func siloSelectionOutline(_ shown: Bool, color: Color, form: SiloTileState.Outline = .solid) -> some View {
        overlay {
            if shown {
                ZStack {
                    Rectangle().inset(by: 0.625).stroke(color, style: form.stroke(1.25))
                    Rectangle().inset(by: 3.5).stroke(color.opacity(0.85), style: form.stroke(1))
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }

    /// Silo's keyboard focus ring: the focus colour outside a ground-coloured line, so it holds 3:1 on the ground and on
    /// a lit plate alike. Pure square 0 pt corners.
    func siloFocusRing(_ shown: Bool, outset: CGFloat = 3, theme: SiloTheme? = nil) -> some View {
        modifier(SiloFocusRingOverlayModifier(shown: shown, outset: outset, explicitTheme: theme))
    }
}

private struct SiloDoubleOutlineModifier: ViewModifier {
    let color: Color?
    let filled: Bool
    let explicitTheme: SiloTheme?
    @Environment(\.siloTheme) private var envTheme

    func body(content: Content) -> some View {
        let colors = SiloColors(explicitTheme ?? envTheme)
        let ruleColor = color ?? colors.rule
        content
            .background {
                if filled {
                    colors.panel.opacity(0.84).accessibilityHidden(true)
                }
            }
            .overlay {
                ZStack {
                    Rectangle().strokeBorder(ruleColor, lineWidth: 1.25)
                    Rectangle().strokeBorder(ruleColor.opacity(0.45), lineWidth: 0.75).padding(3.5)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}

private struct SiloFocusRingOverlayModifier: ViewModifier {
    let shown: Bool
    let outset: CGFloat
    let explicitTheme: SiloTheme?
    @Environment(\.siloTheme) private var envTheme

    func body(content: Content) -> some View {
        let colors = SiloColors(explicitTheme ?? envTheme)
        content.overlay {
            if shown {
                ZStack {
                    Rectangle().inset(by: -outset).strokeBorder(colors.focus, lineWidth: 1.5)
                    Rectangle().inset(by: -outset + 1.5).strokeBorder(colors.ground, lineWidth: 1)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

/// A crisp horizontal double rule: the PACT header's and the terminal's foot.
struct SiloDoubleRule: View {
    var color: Color? = nil
    @Environment(\.siloColors) private var colors

    var body: some View {
        let c = color ?? colors.rule
        VStack(spacing: 2) {
            Rectangle().fill(c).frame(height: 1)
            Rectangle().fill(c.opacity(0.45)).frame(height: 0.75)
        }
        .accessibilityHidden(true)
    }
}

/// The Relic Database's fine dotted telemetry matrix strip, run subtly below the title bar plates.
struct SiloTelemetryRule: View {
    @Environment(\.siloColors) private var colors

    var body: some View {
        Canvas { context, size in
            var x: CGFloat = 0
            while x < size.width {
                context.fill(Path(CGRect(x: x, y: 0, width: 2, height: 1)), with: .color(colors.rule.opacity(0.38)))
                context.fill(Path(CGRect(x: x + 2, y: 2, width: 2, height: 1)), with: .color(colors.rule.opacity(0.22)))
                x += 5
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

/// The drive's scroll rail (drive-3b, sims-6, the Relic results): an X-lattice of dots, two dotted diagonals crossing
/// every `step` points so the column reads as a chain of small diamonds, capped with arrowheads.
struct SiloDiamondRail: View {
    var color: Color? = nil
    var brightColor: Color? = nil
    var step: CGFloat = 7
    var showArrows: Bool = true
    @Environment(\.siloColors) private var colors

    var body: some View {
        let dotColor = color ?? colors.rule.opacity(0.75)
        let accent = brightColor ?? colors.ink
        Canvas { context, size in
            let cx = size.width / 2
            let topMargin: CGFloat = showArrows ? 10 : 4
            let bottomMargin: CGFloat = showArrows ? 10 : 4
            guard size.height > topMargin + bottomMargin + 4 else { return }

            if showArrows {
                var topArrow = Path()
                topArrow.move(to: CGPoint(x: cx, y: 2))
                topArrow.addLine(to: CGPoint(x: cx + 3, y: 6.5))
                topArrow.addLine(to: CGPoint(x: cx - 3, y: 6.5))
                topArrow.closeSubpath()
                context.fill(topArrow, with: .color(accent.opacity(0.85)))

                var botArrow = Path()
                botArrow.move(to: CGPoint(x: cx, y: size.height - 2))
                botArrow.addLine(to: CGPoint(x: cx + 3, y: size.height - 6.5))
                botArrow.addLine(to: CGPoint(x: cx - 3, y: size.height - 6.5))
                botArrow.closeSubpath()
                context.fill(botArrow, with: .color(accent.opacity(0.85)))
            }

            let half = min(3, size.width / 2 - 1)
            let dot: CGFloat = 1.1
            let perCell = max(2, Int((step / 2.4).rounded()))
            var dots = Path()
            var y = topMargin
            let end = size.height - bottomMargin
            while y + step <= end {
                // Dots about 2.4 pt apart down each diagonal; the shared ends join the cells into one lattice.
                for i in 0..<perCell {
                    let t = CGFloat(i) / CGFloat(perCell)
                    let yy = y + step * t
                    dots.addRect(CGRect(x: cx - half + 2 * half * t - dot / 2, y: yy - dot / 2, width: dot, height: dot))
                    dots.addRect(CGRect(x: cx + half - 2 * half * t - dot / 2, y: yy - dot / 2, width: dot, height: dot))
                }
                y += step
            }
            dots.addRect(CGRect(x: cx - half - dot / 2, y: y - dot / 2, width: dot, height: dot))
            dots.addRect(CGRect(x: cx + half - dot / 2, y: y - dot / 2, width: dot, height: dot))
            context.fill(dots, with: .color(dotColor))
        }
        .accessibilityHidden(true)
    }
}

/// The terminal's row gutter: sparse row numbers in the label ink beside the terminal, every fifth row, in four digits
/// (Relic, after the drive's output pane) or two (PACT). Rows sit where the engine draws them: its surface at the
/// bottom of the well and its cells the Look's padding in from the top.
struct SiloRowGutter: View {
    let terminal: TerminalViewState?
    let digits: Int
    let padding: CGFloat

    var body: some View {
        if let terminal {
            SiloRowGutterObserved(terminal: terminal, digits: digits, padding: padding)
        } else {
            Color.clear.accessibilityHidden(true)
        }
    }
}

private struct SiloRowGutterObserved: View {
    @ObservedObject var terminal: TerminalViewState
    let digits: Int
    let padding: CGFloat
    @Environment(\.displayScale) private var scale
    @Environment(\.siloColors) private var colors

    var body: some View {
        let metrics = terminal.surfaceSize
        Canvas { context, size in
            guard let metrics, scale > 0, metrics.cellHeightPixels > 0, metrics.rows > 0 else { return }
            let cellHeight = CGFloat(metrics.cellHeightPixels) / scale
            let surfaceHeight = min(size.height, CGFloat(metrics.heightPixels) / scale)
            let originY = size.height - surfaceHeight + padding
            for row in stride(from: 5, through: Int(metrics.rows), by: 5) {
                let y = originY + (CGFloat(row) - 0.5) * cellHeight
                guard y > 4, y < size.height - 4 else { continue }
                let number = String(repeating: "0", count: max(0, digits - String(row).count)) + String(row)
                let label = Text(verbatim: number).font(SiloType.mono(9, .medium)).foregroundStyle(colors.dim)
                context.draw(label, at: CGPoint(x: size.width - 4, y: y), anchor: .trailing)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Authentic outlined hard-drive platter emblem from `06-silo-sims-6` and `08-silo-drive-3a`:
/// square drive casing with 4 corner mounting screws, a platter with two opposite quadrants filled, a central hub and
/// a slot at the foot. Square corners (D-036) where the show rounds them.
struct SiloDrivePlatterEmblem: View {
    var color: Color? = nil
    var accent: Color? = nil
    @Environment(\.siloColors) private var colors

    var body: some View {
        let stroke = color ?? colors.ink
        let fillAccent = accent ?? colors.plate
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1.5, dy: 1.5)
            context.stroke(Path(rect), with: .color(stroke), lineWidth: 1.25)

            // 4 corner mounting screws
            let inset: CGFloat = 4.5
            let dotSize: CGFloat = 2.0
            for pt in [
                CGPoint(x: rect.minX + inset, y: rect.minY + inset),
                CGPoint(x: rect.maxX - inset, y: rect.minY + inset),
                CGPoint(x: rect.minX + inset, y: rect.maxY - inset),
                CGPoint(x: rect.maxX - inset, y: rect.maxY - inset),
            ] {
                context.fill(Path(CGRect(x: pt.x - dotSize / 2, y: pt.y - dotSize / 2, width: dotSize, height: dotSize)),
                             with: .color(stroke.opacity(0.85)))
            }

            // Platter disk (upper-centred circle)
            let platterRadius = min(rect.width, rect.height) * 0.34
            let center = CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.44)
            let platterRect = CGRect(x: center.x - platterRadius, y: center.y - platterRadius,
                                     width: platterRadius * 2, height: platterRadius * 2)
            context.fill(Path(ellipseIn: platterRect), with: .color(fillAccent.opacity(0.22)))
            context.stroke(Path(ellipseIn: platterRect), with: .color(stroke), lineWidth: 1.2)

            // Spindle hub
            let hubRadius = platterRadius * 0.34
            let hubRect = CGRect(x: center.x - hubRadius, y: center.y - hubRadius,
                                 width: hubRadius * 2, height: hubRadius * 2)
            context.fill(Path(ellipseIn: hubRect), with: .color(colors.ground))
            context.stroke(Path(ellipseIn: hubRect), with: .color(stroke), lineWidth: 1.1)

            // Two opposite platter quadrants filled, as the PACT disk emblem draws them (sims-6)
            for startDegrees in [-90.0, 90.0] {
                var wedge = Path()
                wedge.move(to: center)
                wedge.addArc(center: center, radius: platterRadius - 1.6, startAngle: .degrees(startDegrees),
                             endAngle: .degrees(startDegrees + 90), clockwise: false)
                wedge.closeSubpath()
                context.fill(wedge, with: .color(stroke.opacity(0.85)))
            }
            context.fill(Path(ellipseIn: hubRect.insetBy(dx: -1, dy: -1)), with: .color(colors.ground))
            context.stroke(Path(ellipseIn: hubRect), with: .color(stroke), lineWidth: 1.1)

            // Bottom base notch
            let slotWidth = rect.width * 0.24
            let slotRect = CGRect(x: rect.midX - slotWidth / 2, y: rect.maxY - 6, width: slotWidth, height: 3)
            context.stroke(Path(slotRect), with: .color(stroke.opacity(0.7)), lineWidth: 0.9)
        }
        .accessibilityHidden(true)
    }
}

/// Fine corner registration ticks inside recessed Silo emblems.
struct SiloCornerTicks: View {
    let color: Color
    let length: CGFloat

    var body: some View {
        Canvas { context, size in
            var path = Path()
            let w = size.width
            let h = size.height
            let l = length
            path.move(to: CGPoint(x: 0, y: l)); path.addLine(to: .zero); path.addLine(to: CGPoint(x: l, y: 0))
            path.move(to: CGPoint(x: w - l, y: 0)); path.addLine(to: CGPoint(x: w, y: 0)); path.addLine(to: CGPoint(x: w, y: l))
            path.move(to: CGPoint(x: 0, y: h - l)); path.addLine(to: CGPoint(x: 0, y: h)); path.addLine(to: CGPoint(x: l, y: h))
            path.move(to: CGPoint(x: w - l, y: h)); path.addLine(to: CGPoint(x: w, y: h)); path.addLine(to: CGPoint(x: w, y: h - l))
            context.stroke(path, with: .color(color), lineWidth: 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A pane header in the PACT style: `+/-- NAME` with a dim count on the right, over a double rule.
struct SiloPaneHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing
    @Environment(\.siloColors) private var colors

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 7) {
                SiloPaneMark()
                SiloCaps(title, font: SiloType.mono(10.5, .semibold), tracking: 1.1)
                    .foregroundStyle(colors.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 6)
                trailing
                    .font(SiloType.mono(10, .medium))
                    .foregroundStyle(colors.dim)
            }
            .frame(height: 18)
            SiloDoubleRule()
        }
    }
}

/// A button whose whole face Silo draws, with its own square focus ring: it reports hover and focus to the face.
struct SiloButton<Face: View>: View {
    let action: () -> Void
    @ViewBuilder var face: (_ hovered: Bool, _ pressed: Bool, _ focused: Bool) -> Face
    @State private var hovered = false
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) { EmptyView() }
            .buttonStyle(SiloFaceStyle(hovered: hovered, focused: focused, face: face))
            .focused($focused)
            .focusEffectDisabled()
            .onHover { hovered = $0 }
    }
}

private struct SiloFaceStyle<Face: View>: ButtonStyle {
    let hovered: Bool
    let focused: Bool
    let face: (Bool, Bool, Bool) -> Face

    func makeBody(configuration: Configuration) -> some View {
        face(hovered, configuration.isPressed, focused).contentShape(Rectangle())
    }
}

// MARK: - Square in-window Silo popovers (0 pt corners, D-036)

/// In-window square Silo dropdown popover for Layout selection, anchored directly beneath `02 LAYOUT`.
struct SiloPopoverHost: View {
    @ObservedObject var model: PilotModel
    let popover: PilotModel.SiloPopover
    let theme: SiloTheme
    let topInset: CGFloat
    var anchorX: CGFloat? = nil
    @Environment(\.colorSchemeContrast) private var contrast
    @FocusState private var focusedLayout: WorkspaceLayout?
    @State private var hoveredLayout: WorkspaceLayout?

    var body: some View {
        let colors = SiloColors(theme)
        GeometryReader { geometry in
            let width: CGFloat = 332
            let leading = min(max(12, anchorX ?? 420), max(12, geometry.size.width - width - 12))
            ZStack(alignment: .topLeading) {
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 0) {
                    popoverHeader(colors: colors)
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(WorkspaceLayout.allCases) { layout in
                            layoutRow(layout, colors: colors)
                        }
                    }
                    .padding(8)
                }
                .frame(width: width)
                .background {
                    Rectangle()
                        .fill(colors.ground)
                        .shadow(color: contrast == .increased ? .clear : colors.halo.opacity(0.18), radius: 12)
                        .shadow(color: .black.opacity(0.62), radius: 18, y: 10)
                }
                .siloDoubleOutline(colors.rule, theme: theme)
                .background {
                    PickerBackdrop(placement: .behindLayoutList, dismiss: dismiss)
                        .accessibilityHidden(true)
                }
                .padding(.top, topInset + 4)
                .padding(.leading, leading)
                .environment(\.siloTheme, theme)
                .onAppear { focusedLayout = model.workspaceLayout }
                .onMoveCommand { direction in
                    let layouts = WorkspaceLayout.allCases
                    guard let index = layouts.firstIndex(of: focusedLayout ?? model.workspaceLayout) else { return }
                    switch direction {
                    case .up: focusedLayout = layouts[(index - 1 + layouts.count) % layouts.count]
                    case .down: focusedLayout = layouts[(index + 1) % layouts.count]
                    default: break
                    }
                }
                .onKeyPress(.return) {
                    select(focusedLayout ?? model.workspaceLayout)
                    return .handled
                }
                .onExitCommand(perform: dismiss)
                .background {
                    Button("Close Layout Menu", action: dismiss)
                        .keyboardShortcut(.cancelAction)
                        .opacity(0)
                        .frame(width: 0, height: 0)
                        .focusable(false)
                        .accessibilityHidden(true)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Layout picker")
                .accessibilityAddTraits(.isModal)
            }
        }
    }

    private func dismiss() {
        guard model.siloPopover != nil else { return }
        InterfaceSounds.shared.play(.dismissPicker)
        model.siloPopover = nil
    }

    private func select(_ layout: WorkspaceLayout) {
        if layout == model.workspaceLayout { dismiss() }
        else { model.selectLayout(layout) }
    }

    private func popoverHeader(colors: SiloColors) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: "+/--")
                .font(SiloType.mono(10, .bold))
                .foregroundStyle(colors.dim)
                .accessibilityHidden(true)
            Text(verbatim: InterfaceLanguage.text("Layout").uppercased())
                .font(SiloType.label(10, .bold))
                .tracking(1.5)
                .foregroundStyle(colors.ink)
            Spacer(minLength: 4)
            Text(verbatim: "ESC")
                .font(SiloType.mono(9.5, .semibold))
                .foregroundStyle(colors.dim)
        }
        .padding(.horizontal, 10)
        .frame(height: 31)
        .background { SiloHeaderBandFill(theme: theme) }
    }

    private func layoutRow(_ layout: WorkspaceLayout, colors: SiloColors) -> some View {
        let selected = model.workspaceLayout == layout
        let face = SiloFaceStyle(hovered: hoveredLayout == layout, focused: focusedLayout == layout) { hovered, pressed, focused in
            HStack(spacing: 10) {
                ZStack {
                    Rectangle()
                        .fill(selected ? colors.bandFill : colors.panel)
                        .frame(width: 26, height: 26)
                        .siloOutline(selected ? colors.rule.opacity(0.85) : colors.rule.opacity(0.38), width: 1)
                    ThemeLogoMark(
                        layout: layout,
                        color: selected ? colors.ink : hovered ? colors.ink : colors.dim,
                        secondary: colors.rule.opacity(0.75),
                        size: 16
                    )
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: layout.name.uppercased())
                        .font(SiloType.mono(11, selected ? .bold : .semibold))
                        .tracking(0.8)
                        .foregroundStyle(selected || hovered ? colors.ink : colors.ink.opacity(0.86))
                    Text(verbatim: layoutCaption(layout))
                        .font(SiloType.mono(9.5, .regular))
                        .foregroundStyle(colors.dim)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if selected {
                    HStack(spacing: 4) {
                        Rectangle()
                            .fill(colors.ink)
                            .frame(width: 4, height: 4)
                            .accessibilityHidden(true)
                        Text(verbatim: InterfaceLanguage.text("Active").uppercased())
                            .font(SiloType.mono(8.5, .semibold))
                            .tracking(0.8)
                    }
                    .foregroundStyle(colors.ink)
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(colors.bandFill)
                    .siloOutline(colors.rule.opacity(0.8), width: 1)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 9)
            .background(
                pressed ? colors.bandFill
                    : selected ? colors.selectFill
                    : hovered ? colors.panel.opacity(0.85) : colors.ground
            )
            .overlay(alignment: .leading) {
                if selected {
                    Rectangle()
                        .fill(colors.ink.opacity(0.85))
                        .frame(width: 2)
                        .accessibilityHidden(true)
                }
            }
            .siloOutline(
                selected ? colors.rule.opacity(0.85) : hovered ? colors.rule.opacity(0.65) : colors.rule.opacity(0.28),
                width: 1
            )
            .siloFocusRing(focused, outset: 2, theme: theme)
        }
        // The menu owns one focus binding per row. A second binding inside SiloButton
        // would compete with the cursor when the keyboard moves between layouts.
        return Button(action: { select(layout) }) { EmptyView() }
            .buttonStyle(face)
            .focusable()
            .focusEffectDisabled()
            .focused($focusedLayout, equals: layout)
            .onHover { over in
                if over { hoveredLayout = layout }
                else if hoveredLayout == layout { hoveredLayout = nil }
            }
            .accessibilityLabel("Layout: \(layout.name)")
            .accessibilityIdentifier("layout.option." + layout.rawValue)
            .accessibilityValue(InterfaceLanguage.text(selected ? "Active" : "Select"))
            .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func layoutCaption(_ layout: WorkspaceLayout) -> String {
        switch layout {
        case .workstation: "Control panel"
        case .silo: "CRT console and register"
        case .severance: "MDR CRT terminal"
        case .roadster: "Pilot HUD tapes"
        }
    }
}
