import ForeloopCore
import SwiftUI

// Severance's Bins Space bar (D-060, #105): the rectangular bins and their moving lids.

private enum SeveranceBinBarMetrics {
    static let plateHeight: CGFloat = 28
    static let meterHeight: CGFloat = 14
    static let gap: CGFloat = 5
    /// How far the meter's middle hangs below its ends, and how far the terminal face's digits sit above their line's middle.
    static let meterSag: CGFloat = 1.2
    static let figureDrop: CGFloat = 0.6
    static let height = plateHeight + gap + meterHeight
    static let focusOutset: CGFloat = 3
}

/// Where each bin's plate sits, by Space. A lid stands above its plate and a sent prompt falls from above it, past
/// the scroll view's edge, which would cut them off, so the bar draws them over the scroll view at these places.
private struct SeveranceBinPlatesKey: PreferenceKey {
    typealias Value = [String: Anchor<[CGPoint]>]
    static let defaultValue: Value = [:]
    static func reduce(value: inout Value, nextValue: () -> Value) {
        value.merge(nextValue()) { $1 }
    }
}

/// The bar's Spaces as bins, Severance's Bins Space bar (#96): an outlined name plate over an outlined usage bar. The
/// selected bin is inverted and its lid stands open, as the show's bin being filled. Its lid shuts while its agent works
/// on a sent prompt, and a Space out of sight that needs the person flaps its lid (#98). The bar draws the lids over
/// its scroll view, which would cut them off.
/// A last bin opens Explore Agents.
struct SeveranceBinBar: View {
    @ObservedObject var model: PilotModel
    let ink: Color
    let line: Color
    let canvas: Color
    let secondary: Color
    let focus: Color
    let icons: WorkspaceLook.IconStyle
    /// How far the middle bins sit below the outer ones, following the curved glass.
    var sag: CGFloat = 0
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let spaces = model.barSpaces
        let glow = SeverancePalette.glowStrength(percent: model.severanceGlowPercent,
                                                 increasedContrast: contrast == .increased,
                                                 reduceTransparency: reduceTransparency)
        GeometryReader { geometry in
            let rowWidth = max(1, geometry.size.width)
            let gap: CGFloat = 10
            let ring = SeveranceBinBarMetrics.focusOutset
            let available = rowWidth - 2 * ring
            let share = (available + gap) / CGFloat(spaces.count + 1) - gap
            // Where the bins would be squeezed the last one becomes a plain plus, so every Space keeps its name.
            let short = share < 148
            let explore = short ? SeveranceBinBarMetrics.height : min(200, share)
            let layout = SpaceKeyWidths(available: available - explore - gap, count: spaces.count, minimum: 116, gap: gap)
            HStack(spacing: gap) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(spacing: gap) {
                            ForEach(spaces) { space in
                                SeveranceRectBin(space: space, selected: space.id == model.activeSpaceID,
                                             reading: model.spaceMeter(for: space.id), ink: ink, line: line, canvas: canvas,
                                             secondary: secondary, focus: focus, icons: icons, glow: glow) {
                                    model.selectSpace(id: space.id)
                                }
                                .spaceKeyDetails(space, model: model)
                                .frame(width: layout.cell)
                                .onGlassArc(sag: sag, rowWidth: rowWidth)
                                .id(space.id)
                            }
                        }
                        .padding(ring)
                        .padding(.bottom, sag)
                    }
                    .padding(.horizontal, -ring)
                    .scrollIndicators(.hidden)
                    .scrollDisabled(!layout.scrolls)
                    .onChange(of: layout) { _, _ in proxy.scrollTo(model.activeSpaceID, anchor: .center) }
                    .onChange(of: model.activeSpaceID, initial: true) { _, id in proxy.scrollTo(id, anchor: .center) }
                    .overlayPreferenceValue(SeveranceBinPlatesKey.self) { plates in
                        GeometryReader { bar in
                            ForEach(Array(spaces.enumerated()), id: \.element.id) { index, space in
                                if let anchor = plates[space.id],
                                   let edge = SeveranceLidPlacement(corners: bar[anchor], visibleWidth: bar.size.width) {
                                    SeveranceBinLid(
                                        space: space,
                                        binNumber: index + 1,
                                        reading: model.spaceMeter(for: space.id),
                                        selected: space.id == model.activeSpaceID,
                                        ink: ink,
                                        glow: glow
                                    )
                                    .frame(width: edge.width, height: SeveranceBinBarMetrics.plateHeight)
                                    .rotationEffect(.radians(edge.angle), anchor: .topLeading)
                                    .offset(x: edge.origin.x, y: edge.origin.y)
                                }
                            }
                        }
                    }
                }
                SeveranceRectExploreBin(ink: ink, line: line, secondary: secondary, focus: focus, icons: icons, short: short,
                                         action: model.showExploreAgents)
                    .frame(width: explore)
                    .onGlassArc(sag: sag, rowWidth: rowWidth)
                    .padding(.bottom, sag)
            }
            .padding(.horizontal, ring)
            .coordinateSpace(.named("severanceBins"))
        }
        .frame(height: SeveranceBinBarMetrics.height + SeveranceBinBarMetrics.focusOutset * 2 + sag)
        .padding(-SeveranceBinBarMetrics.focusOutset)
    }
}

