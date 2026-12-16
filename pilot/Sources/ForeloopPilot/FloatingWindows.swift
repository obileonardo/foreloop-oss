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
    case call, joinCall

    var id: String { rawValue }

    var title: String {
        switch self {
        case .looks: InterfaceLanguage.text("Looks")
        case .settings: InterfaceLanguage.text("Settings")
        case .projects: InterfaceLanguage.text("Projects")
        case .exploreAgents: InterfaceLanguage.text("Explore Agents")
        case .approvals: InterfaceLanguage.text("Approvals")
        case .files: InterfaceLanguage.text("Project Files")
        case .call: InterfaceLanguage.text("Local Call")
        case .joinCall: InterfaceLanguage.text("Join Local Call")
        }
    }

    /// A call stands beside the terminal: you go on typing, splitting and switching Spaces while it is open.
    var staysBeside: Bool { self == .call || self == .joinCall }

    var icon: WorkspaceIcon {
        switch self {
        case .looks: .looks
        case .settings: .settings
        case .projects: .folder
        case .exploreAgents: .bot
        case .approvals: .approval
        case .files: .file
        case .call, .joinCall: .localCall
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
        case .call, .joinCall: return CGSize(width: 480, height: 320)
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
        case .call, .joinCall: CGSize(width: 480, height: 160)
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
        // The far corners, where a terminal has the least to say.
        case .call: CGSize(width: container.width, height: container.height)
        case .joinCall: CGSize(width: container.width, height: -container.height)
        }
    }
}

private extension WorkspaceStyle {
    /// How far the Space's name and the page keys reach down from the top of the window.
    var headerDepth: CGFloat {
        switch chrome {
        case .controlPanel: 48
        case .siloRegister: 140
        case .pilotHUD: 84
        case .severanceHousing: 0
        }
    }

