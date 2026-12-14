import ForeloopCore
import GhosttyTerminal
import SwiftUI

/// Severance is one CRT tube in the navy housing that is the whole window (D-034, D-060), composed like Lumon's
/// refinement terminal: a framed strip names the Space and its usage and ends in the project seal, double rules frame
/// the terminal, Instruments open as the show's bins, the Spaces sit below as bins with their own usage bars and moving
/// lids (D-057, D-060), and a centred line gives the path, branch, grid and Space keys. It uses the show's colours in
/// every Look (D-030). The frame bows like the glass, while text stays on a true grid (D-031).
struct SeveranceScreen<Terminal: View>: View {
    @ObservedObject var model: PilotModel
    /// The window's style, in the Severance palette. The screen keeps the Look's type and icons.
    let style: WorkspaceStyle
    let switchKeys: String
    /// From 0 in a small window to 1 in a roomy one: the glass margins shrink to give the terminal rows.
    var roomy: CGFloat = 1
    @ViewBuilder var terminal: () -> Terminal
    @FocusState private var detailsFocused: Bool
    @FocusState private var refreshFocused: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var screen: WorkspaceStyle { style }
    private let ink = Color(hex: SeverancePalette.ink)
    private let secondary = Color(hex: SeverancePalette.secondary)
    private let line = Color(hex: SeverancePalette.line)
    private let canvas = Color(hex: SeverancePalette.glassEdge)
    private let focus = Color(hex: SeverancePalette.focus)
    private let halo = Color(hex: SeverancePalette.halo)
    /// The Screen glow setting, from 0 to 1 (#94). Increase Contrast and Reduce Transparency drop the glow, so every
    /// edge stays sharp.
    private var strength: CGFloat {
        SeverancePalette.glowStrength(percent: model.severanceGlowPercent, increasedContrast: contrast == .increased,
                                      reduceTransparency: reduceTransparency)
    }

    private var glows: Bool { strength > 0 }

    var body: some View {
        VStack(spacing: 0) {
            header
            CRTDoubleRule(bow: 7, color: ink, halo: halo, strength: strength, reduceMotion: reduceMotion)
                .padding(.top, 8)
            // The rules dip toward the terminal at their ends, so it keeps a wider margin than their bow.
            terminal()
                .padding(.vertical, 12 + 2 * roomy)
            CRTDoubleRule(bow: -6.5, color: ink, halo: halo, strength: strength, reduceMotion: reduceMotion)
            if model.showInlineMeters {
                InlineMeters(model: model, style: screen, screenInk: MeterInk(ink: ink, secondary: secondary, line: line,
                                                                       fill: Color(hex: SeverancePalette.bloom),
                                                                       canvas: canvas))
                    .frame(maxWidth: .infinity, alignment: .leading)
                CRTDoubleRule(bow: -7, color: ink, halo: halo, strength: strength, reduceMotion: reduceMotion)
            }
            // As on the MDR screen, every outline is lit in the ink; quieter text keeps the secondary tone.
            SeveranceBinBar(model: model, ink: ink, line: ink.opacity(0.8), canvas: canvas, secondary: secondary,
                            focus: focus, icons: style.look.icons, sag: 10)
                // Room for the 18 pt open and flapping lids under the rule's dipping ends at every bin (D-060, #105).
                .padding(.top, 24)
            // At least 12 pt below the lowest (middle) bin's usage bar after the glass arc sag (D-060, #105).
            coordinates.padding(.top, 16)
        }
        .padding(.horizontal, 38 + 8 * roomy)
        .padding(.top, 22 + 8 * roomy)
        .padding(.bottom, 16 + 6 * roomy)
        .compositingGroup()
        // Phosphor glow, as the bin-opening frame shows it: a tight bloom and a wide halo around everything lit.
        .shadow(color: glows ? halo.opacity(0.6 + 0.3 * strength) : .clear, radius: 2 + 2 * strength)
        .shadow(color: glows ? halo.opacity(0.2 + 0.4 * strength) : .clear, radius: 6 + 10 * strength)
        .background { CRTGlass(strength: strength) }
        .clipShape(CRTTube())
        .anchorPreference(key: SeveranceTubeKey.self, value: .bounds) { $0 }
        .background { CRTRecess() }
    }

    // MARK: Header

