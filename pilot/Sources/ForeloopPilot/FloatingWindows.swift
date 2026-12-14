import AppKit
import ForeloopCore
import SwiftUI

/// Measured Retro-OS Dossier palette grounded in Severance's cyan-on-navy family
/// (`sev-panels-retro-os-dossier`, Elvis's Love pick): steel-teal title bars, recessed dossier headers,
/// deep navy property panes, crisp cyan borders and dramatic overlapping depth.
enum SeveranceDossierPalette {
    static let titleBarActive = Color(hex: "#163D4F")
    static let titleBarInactive = Color(hex: "#0C2332")
    static let titleBarEdge = Color(hex: "#4C8FA6")
    static let banner = Color(hex: "#0D2737")
    static let tabRail = Color(hex: "#0A202E")
    static let tabInactive = Color(hex: "#0F2B3C")
    static let body = Color(hex: "#061724")
    static let card = Color(hex: "#0A2030")
    static let footer = Color(hex: "#0A1F2D")
    static let frameActive = Color(hex: "#84D5E0")
    static let frameInactive = Color(hex: "#325F73")
    static let divider = Color(hex: "#285468")
    static let controlFill = Color(hex: "#081C29")
    static let controlHover = Color(hex: "#19485C")
    static let ink = Color(hex: SeverancePalette.ink)
    static let secondary = Color(hex: SeverancePalette.secondary)
    static let focus = Color(hex: SeverancePalette.focus)
    static let halo = Color(hex: SeverancePalette.halo)
}

/// In-screen draggable, overlapping windows hosted inside the active layout's display surface
/// instead of displacing or squeezing the terminal monitor sideways.
enum FloatingWindowKind: String, CaseIterable, Identifiable, Hashable {
    case looks
    case settings
    case projects
    case exploreAgents
    case approvals
    case files

    var id: String { rawValue }

    var title: String {
        switch self {
        case .looks: InterfaceLanguage.text("Looks")
        case .settings: InterfaceLanguage.text("Settings")
        case .projects: InterfaceLanguage.text("Projects")
        case .exploreAgents: InterfaceLanguage.text("Explore Agents")
        case .approvals: InterfaceLanguage.text("Approvals")
        case .files: InterfaceLanguage.text("Project Files")
        }
    }

    var dossierPath: String { "FORELOOP // " + title.uppercased() }

    var dossierCode: String {
        switch self {
        case .looks: "FL-LOK / 02"
        case .settings: "FL-SYS / 01"
        case .projects: "FL-PRJ / 04"
        case .exploreAgents: "FL-AGT / 03"
        case .approvals: "FL-APR / 05"
        case .files: "FL-FIL / 06"
        }
    }

    var icon: WorkspaceIcon {
        switch self {
        case .looks: .looks
        case .settings: .settings
        case .projects: .folder
        case .exploreAgents: .bot
        case .approvals: .approval
        case .files: .file
        }
    }

    /// Chrome-aware preferred default logical size so each layout's floating window breathes naturally around its
    /// contents without leaving a dead void above the footer, always clamped cleanly to the current screen aperture.
    func preferredSize(for chrome: WindowChrome) -> CGSize {
        let onCRT = chrome == .severanceHousing
        switch self {
        case .looks: return onCRT ? CGSize(width: 780, height: 620) : CGSize(width: 740, height: 560)
        case .settings: return onCRT ? CGSize(width: 920, height: 660) : CGSize(width: 860, height: 580)
        case .projects: return CGSize(width: 500, height: 600)
        case .exploreAgents: return onCRT ? CGSize(width: 960, height: 686) : CGSize(width: 920, height: 636)
        case .approvals: return onCRT ? CGSize(width: 900, height: 590) : CGSize(width: 840, height: 540)
        case .files: return CGSize(width: 520, height: 600)
        }
    }

    /// Minimum legible size when freely dragging a floating window's edges or corners smaller.
    var minimumSize: CGSize {
        switch self {
        case .looks: CGSize(width: 520, height: 400)
        case .settings: CGSize(width: 580, height: 400)
        case .projects: CGSize(width: 340, height: 340)
        case .exploreAgents: CGSize(width: 580, height: 400)
        case .approvals: CGSize(width: 540, height: 360)
        case .files: CGSize(width: 340, height: 340)
        }
    }

    /// Expanded logical size toggled by the Retro-OS square expand control: fills nearly the full aperture.
    func expandedSize(in container: CGSize) -> CGSize {
        CGSize(
            width: max(minimumSize.width, container.width - 28),
            height: max(minimumSize.height, container.height - 20)
        )
    }

    /// Staggered default placement relative to the center of the screen aperture so overlapping
    /// windows cascade cleanly like Retro-OS dossier windows.
    func initialOffset(in container: CGSize) -> CGSize {
        let halfW = container.width * 0.16
        let halfH = container.height * 0.04
        return switch self {
        case .looks: CGSize(width: -min(halfW, 185), height: -min(halfH, 20))
        case .settings: CGSize(width: min(halfW * 0.72, 130), height: min(halfH, 18))
        case .projects: CGSize(width: -min(container.width * 0.24, 240), height: -min(halfH, 10))
        case .exploreAgents: CGSize(width: 0, height: 0)
        case .approvals: CGSize(width: min(halfW * 0.35, 56), height: min(halfH * 1.4, 28))
        case .files: CGSize(width: -min(container.width * 0.20, 190), height: min(halfH, 18))
        }
    }
}

