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
                .modifier(SeverancePhosphorGlow(active: glows, halo: halo, strength: strength))
            CRTDoubleRule(bow: 7, color: ink, halo: halo, strength: strength)
                .padding(.top, Gap.close)
            VStack(spacing: 0) {
            // The rules dip toward the terminal at their ends, so it keeps a wider margin than their bow.
            terminal()
                .padding(.vertical, Gap.inside + 2 * roomy)
            CRTDoubleRule(bow: -6.5, color: ink, halo: halo, strength: strength)
            if model.showInlineMeters {
                InlineMeters(model: model, style: screen, screenInk: MeterInk(ink: ink, secondary: secondary, line: line,
                                                                       fill: Color(hex: SeverancePalette.bloom),
                                                                       canvas: canvas))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .modifier(SeverancePhosphorGlow(active: glows, halo: halo, strength: strength))
                CRTDoubleRule(bow: -7, color: ink, halo: halo, strength: strength)
            }
            // As on the MDR screen, every outline is lit in the ink; quieter text keeps the secondary tone.
            SeveranceBinBar(model: model, ink: ink, line: ink.opacity(Light.full), canvas: canvas, secondary: secondary,
                            focus: focus, icons: style.look.icons, sag: 10)
                // Room for the 18 pt open and flapping lids under the rule's dipping ends at every bin (D-060, #105).
                .padding(.top, style.gaps.section)
                .modifier(SeverancePhosphorGlow(active: glows, halo: halo, strength: strength))
            // At least 12 pt below the lowest (middle) bin's usage bar after the glass arc sag (D-060, #105).
            coordinates
                .padding(.top, style.gaps.group)
                .modifier(SeverancePhosphorGlow(active: glows, halo: halo, strength: strength))
            }
            .pageSlot(covered: browsing)
        }
        .padding(.horizontal, style.gaps.page + 8 * roomy)
        .padding(.top, style.gaps.group + 8 * roomy)
        .padding(.bottom, style.gaps.group + 6 * roomy)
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
            // Where you are, the keys on the glass's own axis, and the session's reading before the seal.
            HeaderRow(gap: Gap.close * 2, axis: (sealWidth - Gap.tight) / 2) {
                ViewThatFits(in: .horizontal) {
                    if !browsing { identity(status: true) }
                    identity(status: false)
                }
                HeaderKeys(model: model)
                usageKey
            }
            .padding(.leading, style.gaps.group)
            .padding(.trailing, sealWidth / 2 + style.gaps.group)
            .padding(.top, Gap.tight)
            .frame(height: headerHeight + 4)
            .overlay {
                ZStack {
                    if glows {
                        CRTFrame(topBow: 7, bottomBow: 5, sideBow: 5.5, corner: 7)
                            .stroke(halo.opacity(0.45 * strength), lineWidth: LineWeight.heavy)
                            .blur(radius: 2.5)
                    }
                    CRTFrame(topBow: 7, bottomBow: 5, sideBow: 5.5, corner: 7)
                        .stroke(ink, lineWidth: LineWeight.rule)
                }
                .allowsHitTesting(false)
            }
            // The box runs into the seal and ends under it, so the seal's filled body cuts its lines cleanly.
            .padding(.trailing, sealWidth / 2)
            projectSeal
        }
        .frame(height: sealHeight)
    }

    private var browsing: Bool { model.page != nil }

    @ViewBuilder private func identity(status: Bool) -> some View {
        HStack(spacing: Gap.inside) {
            if browsing { TerminalKey(model: model) } else { spaceChip }
            if status {
                SessionStatus(status: space.terminalStatus)
            }
        }
    }

    /// The Space's name in the strip's filled chip: dark caps on the lit ink, as MESSAGE TO THE BOARD is drawn.
    private var spaceChip: some View {
        Text(space.definition.name.uppercased())
            .font(SeveranceFace.font(.title))
            .tracking(Tracking.caps)
            .foregroundStyle(canvas)
            .lineLimit(1)
            .padding(.horizontal, Gap.inside)
            .frame(height: 22)
            .background(ink, in: .rect(cornerRadius: 2))
            .fixedSize()
            .accessibilityLabel(space.definition.name)
            .accessibilityAddTraits(.isHeader)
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
        .accessibilityLabel(InterfaceLanguage.text("Project") + ": " + projectName)
    }

    /// The header's reading: this Mac's memory in Shell; else each window the plan reports, named by its length
    /// (Weekly 34% Used), or context; else why there is none. It gives up the calmer window first, then the name.
    private var usageReadout: some View {
        let memory = model.activeMemory
        let usage = model.activeUsage
        let context = model.activeContext?.usedPercent
        func percent(_ value: Double) -> String { "\(value.formatted(.number.precision(.fractionLength(0))))%" }
        let used = " " + InterfaceLanguage.text("Used").uppercased()
        let windows = (usage?.windows ?? []).map { (name: usageWindowName($0.windowMinutes).uppercased(), value: $0.quotaPercent) }
        let nearest = windows.max { $0.value < $1.value }
        let readings: [(name: String, value: String)] = if let memory {
            [(memory.localizedAmount.uppercased(), (memory.percentText + " " + InterfaceLanguage.text("Memory")).uppercased())]
        } else if !windows.isEmpty {
            windows.enumerated().map { ($1.name, percent($1.value) + ($0 == windows.count - 1 ? used : "")) }
        } else if let context {
            [("", percent(context) + " " + InterfaceLanguage.text("Context").uppercased())]
        } else {
            []
        }
        let short: [(name: String, value: String)] = memory.map { [(InterfaceLanguage.text("Memory").uppercased(), $0.percentText)] } ?? nearest.map { [($0.name, percent($0.value))] } ?? readings
        // The narrowest header keeps what is measured: "5H 73%", never a bare number.
        let brief: [(name: String, value: String)] = model.spaceMeter(for: model.activeSpaceID).map { [($0.windowTag, $0.percentText)] } ?? short
        let note: String? = model.usageRefreshFailed ? InterfaceLanguage.text("Refresh unavailable").uppercased() : nil
        return ViewThatFits(in: .horizontal) {
            readingRow(note: note, readings)
            if note != nil { readingRow(note: nil, readings) }
            readingRow(note: nil, short)
            readingRow(note: nil, brief)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(memory != nil ? InterfaceLanguage.text("Memory") : usage == nil && context != nil ? InterfaceLanguage.text("Context") : InterfaceLanguage.text("Plan usage"))
        .accessibilityValue(memory?.spoken ?? ([note].compactMap { $0 } + (readings.isEmpty ? [model.meterAbsenceNote ?? InterfaceLanguage.text("Not available")]
            : readings.map { [$0.name, $0.value].filter { !$0.isEmpty }.joined(separator: " ") }))
            .joined(separator: ", "))
    }

    private func readingRow(note: String?, _ readings: [(name: String, value: String)]) -> some View {
        HStack(spacing: Gap.inside) {
            if let note { Text(note).font(SeveranceFace.font(.label)).tracking(Tracking.caps).foregroundStyle(secondary) }
            if readings.isEmpty {
                Text((model.meterAbsenceShort ?? InterfaceLanguage.text("No usage sample")).uppercased())
                    .font(SeveranceFace.font(.label)).tracking(Tracking.caps).foregroundStyle(secondary)
            }
            ForEach(Array(readings.enumerated()), id: \.offset) { _, reading in
                HStack(spacing: Gap.tight + Gap.hair) {
                    if !reading.name.isEmpty {
                        Text(reading.name).font(SeveranceFace.font(.label)).tracking(Tracking.caps).foregroundStyle(secondary)
                    }
                    Text(reading.value).font(SeveranceFace.font(.text)).foregroundStyle(ink)
                }
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    /// The reading and its details are one key: press it and the bins with every meter open below.
    private var usageKey: some View {
        HStack(spacing: Gap.tight) {
            if model.isRefreshingUsage {
                WorkspaceProgress(label: nil).accessibilityLabel(InterfaceLanguage.text("Refreshing usage"))
            } else if model.usageRefreshFailed, model.canRefreshUsage {
                WorkspaceIconButton(icon: .refresh, label: "Refresh usage") { model.refreshUsage() }
            }
            Button { model.showInlineMeters.toggle() } label: {
                HStack(spacing: Gap.close) {
                    usageReadout
                    CapsaGlyph(icon: .chevron, size: style.glyphs.inline)
                        .rotationEffect(model.showInlineMeters ? .degrees(180) : .zero)
                        .animation(reduceMotion ? nil : WorkspaceMotion.move(MotionStep.state), value: model.showInlineMeters)
                }
            }
            .buttonStyle(HeaderKeyStyle(selected: false, wide: true))
            .disabled(browsing)
            .workspaceHelp(model.showInlineMeters ? "Hide meter details" : "Show meter details")
            .accessibilityLabel(InterfaceLanguage.text("Meter details"))
            .accessibilityValue(model.showInlineMeters ? InterfaceLanguage.text("Expanded") : InterfaceLanguage.text("Collapsed"))
        }
    }

    private func focusRing(_ shown: Bool) -> some View {
        RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(shown ? focus : .clear, lineWidth: LineWeight.strong)
    }

    // MARK: Coordinates

    private var coordinates: some View {
        HStack(spacing: style.gaps.group) {
            TerminalSessionBar(space: space, projectPath: model.activeProjectPath, style: screen)
                .id(model.activeSpaceID)
            if let state = space.terminalState {
                separator
                SeveranceGrid(terminal: state)
            }
            separator
            Text(verbatim: model.spaceSwitchHint)
        }
        .font(SeveranceFace.font(.label))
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
                ScanLines(pitch: 1.5, opacity: 0.13 * strength)
                // The two ceiling-light bays narrow towards the centre of the bowed glass.
                // The second row is smaller and dimmer, as on the MDR monitor. Both end, blur included, in the top fifth.
                EdgeCanvas(depth: { EdgeInsets(top: $0.height * 0.21 + 8, leading: 0, bottom: 0, trailing: 0) }) { context, size in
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
                                // Each bay fades out at both ends, so no edge is left standing at the centre of the glass.
                                light.fill(panel, with: .linearGradient(Gradient(stops: [
                                    .init(color: .clear, location: 0),
                                    .init(color: reflection.opacity(intensity * 0.7 * strength), location: 0.42),
                                    .init(color: .clear, location: 1)
                                ]), startPoint: point(inner, 0), endPoint: point(outer, 0)))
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
                // Drawn in edge strips so the central terminal area allocates no full-window offscreen blur bitmap.
                EdgeCanvas(depth: { _ in EdgeInsets(top: 84, leading: 84, bottom: 84, trailing: 84) }) { context, size in
                    let tube = CRTTube().path(in: CGRect(origin: .zero, size: size))
                    context.drawLayer { layer in
                        layer.addFilter(.blur(radius: 10))
                        layer.stroke(tube, with: .color(.black.opacity(0.84 * strength)), lineWidth: LineWeight.heavy)
                    }
                    context.drawLayer { layer in
                        layer.addFilter(.blur(radius: 3))
                        layer.stroke(tube, with: .color(.black.opacity(0.55 * strength)), lineWidth: LineWeight.heavy)
                    }
                }
                GradientOutline(shape: CRTTube(), gradient: LinearGradient(stops: [
                    .init(color: Color(hex: SeverancePalette.ink).opacity(0.54 * strength), location: 0),
                    .init(color: Color(hex: SeverancePalette.line).opacity(0.16 * strength), location: 0.26),
                    .init(color: .clear, location: 0.54),
                    .init(color: Color(hex: SeverancePalette.line).opacity(0.32 * strength), location: 1)
                ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: LineWeight.strong)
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

    var body: some View {
        let glow = max(0, min(1, strength))
        ZStack(alignment: .top) {
            if glow > 0 {
                // Wide neon-phosphor outer bloom
                rulePair(lineWidth: LineWeight.heavy, style: nil)
                    .foregroundStyle(halo.opacity(0.34 * glow))
                    .blur(radius: 4.0)
                // Tight luminous neon aura
                rulePair(lineWidth: LineWeight.strong, style: nil)
                    .foregroundStyle(color.opacity(0.52 * glow))
                    .blur(radius: 1.3)
                // Subtle fine CRT static grain along the filament edge
                rulePair(lineWidth: LineWeight.rule, style: StrokeStyle(lineWidth: LineWeight.rule, dash: [2, 3, 5, 2, 1, 4]))
                    .foregroundStyle(Color.white.opacity(0.28 * glow))
                    .blur(radius: 0.4)
            }
            // Crisp bright phosphor core slightly hotter toward center like a curved CRT scanbeam
            rulePair(lineWidth: LineWeight.rule, style: nil)
                .foregroundStyle(
                    LinearGradient(
                        stops: [
                            .init(color: color.opacity(Light.strong), location: 0),
                            .init(color: color, location: 0.22),
                            .init(color: Color.white.opacity(glow > 0 ? Light.full : Light.full), location: 0.5),
                            .init(color: color, location: 0.78),
                            .init(color: color.opacity(Light.strong), location: 1)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
        }
        .frame(height: abs(bow) + 5.5, alignment: .top)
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
                .accessibilityLabel(InterfaceLanguage.format("%@ columns by %@ rows", String(grid.columns), String(grid.rows)))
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

/// Phosphor glow scoped to each lit Severance chrome band, keeping the center terminal and covered pages out of
/// full-window offscreen compositing and shadow blur buffers.
private struct SeverancePhosphorGlow: ViewModifier {
    let active: Bool
    let halo: Color
    let strength: CGFloat

    func body(content: Content) -> some View {
        if active {
            content
                .compositingGroup()
                .shadow(color: halo.opacity(Light.half + 0.3 * strength), radius: 2 + 2 * strength)
                .shadow(color: halo.opacity(Light.low + 0.4 * strength), radius: 6 + 10 * strength)
        } else {
            content
        }
    }
}

struct CRTRecess: View {
    /// The navy housing's deep recessed cavity (D-034, D-060): molded bezel depth, inner shadow and specular lip.
    var body: some View {
        let bleed = Gap.inside + Gap.tight
        ZStack {
            // Outer molded bezel shadow cast into the housing recess plus tight cavity seam, drawn in rim strips.
            EdgeCanvas(depth: { _ in EdgeInsets(top: 88, leading: 88, bottom: 88, trailing: 88) }) { context, size in
                let tube = CRTTube().path(in: CGRect(origin: .zero, size: size).insetBy(dx: bleed, dy: bleed))
                context.drawLayer { layer in
                    layer.addFilter(.blur(radius: 7))
                    layer.stroke(tube, with: .color(.black.opacity(Light.full)), lineWidth: LineWeight.heavy)
                }
                context.stroke(tube, with: .color(.black.opacity(Light.strong)), lineWidth: LineWeight.heavy)
            }
            .padding(-bleed)
            // Caught overhead light along the bottom/lower bevel lip of the molded housing
            GradientOutline(shape: CRTTube(), gradient: LinearGradient(
                stops: [
                    .init(color: .black.opacity(Light.mid), location: 0),
                    .init(color: .clear, location: 0.38),
                    .init(color: Color(hex: SeverancePalette.ink).opacity(Light.soft), location: 0.82),
                    .init(color: .white.opacity(Light.soft), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            ), lineWidth: LineWeight.frame)
                .offset(y: 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

}