    private var space: SpaceRuntime { model.activeSpace }
    private var projectName: String {
        let name = URL(fileURLWithPath: model.activeProjectPath).lastPathComponent
        return name.isEmpty ? InterfaceLanguage.text("No project") : name
    }
    /// The header box's height. The project seal at its right end stands taller than the box, as the Lumon seal does.
    private let headerHeight: CGFloat = 40
    private let sealHeight: CGFloat = 48
    /// Monospaced, so the seal's width follows its characters; long names are capped and truncated in the middle.
    private var sealWidth: CGFloat { min(260, CGFloat(projectName.count) * 7.8 + 78) }

    /// The top strip on the glass: the Space's name in a filled chip, its status and reading, ending in the project
    /// seal as the MDR header ends in the Lumon seal. The housing's top edge holds the title bar controls (D-034, D-060).
    private var header: some View {
        ZStack(alignment: .trailing) {
            HStack(spacing: 10) {
                spaceChip
                Text(space.terminalStatus.label.uppercased())
                    .font(SeveranceFace.font(12))
                    .tracking(0.6)
                    .foregroundStyle(secondary)
                    .accessibilityLabel("Terminal status \(space.terminalStatus.label)")
                Spacer(minLength: 12)
                usageReadout
                controls
                if !BuildVariant.isDaily { testBadge }
            }
            .padding(.leading, 18)
            .padding(.trailing, sealWidth / 2 + 14)
            .padding(.top, 5)
            .frame(height: headerHeight + 4)
            .overlay {
                ZStack {
                    if glows {
                        CRTFrame(topBow: 7, bottomBow: 5, sideBow: 5.5, corner: 7)
                            .stroke(halo.opacity(0.45 * strength), lineWidth: 3)
                            .blur(radius: 2.5)
                    }
                    CRTFrame(topBow: 7, bottomBow: 5, sideBow: 5.5, corner: 7)
                        .stroke(ink, lineWidth: 1.1)
                }
                .allowsHitTesting(false)
            }
            // The box runs into the seal and ends under it, so the seal's filled body cuts its lines cleanly.
            .padding(.trailing, sealWidth / 2)
            projectSeal
        }
        .frame(height: sealHeight)
    }