    /// How far the Spaces reach up from the bottom of the window. The tube keeps its windows above its own.
    var spaceBarDepth: CGFloat {
        switch chrome {
        case .controlPanel: 72
        case .siloRegister: 48
        case .pilotHUD: 108
        case .severanceHousing: 0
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
    /// Handed over, not read from the model, so the last window is still there to fade once the model has let it go.
    let windows: [FloatingWindowKind]
    let style: WorkspaceStyle

    var body: some View {
        GeometryReader { geometry in
            let bounds = geometry.size
            ZStack {
                ForEach(Array(windows.enumerated()), id: \.element.id) { index, kind in
                    let isFront = index == windows.count - 1
                    FloatingWindowShell(
                        kind: kind,
                        model: model,
                        style: style,
                        containerSize: bounds,
                        isFront: isFront
                    ) {
                        windowBody(for: kind)
                    }
                    .arrives(.window)
                    .transition(.surface)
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
        case .call:
            LocalCallPanel(model: model, call: model.calls.host, guest: false)
        case .joinCall:
            LocalCallPanel(model: model, call: model.calls.guest, guest: true)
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
        if let placed = model.windowOffsets[kind] { return placed }
        var start = clamped(kind.initialOffset(in: containerSize), for: windowSize)
        // A call stands in the lower corner for a long time, so it leaves the Spaces in reach.
        if kind == .call { start.height -= style.spaceBarDepth }
        if kind == .joinCall { start.height += style.headerDepth }
        return start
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
                    .environment(\.windowIsNamed, true)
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
                .castShadow(isFront ? .window : .behind, style)
        }
        .overlay { windowBorder }
        .overlay(alignment: .bottomTrailing) {
            if !isShaded {
                resizeCornerGrip
                    .padding(Gap.tight)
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
            // Escape never ends a call that is under way.
            if isFront, !model.calls.isLive(kind) { model.closeFloatingWindow(kind) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(InterfaceLanguage.format("%@ window", InterfaceLanguage.text(kind.title)))
    }

    private var titleBarHeight: CGFloat { Height.bar }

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
            : style.secondary.opacity(Light.strong)
        return Canvas { context, size in
            var lines = Path()
            for inset in [CGFloat(2), 6, 10] {
                lines.move(to: CGPoint(x: size.width - inset, y: size.height))
                lines.addLine(to: CGPoint(x: size.width, y: size.height - inset))
            }
            context.stroke(lines, with: .color(strokeColor), lineWidth: LineWeight.rule)
        }
        .frame(width: 12, height: 12)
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
                    .stroke(Color(hex: "#010810").opacity(Light.full), lineWidth: LineWeight.heavy)
                // Crisp metallic cyan-teal perimeter border (`sev-panels-retro-os-dossier`).
                CRTCurvedBox(bow: -1.1, cornerRadius: 2)
                    .stroke(
                        isFront ? SeveranceDossierPalette.frameActive : SeveranceDossierPalette.frameInactive,
                        lineWidth: isFront ? LineWeight.rule : LineWeight.rule
                    )
            }
            .allowsHitTesting(false)
        case .siloRegister:
            let colors = SiloColors(style.siloTheme)
            Rectangle()
                .strokeBorder(isFront ? colors.rule : colors.rule.opacity(Light.half), lineWidth: isFront ? LineWeight.rule : LineWeight.rule)
                .allowsHitTesting(false)
        case .pilotHUD:
            PilotPlate(cut: 13, shoulder: true)
                .stroke(style.focus.opacity(isFront ? Light.full : Light.mid), lineWidth: LineWeight.frame)
                .overlay { if isFront { PilotLiveEdge(style: style) } }
                .allowsHitTesting(false)
        case .controlPanel:
            DrawingFrame(style: style, active: isFront)
        }
    }

    // MARK: Draggable title bar

    @ViewBuilder
    private var titleBar: some View {
        windowBar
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
            withAnimation(reduceMotion ? nil : WorkspaceMotion.move(MotionStep.menu)) {
                if isShaded { isShaded = false }
                isExpanded.toggle()
            }
        }
    }

    /// The window's name, the way to its neighbour, and its keys. The tube adds the dossier's shade and size keys.
    private var windowBar: some View {
        WindowBar(title: InterfaceLanguage.text(kind.title), icon: kind.icon, front: isFront, movable: true,
                  closeLabel: InterfaceLanguage.format("Close %@", InterfaceLanguage.text(kind.title)),
                  onClose: { model.closeFloatingWindow(kind) }) {
            if kind == .looks {
                WorkspaceButton("Settings", icon: .settings, role: .quiet, size: .small, spoken: "Open Settings") { model.openFloatingWindow(.settings) }
                    .workspaceHelp("Open Settings", shortcut: model.shortcut(.settings).label)
            } else if kind == .settings {
                WorkspaceButton("Looks", icon: .looks, role: .quiet, size: .small, spoken: "Open Looks") { model.openFloatingWindow(.looks) }
                    .workspaceHelp("Open Looks", shortcut: model.shortcut(.looks).label)
            }
            if style.onCRT {
                let kindName = InterfaceLanguage.text(kind.title)
                RetroOSWindowButton(symbol: .shade(isShaded), isFront: isFront,
                                    label: InterfaceLanguage.format(isShaded ? "Expand %@ shade" : "Shade %@ window", kindName),
                                    help: InterfaceLanguage.text(isShaded ? "Restore window" : "Shade to title bar")) {
                    withAnimation(reduceMotion ? nil : WorkspaceMotion.move(MotionStep.state)) { isShaded.toggle() }
                }
                RetroOSWindowButton(symbol: .expand(isExpanded), isFront: isFront,
                                    label: InterfaceLanguage.format(isExpanded ? "Restore %@ size" : "Expand %@ window", kindName),
                                    help: InterfaceLanguage.text(isExpanded ? "Restore default size" : "Expand window")) {
                    withAnimation(reduceMotion ? nil : WorkspaceMotion.move(MotionStep.state)) {
                        if isShaded { isShaded = false }
                        isExpanded.toggle()
                    }
                }
            }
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

/// Crisp 24 x 24 square Retro-OS window control button (`sev-panels-retro-os-dossier`), shared by both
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
                p.move(to: CGPoint(x: 6, y: y))
                p.addLine(to: CGPoint(x: size.width - 6, y: y))
                context.stroke(p, with: .color(glyphInk), lineWidth: LineWeight.frame)
            case .expand(let expanded):
                if expanded {
                    let back = CGRect(x: 8, y: 5, width: 10, height: 10)
                    let front = CGRect(x: 5, y: 8, width: 10, height: 10)
                    context.stroke(Path(back), with: .color(glyphInk.opacity(Light.full)), lineWidth: LineWeight.frame)
                    context.fill(Path(front), with: .color(fill))
                    context.stroke(Path(front), with: .color(glyphInk), lineWidth: LineWeight.frame)
                } else {
                    let box = CGRect(x: 5, y: 5, width: size.width - 10, height: size.height - 10)
                    context.stroke(Path(box), with: .color(glyphInk), lineWidth: LineWeight.frame)
                    var cap = Path()
                    cap.move(to: CGPoint(x: box.minX, y: box.minY + 2.5))
                    cap.addLine(to: CGPoint(x: box.maxX, y: box.minY + 2.5))
                    context.stroke(cap, with: .color(glyphInk), lineWidth: LineWeight.frame)
                }
            case .close:
                var p = Path()
                p.move(to: CGPoint(x: 6, y: 6))
                p.addLine(to: CGPoint(x: size.width - 6, y: size.height - 6))
                p.move(to: CGPoint(x: size.width - 6, y: 6))
                p.addLine(to: CGPoint(x: 6, y: size.height - 6))
                context.stroke(p, with: .color(glyphInk), lineWidth: LineWeight.frame)
            }
        }
        .frame(width: Height.small, height: Height.small)
        .background(fill)
        .overlay(Rectangle().strokeBorder(border, lineWidth: LineWeight.rule))
        .contentShape(Rectangle())
    }
}
