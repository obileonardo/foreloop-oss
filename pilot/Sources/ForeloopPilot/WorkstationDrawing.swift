import ForeloopCore
import GhosttyTerminal
import SwiftUI

/// The selected Boeing drafting sheet. Dimensions follow the active Ghostty pane as it resizes.
struct WorkstationDrawing: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    let width: CGFloat

    private var compact: Bool { width <= 1150 }
    private var gutter: CGFloat { compact ? 20 : 28 }
    private var instruments: Bool { model.showSidebar && !model.showThemeInspector }

    var body: some View {
        VStack(spacing: Gap.close) {
            WorkstationHeader(model: model, space: model.activeSpace, style: style)
                .id(model.activeSpaceID)
                .padding(.leading, gutter)
            VStack(spacing: compact ? 12 : 18) {
            HStack(alignment: .top, spacing: compact ? 16 : 22) {
                VStack(spacing: compact ? 7 : 10) {
                    Color.clear
                        .frame(height: 14)
                        .anchorPreference(key: DrawingAnchors.self, value: .bounds) { [.columnGutter: $0] }
                        .accessibilityHidden(true)
                        .padding(.leading, gutter)
                    HStack(spacing: 0) {
                        Color.clear
                            .frame(width: gutter)
                            .anchorPreference(key: DrawingAnchors.self, value: .bounds) { [.rowGutter: $0] }
                            .accessibilityHidden(true)
                            .offset(x: compact ? -2 : -4)
                        VStack(spacing: 0) {
                            TerminalWell(model: model, style: style)
                                .padding(1)
                            if !instruments { CompactMeters(model: model, style: style) }
                        }
                        .background(style.drawingSurface)
                        .overlay { DrawingFrame(style: style) }
                    }
                }
                if instruments {
                    WorkstationTelemetry(model: model, space: model.activeSpace, style: style, compact: compact)
                        .frame(width: compact ? 226 : min(297, max(232, (width - 48) * 0.21)))
                }
            }
            SpaceDeck(model: model, style: style, compact: compact)
                .padding(.leading, gutter)
            }
            .pageSlot(covered: model.page != nil, leading: gutter)
        }
        .padding(.top, compact ? (model.look.compactTitleBar == true ? Gap.inside : Gap.close) : Gap.inside)
        .padding(.bottom, compact ? 12 : 16)
        .padding(.leading, compact ? 12 : 22)
        .padding(.trailing, compact ? 15 : 26)
        .background { DrawingPaper(style: style) }
    }
}

/// The sheet's title line: the Space and where it works, the keys, and the session's state. It runs the full width of
/// the drawing, over the terminal, the instruments and any page.
private struct WorkstationHeader: View {
    var surface = SurfaceLight()
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle

    private var browsing: Bool { model.page != nil }