    /// The Space's name in the strip's filled chip: dark caps on the lit ink, as MESSAGE TO THE BOARD is drawn.
    private var spaceChip: some View {
        Text(space.definition.name.uppercased())
            .font(SeveranceFace.font(14))
            .tracking(0.8)
            .foregroundStyle(canvas)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: 22)
            .background(ink, in: .rect(cornerRadius: 2))
            .fixedSize()
            .accessibilityLabel(space.definition.name)
            .accessibilityAddTraits(.isHeader)
    }

    /// The test build's mark, as the strip's small outlined chip at its right end.
    private var testBadge: some View {
        Text(InterfaceLanguage.text("Test build").uppercased())
            .font(SeveranceFace.font(11))
            .tracking(0.6)
            .foregroundStyle(secondary)
            .padding(.horizontal, 6)
            .frame(height: 18)
            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(line, lineWidth: 1))
            .fixedSize()
            .help("Separate test build with its own data. Your daily Foreloop is unaffected.")
            .accessibilityLabel(InterfaceLanguage.text("Test build"))
    }

    /// The project as an engraved Severance crest seal on the header's right end, combining the meridian crest
    /// pick (`ic-sev-crest-emblem`) with the MDR oval seal (D-039).
    private var projectSeal: some View {
        SeveranceCrestSeal(
            projectName: projectName,
            width: sealWidth,
            height: sealHeight,
            ink: ink,
            secondary: secondary,
            canvas: canvas
        )
        .help(model.activeProjectPath)
        .accessibilityLabel("Project \(projectName)")
    }

    /// The header's reading: this Mac's memory in Shell; else each window the plan reports, named by its length
    /// (Weekly 34% Used), or context; else why there is none.
    private var usageReadout: some View {
        let memory = model.activeMemory
        let usage = model.activeUsage
        let context = model.activeContext?.usedPercent
        let readings: [(name: String, value: String)] = if let memory {
            [(memory.localizedAmount.uppercased(), (memory.percentText + " " + InterfaceLanguage.text("Memory")).uppercased())]
        } else if let usage {
            usage.windows.enumerated().map { index, window in
                (usageWindowName(window.windowMinutes).uppercased(),
                 "\(window.quotaPercent.formatted(.number.precision(.fractionLength(0))))%"
                    + (index == usage.windows.count - 1 ? " USED" : ""))
            }
        } else if let context {
            [("", "\(context.formatted(.number.precision(.fractionLength(0...1))))% CONTEXT")]
        } else {
            []
        }
        let note: String? = model.usageRefreshFailed ? InterfaceLanguage.text("Refresh unavailable").uppercased() : nil
        return HStack(spacing: 10) {
            if let note {
                Text(note)
                    .font(SeveranceFace.font(11.5))
                    .tracking(0.5)
                    .foregroundStyle(secondary)
                    .lineLimit(1)
            }
            if readings.isEmpty {
                Text((model.meterAbsenceShort ?? InterfaceLanguage.text("No usage sample")).uppercased())
                    .font(SeveranceFace.font(13.5))
                    .tracking(0.55)
                    .foregroundStyle(secondary)
                    .lineLimit(1)
            }
            ForEach(Array(readings.enumerated()), id: \.offset) { _, reading in
                HStack(spacing: 6) {
                    if !reading.name.isEmpty {
                        Text(reading.name)
                            .font(SeveranceFace.font(11.5))
                            .tracking(0.5)
                            .foregroundStyle(secondary)
                            .lineLimit(1)
                    }
                    Text(reading.value)
                        .font(SeveranceFace.font(13.5))
                        .tracking(0.55)
                        .foregroundStyle(ink)
                        .lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(memory != nil ? InterfaceLanguage.text("Memory") : usage == nil && context != nil ? InterfaceLanguage.text("Context") : InterfaceLanguage.text("Plan usage"))
        .accessibilityValue(memory?.spoken ?? ([note].compactMap { $0 } + (readings.isEmpty ? [model.meterAbsenceNote ?? "Not available"]
            : readings.map { [$0.name, $0.value].filter { !$0.isEmpty }.joined(separator: " ") }))
            .joined(separator: ", "))
    }

    private var controls: some View {
        HStack(spacing: 2) {
            if model.isRefreshingUsage {
                ProgressView().controlSize(.small).tint(ink).accessibilityLabel("Refreshing usage")
            } else if model.activeSpaceReadsUsage {
                Button { model.refreshUsage() } label: {
                    CapsaGlyph(icon: .refresh, style: style.look.icons, size: 13)
                        .frame(width: 24, height: 24)
                        .overlay { focusRing(refreshFocused) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focused($refreshFocused)
                .foregroundStyle(model.canRefreshUsage ? ink : secondary)
                .disabled(!model.canRefreshUsage)
                .help("Refresh usage")
                .accessibilityLabel("Refresh usage")
            }
            Button { model.showInlineMeters.toggle() } label: {
                CapsaGlyph(icon: .chevron, style: style.look.icons, size: 12)
                    .rotationEffect(model.showInlineMeters ? .degrees(180) : .zero)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: model.showInlineMeters)
                    .frame(width: 24, height: 24)
                    .overlay { focusRing(detailsFocused) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focused($detailsFocused)
            .foregroundStyle(ink)
            .help(model.showInlineMeters ? InterfaceLanguage.text("Hide meter details") : InterfaceLanguage.text("Show meter details"))
            .accessibilityLabel(InterfaceLanguage.text("Meter details"))
            .accessibilityValue(model.showInlineMeters ? InterfaceLanguage.text("Expanded") : InterfaceLanguage.text("Collapsed"))
        }
    }

    private func focusRing(_ shown: Bool) -> some View {
        RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(shown ? focus : .clear, lineWidth: 1.5)
    }

    // MARK: Coordinates

    private var coordinates: some View {
        HStack(spacing: 14) {
            TerminalSessionBar(space: space, projectPath: model.activeProjectPath, style: screen)
                .id(model.activeSpaceID)
            if let state = space.terminalState {
                separator
                SeveranceGrid(terminal: state)
            }
            separator
            Text(switchKeys + " " + InterfaceLanguage.text("Switch Space"))
        }
        .font(SeveranceFace.font(12))
        .foregroundStyle(secondary)
        .lineLimit(1)
        .frame(maxWidth: .infinity)
    }

    private var separator: some View { Text(":").accessibilityHidden(true) }
}

// MARK: The tube

/// Use the exact same continuous outline for every layer of the glass.
struct CRTTube: Shape {
    func path(in rect: CGRect) -> Path {
        Path(SeveranceTubeGeometry.outline(in: rect))
    }
}

/// The entire optical treatment sits behind both the controls and the native terminal. An explicit terminal
/// cell background occludes the reflection, and a glyph always renders at its original coverage.
struct CRTGlass: View {
    var strength: CGFloat

    var body: some View {
        ZStack {
            // Deep radial phosphor glow: bright cyan-navy center settling into deep edge shadow.
            EllipticalGradient(
                gradient: Gradient(stops: [
                    .init(color: Color(hex: SeverancePalette.glassCentre), location: 0),
                    .init(color: Color(hex: SeverancePalette.glassEdge), location: 0.74),
                    .init(color: Color(hex: "#000F22"), location: 1)
                ]),
                center: .center,
                startRadiusFraction: 0,
                endRadiusFraction: 0.80
            )
            if strength > 0 {
                Canvas { context, size in
                    var grid = Path()
                    var y: CGFloat = 0
                    while y < size.height {
                        grid.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.5))
                        y += 1.5
                    }
                    context.fill(grid, with: .color(.black.opacity(0.13 * strength)))
                    // The two ceiling-light bays narrow towards the centre of the bowed glass.
                    // The second row is smaller and dimmer, as on the MDR monitor.
                    for (top, depth, intensity) in [(0.048, 0.072, 0.34), (0.142, 0.040, 0.16)] {
                        context.drawLayer { light in
                            light.addFilter(.blur(radius: max(2.5, min(8, size.height * 0.007))))
                            let reflection = Color(hex: SeverancePalette.reflection)
                            for right in [false, true] {
                                let y = size.height * top
                                let height = size.height * depth
                                let outer = size.width * (top < 0.1 ? 0.055 : 0.13)
                                let inner = size.width * (top < 0.1 ? 0.465 : 0.44)
                                func point(_ x: CGFloat, _ offset: CGFloat) -> CGPoint {
                                    CGPoint(x: right ? size.width - x : x, y: y + offset * height)
                                }
                                var panel = Path()
                                panel.move(to: point(outer, 0.3))
                                panel.addQuadCurve(to: point(inner, 0), control: point((outer + inner) / 2, -0.16))
                                panel.addLine(to: point(inner + size.width * 0.012, 0.64))
                                panel.addQuadCurve(to: point(outer + size.width * 0.035, 1),
                                                   control: point((outer + inner) / 2, 0.59))
                                panel.closeSubpath()
                                light.fill(panel, with: .linearGradient(Gradient(colors: [
                                    reflection.opacity(intensity * strength),
                                    reflection.opacity(intensity * 0.38 * strength)
                                ]), startPoint: point(inner, 0), endPoint: point(outer, 0.9)))
                            }
                        }
                    }
                }
                // Perimeter CRT depth vignette: restores the recessed glass curvature feel of the first build
                // while keeping the central terminal well bright and high-contrast.
                EllipticalGradient(
                    gradient: Gradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .clear, location: 0.64),
                        .init(color: .black.opacity(0.28 * strength), location: 0.88),
                        .init(color: .black.opacity(0.56 * strength), location: 1)
                    ]),
                    center: .center,
                    startRadiusFraction: 0,
                    endRadiusFraction: 0.78
                )
                // Soft upper-left curved glass curvature sheen.
                EllipticalGradient(
                    colors: [Color(hex: SeverancePalette.ink).opacity(0.06 * strength), .clear],
                    center: UnitPoint(x: 0.24, y: 0.06),
                    startRadiusFraction: 0,
                    endRadiusFraction: 0.46
                )
                // Deep recessed tube contact shadow and crisp specular rim describe glass thickness inside the housing.
                CRTTube().stroke(.black.opacity(0.84 * strength), lineWidth: 26).blur(radius: 10)
                CRTTube().stroke(.black.opacity(0.55 * strength), lineWidth: 8).blur(radius: 3)
                CRTTube().stroke(LinearGradient(stops: [
                    .init(color: Color(hex: SeverancePalette.ink).opacity(0.54 * strength), location: 0),
                    .init(color: Color(hex: SeverancePalette.line).opacity(0.16 * strength), location: 0.26),
                    .init(color: .clear, location: 0.54),
                    .init(color: Color(hex: SeverancePalette.line).opacity(0.32 * strength), location: 1)
                ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2.2)
            }
        }
        .clipShape(CRTTube())
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A rule bowed like a line on curved glass. A positive bow arches (above the centre: the middle sits higher than
/// the ends); a negative bow sags (below the centre).
struct CRTRuleShape: Shape {
    var bow: CGFloat

    func path(in rect: CGRect) -> Path {
        let end = rect.minY + max(bow, 0)
        let middle = rect.minY + max(-bow, 0)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: end))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: end), control: CGPoint(x: rect.midX, y: middle * 2 - end))
        return path
    }
}

/// Luminous CRT double rule with subtle phosphor/neon radiance: crisp glowing filament core,
/// soft cyan bloom halo and subtle static scan-grain modulation (same Severance cyan, zero glitch).
struct CRTDoubleRule: View {
    let bow: CGFloat
    let color: Color
    var halo: Color = Color(hex: SeverancePalette.halo)
    var strength: CGFloat = 1
    var reduceMotion: Bool = false

    @State private var hum = false

    var body: some View {
        let glow = max(0, min(1, strength))
        let pulse: CGFloat = (!reduceMotion && glow > 0 && hum) ? 1.0 : 0.88
        ZStack(alignment: .top) {
            if glow > 0 {
                // Wide neon-phosphor outer bloom
                rulePair(lineWidth: 4.5, style: nil)
                    .foregroundStyle(halo.opacity(0.34 * glow * pulse))
                    .blur(radius: 4.0)
                // Tight luminous neon aura
                rulePair(lineWidth: 2.1, style: nil)
                    .foregroundStyle(color.opacity(0.52 * glow * pulse))
                    .blur(radius: 1.3)
                // Subtle fine CRT static grain along the filament edge
                rulePair(lineWidth: 1.1, style: StrokeStyle(lineWidth: 1.1, dash: [2, 3, 5, 2, 1, 4]))
                    .foregroundStyle(Color.white.opacity(0.28 * glow * pulse))
                    .blur(radius: 0.4)
            }
            // Crisp bright phosphor core slightly hotter toward center like a curved CRT scanbeam
            rulePair(lineWidth: 1.05, style: nil)
                .foregroundStyle(
                    LinearGradient(
                        stops: [
                            .init(color: color.opacity(0.76), location: 0),
                            .init(color: color, location: 0.22),
                            .init(color: Color.white.opacity(glow > 0 ? 0.94 : 0.86), location: 0.5),
                            .init(color: color, location: 0.78),
                            .init(color: color.opacity(0.76), location: 1)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
        }
        .frame(height: abs(bow) + 5.5, alignment: .top)
        .onAppear {
            guard !reduceMotion && glow > 0 else { return }
            withAnimation(.easeInOut(duration: 3.4).repeatForever(autoreverses: true)) {
                hum = true
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func rulePair(lineWidth: CGFloat, style: StrokeStyle?) -> some View {
        ZStack(alignment: .top) {
            if let style {
                CRTRuleShape(bow: bow).stroke(style: style)
                CRTRuleShape(bow: bow).stroke(style: style).offset(y: 4)
            } else {
                CRTRuleShape(bow: bow).stroke(lineWidth: lineWidth)
                CRTRuleShape(bow: bow).stroke(lineWidth: lineWidth).offset(y: 4)
            }
        }
    }
}

/// The header's frame on curved glass: top and bottom arch with the CRT curvature, left side bows smoothly
/// outward with rounded CRT transitions so it sits naturally inside the curved glass corner.
struct CRTFrame: Shape {
    var topBow: CGFloat
    var bottomBow: CGFloat
    var sideBow: CGFloat
    var corner: CGFloat = 6

    func path(in rect: CGRect) -> Path {
        let topEnd = rect.minY + topBow
        let bottomEnd = rect.maxY
        let leftX = rect.minX + sideBow
        let c = min(corner, (bottomEnd - topEnd) * 0.35)
        var path = Path()
        // Start just past the top-left curved corner
        path.move(to: CGPoint(x: leftX + c, y: topEnd))
        // Bowed top arch running into the right seal
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: topEnd),
            control: CGPoint(x: rect.midX, y: rect.minY - topBow)
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: bottomEnd))
        // Bowed bottom arch running back to the bottom-left curved corner
        path.addQuadCurve(
            to: CGPoint(x: leftX + c, y: bottomEnd),
            control: CGPoint(x: rect.midX, y: bottomEnd - bottomBow * 2)
        )
        // Smooth bottom-left corner transition into the bowed left edge
        path.addQuadCurve(
            to: CGPoint(x: leftX, y: bottomEnd - c),
            control: CGPoint(x: leftX, y: bottomEnd)
        )
        // Bowed left edge curving outward like the CRT glass wall
        path.addQuadCurve(
            to: CGPoint(x: leftX, y: topEnd + c),
            control: CGPoint(x: rect.minX - sideBow * 0.5, y: (topEnd + bottomEnd) / 2)
        )
        // Smooth top-left corner transition into the bowed top arch
        path.addQuadCurve(
            to: CGPoint(x: leftX + c, y: topEnd),
            control: CGPoint(x: leftX, y: topEnd)
        )
        path.closeSubpath()
        return path
    }
}

/// A subtle curved-glass box shape for CRT bins, meters and in-screen windows: top and bottom edges bow gently
/// so every UI plate inside the CRT tube feels optically projected onto the curved glass rather than floating flat.
struct CRTCurvedBox: Shape {
    var bow: CGFloat = 2.2
    var cornerRadius: CGFloat = 2

    func path(in rect: CGRect) -> Path {
        let b = bow
        let r = min(cornerRadius, rect.width / 4, rect.height / 4)
        var p = Path()
        // Top-left after corner
        p.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        // Bowed top edge (negative bow sags slightly downward like lower-half CRT lines)
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - r, y: rect.minY),
            control: CGPoint(x: rect.midX, y: rect.minY - b * 2)
        )
        // Top-right corner
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), control: CGPoint(x: rect.maxX, y: rect.minY))
        // Right edge
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        // Bottom-right corner
        p.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        // Bowed bottom edge
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + r, y: rect.maxY),
            control: CGPoint(x: rect.midX, y: rect.maxY - b * 2)
        )
        // Bottom-left corner
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        // Left edge
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        // Top-left corner
        p.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