/// Environment flag letting embedded panels know they already sit inside a draggable `FloatingWindowShell`,
/// so they avoid drawing duplicate outer title bars or redundant close buttons.
private struct EmbeddedInFloatingWindowKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var embeddedInFloatingWindow: Bool {
        get { self[EmbeddedInFloatingWindowKey.self] }
        set { self[EmbeddedInFloatingWindowKey.self] = newValue }
    }
}

/// Hosts every open floating window inside the active screen/workspace area with z-ordering,
/// click-to-focus, smooth title-bar dragging and full per-layout visual cohesion.
struct FloatingWindowsOverlay: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle

    var body: some View {
        GeometryReader { geometry in
            let bounds = geometry.size
            ZStack {
                ForEach(Array(model.openWindows.enumerated()), id: \.element.id) { index, kind in
                    let isFront = index == model.openWindows.count - 1
                    FloatingWindowShell(
                        kind: kind,
                        model: model,
                        style: style,
                        containerSize: bounds,
                        isFront: isFront
                    ) {
                        windowBody(for: kind)
                    }
                    .zIndex(Double(index + 1))
                }
            }
            .frame(width: bounds.width, height: bounds.height)
            .coordinateSpace(.named("floatingDesktop"))
        }
    }

    @ViewBuilder
    private func windowBody(for kind: FloatingWindowKind) -> some View {
        switch kind {
        case .looks:
            LooksInspector(model: model)
        case .settings:
            ForeloopSettings(model: model, style: style)
        case .projects:
            ProjectsPanel(model: model, style: style)
        case .exploreAgents:
            ExploreAgentsView(model: model, style: style)
        case .approvals:
            ApprovalsView(model: model, style: style)
        case .files:
            if let project = model.fileBrowserProject {
                ProjectFileBrowser(model: model, project: project, style: style)
                    .id(project.id)
            }
        }
    }
}

/// One draggable, freely resizable, theme-dressed window inside the screen.
private struct FloatingWindowShell<Content: View>: View {
    let kind: FloatingWindowKind
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    let containerSize: CGSize
    let isFront: Bool
    @ViewBuilder let content: () -> Content

    @State private var dragDelta: CGSize = .zero
    @State private var liveResizeFrame: (size: CGSize, offset: CGSize)?
    @State private var resizeStart: (size: CGSize, offset: CGSize)?
    @State private var isShaded = false
    @State private var isExpanded = false
    @Environment(\.severanceProgramStrength) private var crtStrength
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var maxWidth: CGFloat { max(260, containerSize.width - 20) }
    private var maxHeight: CGFloat { max(220, containerSize.height - 16) }

    private var minWidth: CGFloat { min(kind.minimumSize.width, maxWidth) }
    private var minHeight: CGFloat { min(kind.minimumSize.height, maxHeight) }

    private var unshadedSize: CGSize {
        if let live = liveResizeFrame?.size {
            return CGSize(
                width: min(maxWidth, max(minWidth, live.width)),
                height: min(maxHeight, max(minHeight, live.height))
            )
        }
        let target: CGSize = if isExpanded {
            kind.expandedSize(in: containerSize)
        } else {
            model.windowSizes[kind] ?? kind.preferredSize(for: style.chrome)
        }
        return CGSize(
            width: min(maxWidth, max(minWidth, target.width)),
            height: min(maxHeight, max(minHeight, target.height))
        )
    }

    private var windowSize: CGSize {
        let base = unshadedSize
        return CGSize(width: base.width, height: isShaded ? titleBarHeight : base.height)
    }

    private var baseOffset: CGSize {
        model.windowOffsets[kind] ?? kind.initialOffset(in: containerSize)
    }

    private func clamped(_ offset: CGSize, for size: CGSize) -> CGSize {
        let limitX = max(0, (containerSize.width - size.width) / 2 - 8)
        let limitY = max(0, (containerSize.height - size.height) / 2 - 8)
        return CGSize(
            width: min(limitX, max(-limitX, offset.width)),
            height: min(limitY, max(-limitY, offset.height))
        )
    }