    var body: some View {
        HeaderRow(gap: Gap.inside) {
            if browsing {
                TerminalKey(model: model, showsSpace: true).padding(.leading, Gap.close).fixedSize()
            } else {
                ViewThatFits(in: .horizontal) {
                    TerminalSessionBar(space: space, projectPath: model.activeProjectPath, style: style).fixedSize()
                    TerminalSessionBar(space: space, projectPath: model.activeProjectPath, style: style, showsPath: false).fixedSize()
                    TerminalSessionBar(space: space, projectPath: model.activeProjectPath, style: style, showsPath: false).frame(width: 168)
                }
            }
            HeaderKeys(model: model)
            SessionStatus(status: space.terminalStatus).padding(.trailing, Gap.inside)
        }
        .frame(height: Height.bar)
        .background { RailSurface(style: style) }
        .background(style.drawingSurface)
        .overlay {
            Rectangle().strokeBorder(style.frameRule, lineWidth: LineWeight.rule)
                .opacity(surface.applies(to: style) ? Light.mid : 1).allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) {
            // The title line's heavier edge, as a drawing's border is ruled.
            Rectangle().fill(style.mist).frame(height: surface.applies(to: style) ? LineWeight.rule : LineWeight.strong).allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

extension WorkspaceStyle {
    var drawingSurface: Color { Color(hex: panelTones.panel) }
    var drawingStamp: Color { look.preset == .midnightGlass ? Color(hex: panelTones.chipHighlight) : ink }
}

struct DrawingFrame: View {
    var surface = SurfaceLight()
    let style: WorkspaceStyle
    var active = true

    var body: some View {
        EdgeCanvas(depth: { _ in EdgeInsets(top: 17, leading: 2, bottom: 17, trailing: 2) }) { context, size in
            let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5)
            context.stroke(Path(bounds), with: .color(style.bracket.opacity(surface.applies(to: style) ? Light.low : 0.72)), lineWidth: 1)
            let length: CGFloat = 15
            var registration = Path()
            for x in [bounds.minX, bounds.maxX] {
                for y in [bounds.minY, bounds.maxY] {
                    registration.move(to: CGPoint(x: x + (x == bounds.minX ? length : -length), y: y))
                    registration.addLine(to: CGPoint(x: x, y: y))
                    registration.addLine(to: CGPoint(x: x, y: y + (y == bounds.minY ? length : -length)))
                }
            }
            context.stroke(registration, with: .color(active ? style.drawingStamp : style.bracket), lineWidth: 1.5)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A fine point field and a coarser plotting datum surround the unprinted terminal.
struct DrawingPaper: View {
    var surface = SurfaceLight()
    let style: WorkspaceStyle

    private static let tile = NSImage(size: NSSize(width: 80, height: 80), flipped: false) { _ in
        NSColor.white.withAlphaComponent(0.25).setFill()
        for y in stride(from: 0, to: 80, by: 10) {
            for x in stride(from: 0, to: 80, by: 10) {
                NSRect(x: CGFloat(x) + 4.5, y: CGFloat(y) + 4.5, width: 1, height: 1).fill()
            }
        }
        NSColor.white.withAlphaComponent(0.48).setFill()
        NSRect(x: 3, y: 4.5, width: 4, height: 1).fill()
        NSRect(x: 4.5, y: 3, width: 1, height: 4).fill()
        return true
    }

    var body: some View {
        style.rail.overlay {
            Image(nsImage: Self.tile).renderingMode(.template).resizable(resizingMode: .tile)
                .foregroundStyle(style.mist).opacity(surface.applies(to: style) ? Light.half : 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Both gutters and the mounted terminal publish their bounds to their common layout ancestor.
enum DrawingAnchor { case columnGutter, rowGutter, activePane }

struct DrawingAnchors: PreferenceKey {
    static let defaultValue: [DrawingAnchor: Anchor<CGRect>] = [:]

    static func reduce(value: inout [DrawingAnchor: Anchor<CGRect>], nextValue: () -> [DrawingAnchor: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, latest in latest }
    }
}

struct DrawingDimensions: View {
    @ObservedObject var terminal: TerminalViewState
    let anchors: [DrawingAnchor: Anchor<CGRect>]
    let style: WorkspaceStyle

    var body: some View {
        GeometryReader { geo in
            if let selected = anchors[.activePane], let top = anchors[.columnGutter],
               let side = anchors[.rowGutter], let size = terminal.surfaceSize {
                let pane = geo[selected]
                DimensionRule(axis: .horizontal, count: Int(size.columns), style: style)
                    .frame(width: pane.width, height: 14)
                    .position(x: pane.midX, y: geo[top].midY)
                DimensionRule(axis: .vertical, count: Int(size.rows), style: style)
                    .frame(width: 14, height: pane.height)
                    .position(x: geo[side].midX, y: pane.midY)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct DimensionRule: NSViewRepresentable {
    let axis: Axis
    let count: Int
    let style: WorkspaceStyle

    func makeNSView(context: Context) -> DrawingRulerView {
        DrawingRulerView(frame: .zero)
    }

    func updateNSView(_ view: DrawingRulerView, context: Context) {
        view.axis = axis
        view.count = count
        view.lineColor = NSColor(style.bracket)
        view.inkColor = NSColor(style.mist)
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.staticText)
        view.setAccessibilityLabel(axis == .horizontal ? "Terminal columns" : "Terminal rows")
        view.setAccessibilityValue(String(count))
        view.needsDisplay = true
    }
}

/// Marks are calibrated in terminal cells. The first and last strokes are the edges of the selected pane.
final class DrawingRulerView: NSView {
    var axis: Axis = .horizontal
    var count = 0
    var lineColor = NSColor.separatorColor
    var inkColor = NSColor.labelColor

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let length = axis == .horizontal ? bounds.width : bounds.height
        guard count > 0, length > 2, let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: bounds.midX, y: bounds.midY)
        if axis == .vertical { context.rotate(by: .pi / 2) }
        context.translateBy(x: -length / 2, y: 0)

        let label = "\(count) \(InterfaceLanguage.text(axis == .horizontal ? "Columns" : "Rows").uppercased())" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .medium), .foregroundColor: inkColor, .kern: 0.4
        ]
        let size = label.size(withAttributes: attributes)
        let labelX = (length - size.width) / 2
        let gap = max(0, labelX - 7)
        let marks = NSBezierPath()
        func stroke(_ x: CGFloat, _ y: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
            marks.move(to: NSPoint(x: x, y: y))
            marks.line(to: NSPoint(x: x2, y: y2))
        }
        if gap > 0 {
            stroke(0.5, 0, gap, 0)
            stroke(length - gap, 0, length - 0.5, 0)
        }
        // Five-cell subdivisions and ten-cell major marks thin out on unusually dense panes.
        let step = length / CGFloat(count) >= 4 ? 5 : 10
        for cell in stride(from: step, to: count, by: step) {
            let x = length * CGFloat(cell) / CGFloat(count)
            if x >= gap && x <= length - gap { continue }
            let height: CGFloat = cell.isMultiple(of: 2 * step) ? 4 : 2
            stroke(x, 0, x, height)
        }
        stroke(0.5, -4, 0.5, 4)
        stroke(length - 0.5, -4, length - 0.5, 4)
        lineColor.setStroke()
        marks.lineWidth = 1
        marks.stroke()
        if length >= size.width + 6 {
            label.draw(at: NSPoint(x: labelX, y: -size.height / 2), withAttributes: attributes)
        }
    }
}