private struct SeveranceGrid: View {
    @ObservedObject var terminal: TerminalViewState

    var body: some View {
        if let grid = terminal.surfaceSize {
            Text("\(grid.columns) × \(grid.rows)")
                .accessibilityLabel("\(grid.columns) columns by \(grid.rows) rows")
        }
    }
}

extension View {
    /// Positions and gently tilts a bin along the curved lower CRT glass arc: the middle sits `sag` lower and
    /// outer bins follow the arc tangent so the whole row reads as projected inside the tube.
    func onGlassArc(sag: CGFloat, rowWidth: CGFloat? = nil, space: String = "severanceBins",
                    maxTilt: Double = 1.15) -> some View {
        visualEffect { content, proxy in
            let x = proxy.frame(in: .named(space)).midX
            let width = rowWidth ?? proxy.bounds(of: .named(space))?.width ?? 1
            let t = min(1, max(-1, x / max(1, width) * 2 - 1))
            let drop = sag * (1 - t * t)
            let degrees = -Double(t) * maxTilt
            return content
                .rotationEffect(.degrees(degrees))
                .offset(y: drop)
        }
    }
}

struct CRTRecess: View {
    /// The navy housing's deep recessed cavity (D-034, D-060): molded bezel depth, inner shadow and specular lip.
    var body: some View {
        ZStack {
            // Outer molded bezel shadow cast into the housing recess
            CRTTube()
                .stroke(.black.opacity(0.82), lineWidth: 14)
                .blur(radius: 7)
            // Tight cavity seam directly around the glass perimeter
            CRTTube()
                .stroke(.black.opacity(0.65), lineWidth: 3)
            // Caught overhead light along the bottom/lower bevel lip of the molded housing
            CRTTube()
                .stroke(
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.45), location: 0),
                            .init(color: .clear, location: 0.38),
                            .init(color: Color(hex: SeverancePalette.ink).opacity(0.16), location: 0.82),
                            .init(color: .white.opacity(0.14), location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1.5
                )
                .offset(y: 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

}