private struct SeveranceRectBin: View {
    @ObservedObject var space: SpaceRuntime
    let selected: Bool
    let reading: SpaceMeterReading?
    let ink: Color
    let line: Color
    let canvas: Color
    let secondary: Color
    let focus: Color
    let icons: WorkspaceLook.IconStyle
    let glow: Double
    let action: () -> Void
    @State private var hovered = false
    /// Reduce Motion's stand-in for a sent prompt's fall: the plate lights briefly.
    @State private var flashing = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var installed: Bool { space.resolution.isInstalled || space.id == "shell" }

    var body: some View {
        Button(action: action) {
            VStack(spacing: SeveranceBinBarMetrics.gap) {
                HStack(spacing: Gap.close) {
                    // The maker's mark in the plate's ink; a dot under it while a session runs.
                    SpaceMark(spaceID: space.id, size: 12, iconStyle: icons)
                        .overlay(alignment: .bottom) {
                            if space.isRunning {
                                Circle().fill(selected ? canvas : ink).frame(width: 3, height: 3).offset(y: 5)
                            }
                        }
                    Text(space.definition.name.uppercased())
                        .font(SeveranceFace.font(.label))
                        .tracking(Tracking.caps)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .foregroundStyle(selected ? canvas : installed ? ink : secondary)
                .padding(.leading, Gap.close)
                .padding(.trailing, space.attention == nil ? Gap.close : DesignScale.severance.gaps.group)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: SeveranceBinBarMetrics.plateHeight)
                .background(selected ? (flashing ? focus : ink) : .clear, in: CRTCurvedBox(bow: -1.4, cornerRadius: binCorner))
                .overlay {
                    CRTCurvedBox(bow: -1.4, cornerRadius: binCorner)
                        .stroke(selected || hovered ? ink : line, lineWidth: LineWeight.rule)
                }
                .overlay { selectionGlow }
                .anchorPreference(key: SeveranceBinPlatesKey.self,
                                  value: Anchor<[CGPoint]>.Source([.topLeading, .topTrailing])) { [space.id: $0] }
                meter
            }
            .overlay {
                if focused {
                    CRTCurvedBox(bow: -1.2, cornerRadius: binCorner)
                        .stroke(focus, lineWidth: LineWeight.frame)
                        .padding(-SeveranceBinBarMetrics.focusOutset + LineWeight.rule)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($focused)
        .onHover { hovered = $0 }
        .accessibilityLabel(InterfaceLanguage.format("%@ Space", space.definition.name))
        .accessibilityValue((space.turnInProgress ? InterfaceLanguage.text("Working") + " · " : "") + spaceStatusLabel(space, reading))
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .onChange(of: space.promptsSent) {
            guard selected, reduceMotion || SeveranceBinLid.probe?.reduced == true else { return }
            flashing = true
            Task {
                try? await Task.sleep(for: .seconds(SeveranceLidTiming.flash))
                flashing = false
            }
        }
    }

    private var selectionGlow: some View {
        // The plate and its text switch immediately. Only the light around the plate eases in.
        CRTCurvedBox(bow: -1.4, cornerRadius: binCorner)
            .stroke(ink, lineWidth: LineWeight.strong)
            .blur(radius: 3)
            .opacity(selected ? Light.strong * glow : 0)
            .animation(reduceMotion || glow == 0 ? nil : WorkspaceMotion.enter(MotionStep.state), value: selected)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The bin's own bar: what the quota has used (or, in Shell, this Mac's memory), and its value in a cell of its own,
    /// so the fill never runs under the figures.
    private var meter: some View {
        let label = reading.map { ($0.stale ? InterfaceLanguage.text("Stale").uppercased() + " " : "") + $0.shortText }
        return HStack(spacing: 0) {
            GeometryReader { geometry in
                // Extend the fill to the lower arc, beyond the rectangular bounds.
                Rectangle().fill(ink).frame(width: geometry.size.width * min(1, max(0, (reading?.percent ?? 0) / 100)))
                    .padding(.vertical, -LineWeight.rule)
            }
            if let label {
                Rectangle().fill(line).frame(width: LineWeight.rule)
                Text(label).font(SeveranceFace.font(.label)).foregroundStyle(ink).lineLimit(1).fixedSize()
                    .padding(.horizontal, Gap.tight + Gap.hair)
                    .visualEffect { content, proxy in
                        // The bar sags between its ends, so the figures sit on its curve where they stand and lean with it.
                        let bar = max(1, proxy.bounds(of: .named("severanceMeter"))?.width ?? proxy.size.width)
                        let along = min(1, max(0, proxy.frame(in: .named("severanceMeter")).midX / bar))
                        return content
                            .rotationEffect(.radians(4 * SeveranceBinBarMetrics.meterSag * (1 - 2 * along) / bar))
                            .offset(y: 4 * SeveranceBinBarMetrics.meterSag * along * (1 - along) + SeveranceBinBarMetrics.figureDrop)
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .coordinateSpace(.named("severanceMeter"))
        .clipShape(CRTCurvedBox(bow: -SeveranceBinBarMetrics.meterSag, cornerRadius: binCorner))
        .overlay { CRTCurvedBox(bow: -SeveranceBinBarMetrics.meterSag, cornerRadius: binCorner).stroke(reading == nil ? line.opacity(Light.half) : line, lineWidth: LineWeight.rule) }
        .frame(height: SeveranceBinBarMetrics.meterHeight)
        .accessibilityHidden(true)
    }
}

/// The last bin: opens Explore Agents, where agents are added to the bar or installed.
private struct SeveranceRectExploreBin: View {
    let ink: Color
    let line: Color
    let secondary: Color
    let focus: Color
    let icons: WorkspaceLook.IconStyle
    let short: Bool
    let action: () -> Void
    @State private var hovered = false
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: Gap.close) {
                CapsaGlyph(icon: .plus, style: icons, size: DesignScale.severance.glyphs.control)
                if !short {
                    Text(InterfaceLanguage.text("Explore Agents").uppercased())
                        .font(SeveranceFace.font(.label))
                        .tracking(Tracking.caps)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .foregroundStyle(hovered || focused ? ink : secondary)
            .padding(.horizontal, Gap.close)
            .frame(maxWidth: .infinity)
            .frame(height: SeveranceBinBarMetrics.height)
            .overlay {
                CRTCurvedBox(bow: -1.4, cornerRadius: binCorner)
                    .stroke(hovered ? ink : line, style: StrokeStyle(lineWidth: LineWeight.rule, dash: [3, 3]))
                if focused {
                    CRTCurvedBox(bow: -1.4, cornerRadius: binCorner)
                        .stroke(focus, lineWidth: LineWeight.frame)
                        .padding(-SeveranceBinBarMetrics.focusOutset)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($focused)
        .onHover { hovered = $0 }
        .help(InterfaceLanguage.text("Explore agents: add agents to the bar or install their CLIs"))
        .accessibilityLabel(InterfaceLanguage.text("Explore agents"))
    }
}

/// The bins' flat corner language (D-036).
private let binCorner = CGFloat(WorkspaceLayout.severance.corners.control)

/// A bin's lid and rising MDR intake chamber, drawn over the scroll view at the bin's plate
/// (#98, Love `sev-meters-show-bins` and `sev-window-show-mdr-folder`).
/// When a prompt is sent, the twin double-line doors flare outward, a double-outlined inner box
/// (`04` / `WO` style meter) glides up between them, glowing data blocks drop from the terminal into
/// the open chamber, the inner progress bar flashes, and the box retracts as the doors slowly close.
struct SeveranceBinLid: View {
    /// Probes hold a frame of the motion: the flapping lids' openness, the selected lid's,
    /// how far a sent prompt block cluster has fallen, and optionally the inner riser height.
    struct ProbeFrame {
        var flapping: Double
        var selected: Double
        var fall: Double?
        var riser: Double? = nil
        var reduced = false
    }

    static var probe: ProbeFrame?

    @ObservedObject var space: SpaceRuntime
    var binNumber: Int = 1
    var reading: SpaceMeterReading? = nil
    let selected: Bool
    let ink: Color
    let glow: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var open: Double = 0
    @State private var riser: Double = 0
    @State private var fall: Double = 0
    @State private var falling = false
    @State private var pulseBar = false
    @State private var drop: Task<Void, Never>?

    private var state: SeveranceLidState {
        .of(selected: selected, working: space.turnInProgress, attention: space.attention)
    }

    private var still: Bool { reduceMotion || Self.probe?.reduced == true }

    /// The openness a lid rests at, with nothing moving.
    private var resting: Double {
        switch state {
        case .open: 1
        case .shut, .hidden: 0
        case .flapping: still ? 1 : 0
        }
    }

    private var spaceCode: String {
        switch space.id {
        case "shell": "SH"
        case "codex": "CX"
        case "antigravity": "AG"
        case "claude": "CL"
        case "grok": "GK"
        case "gemini": "GM"
        default:
            String(space.definition.name.uppercased().filter(\.isLetter).prefix(2))
        }
    }

    var body: some View {
        let probe = Self.probe
        let shown = probe.map { selected ? $0.selected : state.flaps > 0 ? $0.flapping : 0 } ?? open
        let fallen = probe.flatMap { selected ? $0.fall : nil } ?? (falling ? fall : nil)
        let shownRiser = probe.flatMap { p -> Double? in
            guard selected else { return nil }
            return p.riser ?? (p.fall != nil ? 1.0 : 0.0)
        } ?? riser
        let basePercent = min(1, max(0.18, (reading?.percent ?? 42) / 100))

        Color.clear
            .overlay(alignment: .top) {
                SeveranceLid(ink: ink, open: shown, riser: shownRiser, glow: glow)
            }
            .overlay(alignment: .top) {
                if selected {
                    SeveranceBinRiser(
                        binNumber: binNumber,
                        code: spaceCode.isEmpty ? "MD" : spaceCode,
                        fillFraction: min(1, basePercent + (pulseBar ? 0.08 : 0)),
                        progress: shownRiser,
                        pulsing: pulseBar,
                        ink: ink,
                        glow: glow
                    )
                }
            }
            .overlay(alignment: .top) {
                // Cluster of glowing phosphor data blocks descending into the elevated MDR chamber.
                SeverancePromptBlocks(fall: fallen ?? 0, intoRiser: shownRiser > 0.1, glow: glow)
                    .opacity(fallen == nil ? 0 : 1)
            }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: selected, initial: true) {
            drop?.cancel()
            settle()
        }
        .task(id: state.flaps * 2 + (still ? 1 : 0)) { await flap() }
        .onDisappear { drop?.cancel() }
        .onChange(of: still) {
            if still {
                drop?.cancel()
                settle()
            }
        }
        .onChange(of: space.promptsSent) {
            guard selected else { return }
            drop?.cancel()
            drop = Task { await take() }
        }
        .onChange(of: space.turnInProgress) { _, working in
            guard selected, !working, !falling, riser < 0.05 else { return }
            reopen()
        }
    }

    private func settle() {
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) {
            open = resting
            riser = 0
            falling = false
            fall = 0
            pulseBar = false
        }
    }

    private func flap() async {
        let flaps = state.flaps
        guard flaps > 0, !still else {
            settle()
            return
        }
        do {
            while true {
                for index in 0..<flaps {
                    withAnimation(Self.opening(SeveranceLidTiming.open)) { open = 1 }
                    try await Task.sleep(for: .seconds(SeveranceLidTiming.open + SeveranceLidTiming.hold))
                    withAnimation(Self.closing(SeveranceLidTiming.close)) { open = 0 }
                    let gap = index < flaps - 1 ? SeveranceLidTiming.gap : 0
                    try await Task.sleep(for: .seconds(SeveranceLidTiming.close + gap))
                }
                try await Task.sleep(for: .seconds(SeveranceLidTiming.period - SeveranceLidTiming.busy(flaps)))
            }
        } catch {}
    }

    /// Deliberate Severance MDR prompt-intake sequence (`sev-meters-show-bins` & `sev-window-show-mdr-folder`):
    /// 1. Doors flare open and double-outlined inner chamber rises smoothly from the bin.
    /// 2. Glowing data blocks descend from the terminal into the chamber mouth.
    /// 3. The chamber's progress bar flashes as the blocks are absorbed.
    /// 4. The inner chamber glides back down and the twin double-line doors fold slowly shut.
    private func take() async {
        guard !still else {
            settle()
            return
        }
        // Reset fall cleanly before starting a new intake sequence.
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) {
            fall = 0
            falling = false
            pulseBar = false
        }

        // Step 1: Slowly flare the doors open and raise the double-outlined inner chamber.
        withAnimation(Self.opening(0.32)) {
            open = 1
            riser = 1
        }
        do { try await Task.sleep(for: .seconds(0.26)) } catch { return }

        // Step 2: Glowing data blocks descend into the elevated chamber.
        falling = true
        withAnimation(WorkspaceMotion.move(0.44)) { fall = 1 }
        do { try await Task.sleep(for: .seconds(0.40)) } catch { return }

        // Step 3: Absorb pulse on the inner WO-style progress bar as the blocks vanish inside.
        withAnimation(WorkspaceMotion.enter(MotionStep.state)) { pulseBar = true }
        do { try await Task.sleep(for: .seconds(0.14)) } catch { return }

        withTransaction(quiet) {
            falling = false
            fall = 0
        }
        withAnimation(WorkspaceMotion.enter(MotionStep.state)) { pulseBar = false }

        // Step 4: Slowly glide the inner chamber back down into the bin, then close the doors smoothly.
        withAnimation(Self.closing(0.32)) { riser = 0 }
        do { try await Task.sleep(for: .seconds(0.24)) } catch { return }
        withAnimation(Self.closing(0.34)) { open = 0 }
        do { try await Task.sleep(for: .seconds(0.38)) } catch { return }

        // If no agent turn is holding the bin shut, gently reopen to resting open stance after a brief beat.
        if !space.turnInProgress {
            do { try await Task.sleep(for: .seconds(0.22)) } catch { return }
            reopen()
        }
    }

    private func reopen() {
        if still { settle() } else { withAnimation(Self.opening(0.38)) { open = 1 } }
    }

    static func opening(_ duration: Double) -> Animation { WorkspaceMotion.enter(duration) }
    static func closing(_ duration: Double) -> Animation { WorkspaceMotion.move(duration) }
}

/// The double-outlined inner MDR chamber (`04` + `WO` progress bar in `sev-meters-show-bins`) that rises smoothly
/// out of the selected bin between its flared double-line doors while prompt blocks drop inside.
private struct SeveranceBinRiser: View {
    let binNumber: Int
    let code: String
    let fillFraction: Double
    var progress: Double
    let pulsing: Bool
    let ink: Color
    let glow: Double

    private static let height: CGFloat = 46

    var body: some View {
        let clamped = max(0, min(1, progress))
        let fill = Color(hex: pulsing ? SeverancePalette.focus : SeverancePalette.bloom)
        let dark = Color(hex: "#021424")
        let halo = Color(hex: SeverancePalette.halo)

        VStack(spacing: Gap.hair) {
            // Top inner cell: two-digit bin index (`04` in the show frame)
            Text(String(format: "%02d", binNumber))
                .font(SeveranceFace.font(.label))
                .tracking(Tracking.wide)
                .foregroundStyle(pulsing ? Color(hex: SeverancePalette.focus) : ink)
                .frame(maxWidth: .infinity)
                .frame(height: 16)
                .background(dark)
                .overlay(Rectangle().strokeBorder(ink.opacity(Light.full), lineWidth: LineWeight.rule))

            // Bottom inner cell: 2-letter Space mnemonic + glowing progress fill bar (`WO ████░` style)
            HStack(spacing: Gap.tight) {
                Text(code)
                    .font(SeveranceFace.font(.label))
                    .tracking(Tracking.caps)
                    .foregroundStyle(ink)
                    .frame(width: 22, alignment: .leading)
                GeometryReader { bar in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(dark)
                        Rectangle()
                            .fill(fill)
                            .frame(width: max(4, bar.size.width * fillFraction))
                            .shadow(color: halo.opacity((pulsing ? Light.full : Light.half) * glow), radius: pulsing ? 4 : 2)
                    }
                    .overlay(Rectangle().strokeBorder(ink.opacity(Light.full), lineWidth: LineWeight.rule))
                }
                .frame(height: 12)
            }
            .padding(.horizontal, Gap.tight)
            .padding(.bottom, Gap.hair)
        }
        .padding(Gap.tight)
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .background(dark)
        // Double-outlined MDR chamber frame (`sev-meters-show-bins`)
        .overlay(Rectangle().strokeBorder(ink, lineWidth: LineWeight.rule))
        .overlay(Rectangle().inset(by: 2.5).strokeBorder(ink.opacity(Light.strong), lineWidth: LineWeight.rule))
        .padding(.horizontal, Gap.close)
        .shadow(color: halo.opacity(0.55 * clamped * glow), radius: 5)
        .modifier(SeveranceRise(progress: clamped, height: Self.height))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .frame(height: Self.height + 6)
        .clipped()
        .offset(y: -(Self.height + 6))
        .opacity(clamped > 0.02 ? 1 : 0)
    }
}

private struct SeveranceRise: GeometryEffect {
    var progress: Double
    let height: CGFloat

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 0, y: (1 - progress) * (height + 8)))
    }
}

/// A sent prompt visualized as a cluster of glowing cyan phosphor data blocks descending from the
/// terminal into the open MDR bin riser (`sev-meters-show-bins`), converging subtly as they enter the box.
private struct SeverancePromptBlocks: View {
    var fall: Double
    var intoRiser: Bool
    let glow: Double
    private static let clusterHeight: CGFloat = 24
    private static let dropWindow: CGFloat = 78