    var body: some View {
        let size = windowSize
        let rawOffset = liveResizeFrame?.offset ?? CGSize(
            width: baseOffset.width + dragDelta.width,
            height: baseOffset.height + dragDelta.height
        )
        let currentOffset = clamped(rawOffset, for: size)
        let contentHeight = max(0, size.height - titleBarHeight)

        VStack(spacing: 0) {
            titleBar
            if !isShaded {
                content()
                    .environment(\.embeddedInFloatingWindow, true)
                    .environment(\.severanceProgramSize, CGSize(width: size.width, height: contentHeight))
                    .frame(width: size.width, height: contentHeight)
                    .clipped()
            }
        }
        .surfaceChrome(style)
        .frame(width: size.width, height: size.height)
        .clipShape(windowClipShape)
        // Shadow the opaque silhouette once, without rendering a blurred copy
        // of the window's text, controls and scroll views.
        .background {
            windowClipShape.fill(windowBackground)
                .shadow(color: primaryShadowColor,
                        radius: isFront ? (style.onCRT ? 24 : 22) : (style.onCRT ? 14 : 10),
                        y: isFront ? 12 : (style.onCRT ? 6 : 5))
                .shadow(color: style.onCRT && isFront ? SeveranceDossierPalette.halo.opacity(0.22 * max(0.35, crtStrength)) : .clear,
                        radius: 10)
        }
        .overlay { windowBorder }
        .overlay(alignment: .bottomTrailing) {
            if !isShaded {
                resizeCornerGrip
                    .padding(5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .overlay {
            if style.onCRT, crtStrength > 0 {
                SeveranceProgramRaster(strength: crtStrength * 0.55)
                    .clipShape(windowClipShape)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .overlay {
            if !isShaded {
                resizeHandles(currentSize: size, currentOffset: currentOffset)
            }
        }
        .offset(currentOffset)
        .simultaneousGesture(
            TapGesture().onEnded {
                if !isFront { model.focusFloatingWindow(kind) }
            }
        )
        .onExitCommand {
            if isFront { model.closeFloatingWindow(kind) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(kind.title) window")
    }

    private var titleBarHeight: CGFloat {
        40
    }

    // MARK: Free edge and corner resizing

    private enum ResizeEdge {
        case leading, trailing, top, bottom, topLeading, topTrailing, bottomLeading, bottomTrailing

        var movesLeft: Bool { self == .leading || self == .topLeading || self == .bottomLeading }
        var movesRight: Bool { self == .trailing || self == .topTrailing || self == .bottomTrailing }
        var movesTop: Bool { self == .top || self == .topLeading || self == .topTrailing }
        var movesBottom: Bool { self == .bottom || self == .bottomLeading || self == .bottomTrailing }

        @MainActor
        func cursor() -> NSCursor {
            if #available(macOS 15.0, *) {
                let position: NSCursor.FrameResizePosition = switch self {
                case .leading: .left
                case .trailing: .right
                case .top: .top
                case .bottom: .bottom
                case .topLeading: .topLeft
                case .topTrailing: .topRight
                case .bottomLeading: .bottomLeft
                case .bottomTrailing: .bottomRight
                }
                return NSCursor.frameResize(position: position, directions: .all)
            }
            return (movesLeft || movesRight) && !(movesTop || movesBottom) ? .resizeLeftRight : .resizeUpDown
        }
    }

    private func resizeResult(edge: ResizeEdge, translation: CGSize, from start: (size: CGSize, offset: CGSize)) -> (size: CGSize, offset: CGSize) {
        let padX: CGFloat = 10
        let padY: CGFloat = 8
        let minLeft = -containerSize.width / 2 + padX
        let maxRight = containerSize.width / 2 - padX
        let minTop = -containerSize.height / 2 + padY
        let maxBottom = containerSize.height / 2 - padY

        var left = start.offset.width - start.size.width / 2
        var right = start.offset.width + start.size.width / 2
        var top = start.offset.height - start.size.height / 2
        var bottom = start.offset.height + start.size.height / 2

        if edge.movesLeft {
            left = min(right - minWidth, max(minLeft, left + translation.width))
        }
        if edge.movesRight {
            right = max(left + minWidth, min(maxRight, right + translation.width))
        }
        if edge.movesTop {
            top = min(bottom - minHeight, max(minTop, top + translation.height))
        }
        if edge.movesBottom {
            bottom = max(top + minHeight, min(maxBottom, bottom + translation.height))
        }

        let newSize = CGSize(width: right - left, height: bottom - top)
        let newOffset = CGSize(width: (left + right) / 2, height: (top + bottom) / 2)
        return (newSize, newOffset)
    }

    @ViewBuilder
    private func resizeHandles(currentSize: CGSize, currentOffset: CGSize) -> some View {
        let edgeThickness: CGFloat = 7
        let cornerSize: CGFloat = 15
        ZStack {
            // Left and right edges
            HStack(spacing: 0) {
                resizeHitZone(.leading, currentSize: currentSize, currentOffset: currentOffset)
                    .frame(width: edgeThickness)
                    .padding(.vertical, cornerSize)
                Spacer(minLength: 0)
                resizeHitZone(.trailing, currentSize: currentSize, currentOffset: currentOffset)
                    .frame(width: edgeThickness)
                    .padding(.vertical, cornerSize)
            }
            // Top and bottom edges (top kept clear of title-bar buttons)
            VStack(spacing: 0) {
                resizeHitZone(.top, currentSize: currentSize, currentOffset: currentOffset)
                    .frame(height: 5)
                    .padding(.leading, cornerSize)
                    .padding(.trailing, 108)
                Spacer(minLength: 0)
                resizeHitZone(.bottom, currentSize: currentSize, currentOffset: currentOffset)
                    .frame(height: edgeThickness)
                    .padding(.horizontal, cornerSize)
            }
            // Four corners (top-trailing offset slightly outward so it never clips the close button)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    resizeHitZone(.topLeading, currentSize: currentSize, currentOffset: currentOffset)
                        .frame(width: cornerSize, height: 10)
                    Spacer(minLength: 0)
                    resizeHitZone(.topTrailing, currentSize: currentSize, currentOffset: currentOffset)
                        .frame(width: 9, height: 9)
                }
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    resizeHitZone(.bottomLeading, currentSize: currentSize, currentOffset: currentOffset)
                        .frame(width: cornerSize, height: cornerSize)
                    Spacer(minLength: 0)
                    resizeHitZone(.bottomTrailing, currentSize: currentSize, currentOffset: currentOffset)
                        .frame(width: cornerSize + 4, height: cornerSize + 4)
                }
            }
        }
    }

    private func resizeHitZone(_ edge: ResizeEdge, currentSize: CGSize, currentOffset: CGSize) -> some View {
        ResizeCursorArea(cursor: edge.cursor())
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named("floatingDesktop"))
                    .onChanged { value in
                        if !isFront { model.focusFloatingWindow(kind) }
                        if resizeStart == nil {
                            if isExpanded { isExpanded = false }
                            resizeStart = (size: currentSize, offset: currentOffset)
                        }
                        if let start = resizeStart {
                            liveResizeFrame = resizeResult(edge: edge, translation: value.translation, from: start)
                        }
                    }
                    .onEnded { value in
                        if let start = resizeStart {
                            let final = resizeResult(edge: edge, translation: value.translation, from: start)
                            model.windowSizes[kind] = final.size
                            model.windowOffsets[kind] = clamped(final.offset, for: final.size)
                        }
                        resizeStart = nil
                        liveResizeFrame = nil
                    }
            )
    }

    private var resizeCornerGrip: some View {
        let strokeColor: Color = style.onCRT
            ? (isFront ? SeveranceDossierPalette.titleBarEdge : SeveranceDossierPalette.divider)
            : style.secondary.opacity(0.65)
        return Canvas { context, size in
            var lines = Path()
            for inset in [CGFloat(2), 6, 10] {
                lines.move(to: CGPoint(x: size.width - inset, y: size.height))
                lines.addLine(to: CGPoint(x: size.width, y: size.height - inset))
            }
            context.stroke(lines, with: .color(strokeColor), lineWidth: 1.2)
        }
        .frame(width: 12, height: 12)
    }

    private var primaryShadowColor: Color {
        if style.onCRT {
            return Color(hex: "#00060D").opacity(isFront ? 0.84 : 0.64)
        }
        return .black.opacity(style.isDark ? (isFront ? 0.56 : 0.34) : (isFront ? 0.22 : 0.12))
    }

    private var windowClipShape: AnyShape {
        switch style.chrome {
        case .severanceHousing:
            AnyShape(CRTCurvedBox(bow: -1.1, cornerRadius: 2))
        case .siloRegister:
            AnyShape(Rectangle())
        case .pilotHUD:
            AnyShape(PilotPlate(cut: 13, shoulder: true))
        case .controlPanel:
            AnyShape(RoundedRectangle(cornerRadius: style.modalRadius))
        }
    }

    private var windowBackground: Color {
        switch style.chrome {
        case .severanceHousing:
            SeveranceDossierPalette.body
        case .siloRegister:
            SiloColors(style.siloTheme).ground
        case .pilotHUD:
            Color(hex: style.pilot.panel)
        case .controlPanel:
            Color(hex: style.panelTones.panel)
        }
    }

    @ViewBuilder
    private var windowBorder: some View {
        switch style.chrome {
        case .severanceHousing:
            ZStack {
                // Razor-sharp outer dark cut-out so overlapping teal-rimmed windows separate cleanly.
                CRTCurvedBox(bow: -1.1, cornerRadius: 2)
                    .stroke(Color(hex: "#010810").opacity(0.92), lineWidth: 2.6)
                // Crisp metallic cyan-teal perimeter border (`sev-panels-retro-os-dossier`).
                CRTCurvedBox(bow: -1.1, cornerRadius: 2)
                    .stroke(
                        isFront ? SeveranceDossierPalette.frameActive : SeveranceDossierPalette.frameInactive,
                        lineWidth: isFront ? 1.25 : 1.0
                    )
            }
            .allowsHitTesting(false)
        case .siloRegister:
            let colors = SiloColors(style.siloTheme)
            Rectangle()
                .strokeBorder(isFront ? colors.rule : colors.rule.opacity(0.52), lineWidth: isFront ? 1.25 : 1)
                .allowsHitTesting(false)
        case .pilotHUD:
            PilotPlate(cut: 13, shoulder: true)
                .stroke(style.focus.opacity(isFront ? 0.9 : 0.45), lineWidth: 1.5)
                .overlay { if isFront { PilotLiveEdge(style: style) } }
                .allowsHitTesting(false)
        case .controlPanel:
            DrawingFrame(style: style, active: isFront)
        }
    }

    // MARK: Draggable title bar

    @ViewBuilder
    private var titleBar: some View {
        Group {
            if style.chrome == .severanceHousing {
                severanceRetroTitleBar
            } else {
                standardTitleBar
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .named("floatingDesktop"))
                .onChanged { value in
                    if !isFront { model.focusFloatingWindow(kind) }
                    dragDelta = value.translation
                }
                .onEnded { value in
                    let finalOffset = clamped(CGSize(
                        width: baseOffset.width + value.translation.width,
                        height: baseOffset.height + value.translation.height
                    ), for: windowSize)
                    model.windowOffsets[kind] = finalOffset
                    dragDelta = .zero
                }
        )
        .onTapGesture(count: 2) {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
                if isShaded { isShaded = false }
                isExpanded.toggle()
            }
        }
    }

    /// Retro-OS Dossier title bar (`sev-panels-retro-os-dossier`): steel-teal header band, square emblem,
    /// tracked system path, telemetry code and three crisp 22 x 22 square window buttons (`-`, square, `x`).
    private var severanceRetroTitleBar: some View {
        HStack(spacing: 10) {
            // Square window emblem
            ZStack {
                Rectangle()
                    .fill(SeveranceDossierPalette.controlFill)
                    .frame(width: 22, height: 22)
                    .overlay(Rectangle().strokeBorder(
                        isFront ? SeveranceDossierPalette.titleBarEdge : SeveranceDossierPalette.frameInactive,
                        lineWidth: 1
                    ))
                CapsaGlyph(icon: kind.icon, style: style.look.icons, size: 14)
                    .foregroundStyle(isFront ? SeveranceDossierPalette.ink : SeveranceDossierPalette.secondary)
            }

            Text(kind.dossierPath)
                .font(SeveranceFace.font(13.5))
                .tracking(1.05)
                .foregroundStyle(isFront ? SeveranceDossierPalette.ink : SeveranceDossierPalette.secondary)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 10)

            Text(kind.dossierCode)
                .font(SeveranceFace.font(11.5))
                .tracking(0.85)
                .foregroundStyle(SeveranceDossierPalette.secondary.opacity(isFront ? 0.92 : 0.62))
                .lineLimit(1)
                .padding(.trailing, 2)

            // Three crisp Retro-OS square window controls: shade (-), expand/restore ([]), close (x).
            HStack(spacing: 6) {
                RetroOSWindowButton(
                    symbol: .shade(isShaded),
                    isFront: isFront,
                    label: isShaded ? "Expand \(kind.title) shade" : "Shade \(kind.title) window",
                    help: isShaded ? "Restore window" : "Shade to title bar"
                ) {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
                        isShaded.toggle()
                    }
                }
                RetroOSWindowButton(
                    symbol: .expand(isExpanded),
                    isFront: isFront,
                    label: isExpanded ? "Restore \(kind.title) size" : "Expand \(kind.title) window",
                    help: isExpanded ? "Restore default size" : "Expand window"
                ) {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
                        if isShaded { isShaded = false }
                        isExpanded.toggle()
                    }
                }
                RetroOSWindowButton(
                    symbol: .close,
                    isFront: isFront,
                    label: "Close \(kind.title)",
                    help: "Close \(kind.title) (Escape)"
                ) {
                    model.closeFloatingWindow(kind)
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: titleBarHeight)
        .background {
            ZStack(alignment: .top) {
                isFront ? SeveranceDossierPalette.titleBarActive : SeveranceDossierPalette.titleBarInactive
                // Subtle top brushed-steel highlight along the Retro-OS title bar bevel
                Rectangle()
                    .fill(SeveranceDossierPalette.ink.opacity(isFront ? 0.22 : 0.06))
                    .frame(height: 1)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(isFront ? SeveranceDossierPalette.titleBarEdge : SeveranceDossierPalette.divider)
                .frame(height: 1)
        }
    }