    var body: some View {
        let bright = Color(hex: SeverancePalette.focus)
        let ink = Color(hex: SeverancePalette.ink)
        let bloom = Color(hex: SeverancePalette.bloom)
        let halo = Color(hex: SeverancePalette.halo)
        let baseOffset: CGFloat = intoRiser ? 44 : 0
        let travel = Self.dropWindow + Self.clusterHeight

        VStack(alignment: .center, spacing: Gap.hair) {
            HStack(spacing: Gap.hair) {
                block(width: 7, height: 5, color: ink.opacity(Light.full))
                block(width: 11, height: 5, color: bloom)
                block(width: 6, height: 5, color: ink.opacity(Light.strong))
                block(width: 9, height: 5, color: bright)
            }
            HStack(spacing: Gap.hair) {
                block(width: 10, height: 5.5, color: bright)
                block(width: 6, height: 5.5, color: bloom)
                block(width: 12, height: 5.5, color: ink)
            }
            HStack(spacing: Gap.hair) {
                block(width: 8, height: 5, color: bloom)
                block(width: 13, height: 5, color: bright)
                block(width: 7, height: 5, color: bloom.opacity(Light.full))
            }
        }
        .shadow(color: halo.opacity(0.85 * glow), radius: 4)
        .modifier(SeveranceFall(fall: fall, distance: travel))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .frame(height: Self.dropWindow)
        .clipped()
        .offset(y: -(Self.dropWindow + baseOffset))
    }

    private func block(width: CGFloat, height: CGFloat, color: Color) -> some View {
        Rectangle()
            .fill(color)
            .frame(width: width, height: height)
    }
}

/// Moves the prompt data-block cluster down by `fall` of `distance` while gently converging into the bin mouth.
private struct SeveranceFall: GeometryEffect {
    var fall: Double
    let distance: CGFloat

    var animatableData: Double {
        get { fall }
        set { fall = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let scaleX = 1.0 - 0.24 * fall
        let y = fall * distance
        let tx = size.width * (1 - scaleX) / 2
        let transform = CGAffineTransform(translationX: tx, y: y).scaledBy(x: scaleX, y: 1.0 - 0.12 * fall)
        return ProjectionTransform(transform)
    }
}