    private var standardTitleBar: some View {
        HStack(spacing: 8) {
            dragGrip
            titleBadge
            Spacer(minLength: 8)
            crossJumpAction
            closeButton
        }
        .padding(.horizontal, 16)
        .frame(height: titleBarHeight)
        .background(titleBarBackground)
        .overlay(alignment: .bottom) {
            titleBarDivider
        }
    }

    /// Subtle grip dots indicating the bar can be dragged to move the window.
    private var dragGrip: some View {
        let dotColor: Color = switch style.chrome {
        case .severanceHousing: Color(hex: SeverancePalette.secondary).opacity(isFront ? 0.9 : 0.5)
        case .siloRegister: SiloColors(style.siloTheme).dim.opacity(isFront ? 0.85 : 0.45)
        case .pilotHUD: style.ink.opacity(isFront ? 0.75 : 0.4)
        case .controlPanel: style.mist.opacity(isFront ? 0.85 : 0.45)
        }
        return VStack(spacing: 2.5) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 2.5) {
                    Rectangle().fill(dotColor).frame(width: 2, height: 2)
                    Rectangle().fill(dotColor).frame(width: 2, height: 2)
                }
            }
        }
        .padding(.trailing, 2)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var titleBadge: some View {
        switch style.chrome {
        case .severanceHousing:
            EmptyView()
        case .siloRegister:
            let colors = SiloColors(style.siloTheme)
            HStack(spacing: 8) {
                CapsaGlyph(icon: kind.icon, style: style.look.icons, size: 22, layout: .silo, framed: true)
                    .foregroundStyle(isFront ? colors.ink : colors.dim)
                Text(verbatim: "+/--")
                    .font(SiloType.mono(11.5, .bold))
                    .foregroundStyle(colors.dim)
                    .accessibilityHidden(true)
                Text(kind.title.uppercased())
                    .font(SiloType.label(12.5, .bold))
                    .tracking(1.1)
                    .foregroundStyle(isFront ? colors.ink : colors.dim)
            }
            .accessibilityAddTraits(.isHeader)
        case .pilotHUD:
            HStack(spacing: 8) {
                CapsaGlyph(icon: kind.icon, style: style.look.icons, size: 15, layout: .roadster)
                    .foregroundStyle(isFront ? style.accentInk : style.ink)
                    .frame(width: 22, height: 20)
                    .background(isFront ? style.focus : .clear)
                Text(kind.title.uppercased())
                    .font(PilotType.title(13.5, weight: .bold))
                    .tracking(1.0)
            }
            .foregroundStyle(style.ink)
            .accessibilityAddTraits(.isHeader)
        case .controlPanel:
            WorkstationTitlePlate(title: kind.title, icon: kind.icon, style: style, active: isFront)
        }
    }

    /// Quick jump between Settings and Looks so both stay one click apart.
    @ViewBuilder
    private var crossJumpAction: some View {
        if kind == .looks {
            quickLinkButton(title: InterfaceLanguage.text("Settings"), icon: .settings, shortcut: model.shortcut(.settings).label) {
                model.openFloatingWindow(.settings)
            }
        } else if kind == .settings {
            quickLinkButton(title: InterfaceLanguage.text("Looks"), icon: .looks, shortcut: model.shortcut(.looks).label) {
                model.openFloatingWindow(.looks)
            }
        }
    }

    private func quickLinkButton(title: String, icon: WorkspaceIcon, shortcut: String, action: @escaping () -> Void) -> some View {
        let onSilo = style.chrome == .siloRegister
        let siloColors = SiloColors(style.siloTheme)
        let fg: Color = onSilo ? siloColors.ink : style.secondary
        let stroke: Color = onSilo ? siloColors.rule.opacity(0.8) : style.border
        return Button(action: action) {
            HStack(spacing: 6) {
                CapsaGlyph(icon: icon, style: style.look.icons, size: onSilo ? 15 : 13, layout: style.layout)
                Text(onSilo ? title.uppercased() : title)
                    .font(style.monoFont(size: 11, weight: .semibold))
                    .tracking(onSilo ? 0.7 : 0.5)
            }
            .foregroundStyle(fg)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(onSilo ? siloColors.ground.opacity(0.55) : .clear)
            .overlay(RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(stroke, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open \(title) (\(shortcut))")
        .accessibilityLabel("Open \(title)")
    }

    private var closeButton: some View {
        let onSilo = style.chrome == .siloRegister
        let siloColors = SiloColors(style.siloTheme)
        let fg: Color = onSilo ? siloColors.ink : style.ink
        let stroke: Color = onSilo ? siloColors.rule.opacity(0.8) : style.border
        return Button { model.closeFloatingWindow(kind) } label: {
            HStack(spacing: 5) {
                if onSilo {
                    Text("ESC")
                        .font(SiloType.mono(10, .bold))
                        .tracking(0.7)
                }
                CapsaGlyph(icon: .close, style: style.look.icons, size: 13, layout: style.layout)
            }
            .foregroundStyle(fg)
            .padding(.horizontal, onSilo ? 9 : 8)
            .frame(height: 26)
            .background(onSilo ? siloColors.ground.opacity(0.55) : .clear)
            .overlay(RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(stroke, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .surfaceFocusRing(style)
        .accessibilityLabel("Close \(kind.title)")
        .help("Close \(kind.title) (Escape)")
    }

    @ViewBuilder
    private var titleBarBackground: some View {
        switch style.chrome {
        case .severanceHousing:
            SeveranceDossierPalette.titleBarActive
        case .siloRegister:
            SiloHeaderBandFill(active: isFront, theme: style.siloTheme)
        case .pilotHUD:
            style.focus.opacity(isFront ? 0.16 : 0.05)
        case .controlPanel:
            style.drawingSurface
        }
    }

    @ViewBuilder
    private var titleBarDivider: some View {
        switch style.chrome {
        case .severanceHousing:
            Rectangle().fill(SeveranceDossierPalette.titleBarEdge).frame(height: 1)
        case .siloRegister:
            Rectangle().fill(SiloColors(style.siloTheme).rule).frame(height: 1)
        case .pilotHUD:
            Rectangle().fill(style.rim).frame(height: 1)
        case .controlPanel:
            Rectangle().fill(style.bracket).frame(height: 1)
        }
    }
}

/// Invisible AppKit cursor rectangle so hovering any floating-window edge or corner shows macOS's native resize pointer.
private struct ResizeCursorArea: NSViewRepresentable {
    let cursor: NSCursor

    func makeNSView(context: Context) -> CursorView {
        let view = CursorView()
        view.cursor = cursor
        return view
    }

    func updateNSView(_ nsView: CursorView, context: Context) {
        if nsView.cursor !== cursor {
            nsView.cursor = cursor
            nsView.window?.invalidateCursorRects(for: nsView)
        }
    }

    final class CursorView: NSView {
        var cursor: NSCursor = .arrow

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: cursor)
        }
    }
}

/// Crisp 22 x 22 square Retro-OS window control button (`sev-panels-retro-os-dossier`), shared by both
/// floating windows and Severance modal dialogs for consistent sizing, legibility and tactile feedback.
struct RetroOSWindowButton: View {
    enum Symbol {
        case shade(Bool)
        case expand(Bool)
        case close
    }

    let symbol: Symbol
    let isFront: Bool
    let label: String
    let help: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            EmptyView()
        }
        .buttonStyle(RetroOSWindowButtonStyle(symbol: symbol, isFront: isFront, hovered: hovered))
        .onHover { hovered = $0 }
        .help(help)
        .accessibilityLabel(label)
    }
}

private struct RetroOSWindowButtonStyle: ButtonStyle {
    let symbol: RetroOSWindowButton.Symbol
    let isFront: Bool
    let hovered: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let glyphInk: Color = pressed
            ? SeveranceDossierPalette.body
            : hovered ? SeveranceDossierPalette.focus : (isFront ? SeveranceDossierPalette.ink : SeveranceDossierPalette.secondary)
        let fill: Color = pressed
            ? SeveranceDossierPalette.ink
            : hovered ? SeveranceDossierPalette.controlHover : SeveranceDossierPalette.controlFill
        let border: Color = pressed || hovered
            ? SeveranceDossierPalette.ink
            : (isFront ? SeveranceDossierPalette.titleBarEdge : SeveranceDossierPalette.frameInactive)

        Canvas { context, size in
            switch symbol {
            case .shade(let shaded):
                var p = Path()
                let y = shaded ? size.height * 0.36 : size.height * 0.68
                p.move(to: CGPoint(x: 5, y: y))
                p.addLine(to: CGPoint(x: size.width - 5, y: y))
                context.stroke(p, with: .color(glyphInk), lineWidth: 1.75)
            case .expand(let expanded):
                if expanded {
                    let back = CGRect(x: 7, y: 4.5, width: 9.5, height: 9.5)
                    let front = CGRect(x: 4.5, y: 7, width: 9.5, height: 9.5)
                    context.stroke(Path(back), with: .color(glyphInk.opacity(0.78)), lineWidth: 1.35)
                    context.fill(Path(front), with: .color(fill))
                    context.stroke(Path(front), with: .color(glyphInk), lineWidth: 1.45)
                } else {
                    let box = CGRect(x: 4.5, y: 4.5, width: size.width - 9, height: size.height - 9)
                    context.stroke(Path(box), with: .color(glyphInk), lineWidth: 1.45)
                    var cap = Path()
                    cap.move(to: CGPoint(x: box.minX, y: box.minY + 2))
                    cap.addLine(to: CGPoint(x: box.maxX, y: box.minY + 2))
                    context.stroke(cap, with: .color(glyphInk), lineWidth: 1.75)
                }
            case .close:
                var p = Path()
                p.move(to: CGPoint(x: 5.5, y: 5.5))
                p.addLine(to: CGPoint(x: size.width - 5.5, y: size.height - 5.5))
                p.move(to: CGPoint(x: size.width - 5.5, y: 5.5))
                p.addLine(to: CGPoint(x: 5.5, y: size.height - 5.5))
                context.stroke(p, with: .color(glyphInk), lineWidth: 1.7)
            }
        }
        .frame(width: 22, height: 22)
        .background(fill)
        .overlay(Rectangle().strokeBorder(border, lineWidth: 1.1))
        .contentShape(Rectangle())
    }
}

// MARK: Shared Severance Retro-OS Dossier Primitives

/// Recessed identity header banner matching the top property block in `sev-panels-retro-os-dossier`.
struct SeveranceDossierBanner<Trailing: View>: View {
    let title: String
    let subtitle: String
    let badgeCode: String
    let icon: WorkspaceIcon?
    var useCrestMark: Bool = false
    let iconStyle: WorkspaceLook.IconStyle
    @ViewBuilder var trailing: () -> Trailing

    init(
        title: String,
        subtitle: String,
        badgeCode: String,
        icon: WorkspaceIcon? = nil,
        useCrestMark: Bool = false,
        iconStyle: WorkspaceLook.IconStyle,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.subtitle = subtitle
        self.badgeCode = badgeCode
        self.icon = icon
        self.useCrestMark = useCrestMark
        self.iconStyle = iconStyle
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 16) {
            // Framed dossier emblem plate
            ZStack {
                Rectangle()
                    .fill(SeveranceDossierPalette.body)
                    .frame(width: 46, height: 46)
                    .overlay(Rectangle().strokeBorder(SeveranceDossierPalette.titleBarEdge, lineWidth: 1.1))
                if useCrestMark {
                    ThemeLogoMark(
                        layout: .severance,
                        color: SeveranceDossierPalette.ink,
                        secondary: SeveranceDossierPalette.secondary,
                        size: 28
                    )
                } else if let icon {
                    CapsaGlyph(icon: icon, style: iconStyle, size: 24)
                        .foregroundStyle(SeveranceDossierPalette.ink)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(title.uppercased())
                    .font(SeveranceFace.font(19))
                    .tracking(1.1)
                    .foregroundStyle(SeveranceDossierPalette.ink)
                    .lineLimit(1)
                Text(subtitle.uppercased())
                    .font(SeveranceFace.font(12.5))
                    .tracking(0.85)
                    .foregroundStyle(SeveranceDossierPalette.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 12)

            VStack(alignment: .trailing, spacing: 6) {
                Text(badgeCode)
                    .font(SeveranceFace.font(11.5))
                    .tracking(0.9)
                    .foregroundStyle(SeveranceDossierPalette.secondary)
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .background(SeveranceDossierPalette.body)
                    .overlay(Rectangle().strokeBorder(SeveranceDossierPalette.divider, lineWidth: 1))
                trailing()
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(SeveranceDossierPalette.banner)
        .overlay(alignment: .bottom) {
            Rectangle().fill(SeveranceDossierPalette.divider).frame(height: 1)
        }
    }
}

/// Retro-OS joined horizontal tab bar (`General | Security | Metadata | Audit` in `sev-panels-retro-os-dossier`).
struct SeveranceDossierTabBar<Tab: Hashable & Identifiable>: View {
    let tabs: [Tab]
    @Binding var selection: Tab
    let label: (Tab) -> String
    var onSelect: ((Tab) -> Void)? = nil

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(tabs) { tab in
                let selected = selection == tab
                Button {
                    selection = tab
                    onSelect?(tab)
                } label: {
                    Text(label(tab).uppercased())
                        .font(SeveranceFace.font(13.5))
                        .tracking(0.8)
                        .lineLimit(1)
                        .foregroundStyle(selected ? SeveranceDossierPalette.focus : SeveranceDossierPalette.secondary)
                        .padding(.horizontal, 16)
                        .frame(height: selected ? 36 : 32)
                        .background(selected ? SeveranceDossierPalette.body : SeveranceDossierPalette.tabInactive)
                        .overlay(alignment: .top) {
                            Rectangle()
                                .fill(selected ? SeveranceDossierPalette.ink : SeveranceDossierPalette.divider)
                                .frame(height: selected ? 2 : 1)
                        }
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(selected ? SeveranceDossierPalette.titleBarEdge : SeveranceDossierPalette.divider)
                                .frame(width: 1)
                        }
                        .overlay(alignment: .trailing) {
                            Rectangle()
                                .fill(selected ? SeveranceDossierPalette.titleBarEdge : SeveranceDossierPalette.divider)
                                .frame(width: 1)
                        }
                        .overlay(alignment: .bottom) {
                            if !selected {
                                Rectangle()
                                    .fill(SeveranceDossierPalette.titleBarEdge)
                                    .frame(height: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .background(alignment: .bottom) {
            VStack(spacing: 0) {
                SeveranceDossierPalette.tabRail
                Rectangle()
                    .fill(SeveranceDossierPalette.titleBarEdge)
                    .frame(height: 1)
            }
        }
    }
}

/// Compact Retro-OS uppercase section header with full-width hairline divider inside dossier panes.
struct SeveranceDossierSectionHeader: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(title.uppercased())
                    .font(SeveranceFace.font(14.5))
                    .tracking(1.0)
                    .foregroundStyle(SeveranceDossierPalette.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if let detail {
                    Text(detail.uppercased())
                        .font(SeveranceFace.font(12.5))
                        .tracking(0.8)
                        .foregroundStyle(SeveranceDossierPalette.secondary)
                }
            }
            Rectangle()
                .fill(SeveranceDossierPalette.divider)
                .frame(height: 1)
        }
    }
}

/// Square-bordered Retro-OS footer bar with glowing live status indicator and right-aligned action buttons.
struct SeveranceDossierFooter<Actions: View>: View {
    let status: String
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        HStack(spacing: 12) {
            Rectangle()
                .fill(SeveranceDossierPalette.ink)
                .frame(width: 8, height: 8)
                .shadow(color: SeveranceDossierPalette.halo.opacity(0.8), radius: 3)
                .accessibilityHidden(true)
            Text(status.uppercased())
                .font(SeveranceFace.font(12.5))
                .tracking(0.85)
                .foregroundStyle(SeveranceDossierPalette.secondary)
                .lineLimit(1)
            Spacer(minLength: 10)
            actions()
        }
        .padding(.leading, 24)
        .padding(.trailing, 28)
        .frame(height: 52)
        .background(SeveranceDossierPalette.footer)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(SeveranceDossierPalette.divider)
                .frame(height: 1)
        }
    }
}

/// Crisp Retro-OS square action key used in dossier banners and footers.
struct SeveranceDossierActionButton: View {
    let title: String
    var icon: WorkspaceIcon? = nil
    var primary: Bool = false
    let iconStyle: WorkspaceLook.IconStyle
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icon {
                    CapsaGlyph(icon: icon, style: iconStyle, size: 14)
                }
                Text(title.uppercased())
                    .font(SeveranceFace.font(12.5))
                    .tracking(0.8)
                    .lineLimit(1)
            }
            .foregroundStyle(primary ? SeveranceDossierPalette.body : (hovered ? SeveranceDossierPalette.focus : SeveranceDossierPalette.ink))
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(
                primary
                    ? (hovered ? SeveranceDossierPalette.focus : SeveranceDossierPalette.ink)
                    : (hovered ? SeveranceDossierPalette.controlHover : SeveranceDossierPalette.controlFill)
            )
            .overlay(
                Rectangle().strokeBorder(
                    primary || hovered ? SeveranceDossierPalette.ink : SeveranceDossierPalette.titleBarEdge,
                    lineWidth: 1.1
                )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}
