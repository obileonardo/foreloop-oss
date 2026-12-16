import ForeloopCore
import GhosttyTerminal
import SwiftUI

/// The upper-right drawing plots the tab's real split tree and identifies the focused pane.
struct TerminalProjection: View {
    @ObservedObject var terminal: TerminalViewState
    let tab: TerminalTab
    let style: WorkspaceStyle

    private var reading: String {
        guard let grid = terminal.surfaceSize else { return InterfaceLanguage.text("Waiting for terminal") }
        return "\(grid.columns) × \(grid.rows)"
    }

    static func spokenGrid(for tab: TerminalTab, grid: TerminalGridMetrics?) -> String {
        let panes = tab.layout.paneIDs
        let dimensions = grid.map { "\($0.columns) columns, \($0.rows) rows" } ?? "Waiting for terminal"
        guard let index = panes.firstIndex(of: tab.selectedPaneID) else { return dimensions }
        return "Pane \(index + 1) of \(panes.count), \(dimensions)"
    }

    private var ground: Color { style.isDark ? Color(hex: style.panelTones.backdropBottom) : style.mist }
    private var whiteprint: Color { style.isDark ? style.mist : style.drawingSurface }

    var body: some View {
        VStack(alignment: .leading, spacing: Gap.hair) {
            HStack(alignment: .firstTextBaseline) {
                Text(InterfaceLanguage.text("Terminal grid"))
                    .textCase(.uppercase)
                    .font(style.monoFont(.label, weight: .medium))
                    .foregroundStyle(whiteprint.opacity(Light.full))
                Spacer()
                Text(reading)
                    .font(style.monoFont(.label, weight: .semibold))
                    .foregroundStyle(whiteprint)
            }
            Canvas { context, size in
                let drawing = CGRect(x: 0, y: 0, width: 1000, height: 1000)
                var frames: [UUID: CGRect] = [:]
                tab.layout.place(in: drawing, frames: &frames)
                guard let selected = frames[tab.selectedPaneID],
                      let viewport = terminal.attachedPlatformView?.bounds, viewport.width > 0, viewport.height > 0 else { return }

                let aspect = (viewport.width / selected.width) / (viewport.height / selected.height)
                // Leave room for the two dimension lines outside the plotted pane.
                let depth = min(19.0, size.height * 0.19)
                let width = min((size.width - 48) / (1 + 0.43 / aspect),
                                (size.height - 14 - depth) / (0.18 + 0.60 / aspect))
                let height = width / aspect
                guard width > 0, height > 0 else { return }
                let origin = CGPoint(x: (size.width - width - 0.43 * height) / 2 + 1,
                                     y: (size.height - depth - 0.60 * height - 0.18 * width) / 2 + 0.18 * width - 2)
                func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                    CGPoint(x: origin.x + x * width + y * 0.43 * height,
                            y: origin.y - x * 0.18 * width + y * 0.60 * height)
                }
                func line(_ a: CGPoint, _ b: CGPoint, _ ink: Color, _ weight: CGFloat = 1) {
                    var path = Path()
                    path.move(to: a)
                    path.addLine(to: b)
                    context.stroke(path, with: .color(ink), lineWidth: weight)
                }
                func outline(_ rect: CGRect) -> Path {
                    var path = Path()
                    path.move(to: point(rect.minX, rect.minY))
                    path.addLine(to: point(rect.maxX, rect.minY))
                    path.addLine(to: point(rect.maxX, rect.maxY))
                    path.addLine(to: point(rect.minX, rect.maxY))
                    path.closeSubpath()
                    return path
                }

                // The construction marks share axes with the selected pane.
                let target = point(selected.midX / drawing.width, selected.midY / drawing.height)
                let ink = whiteprint.opacity(Light.mid)
                for x in stride(from: CGFloat(0), through: size.width, by: 12) {
                    for y in stride(from: CGFloat(4), to: size.height, by: 12) {
                        context.fill(Path(CGRect(x: x, y: y, width: 1, height: 1)), with: .color(ink))
                    }
                }
                for x in [CGFloat(4), size.width - 4] {
                    for y in [CGFloat(4), size.height - 4] {
                        line(.init(x: x - 4, y: y), .init(x: x + 4, y: y), whiteprint, 0.8)
                        line(.init(x: x, y: y - 4), .init(x: x, y: y + 4), whiteprint, 0.8)
                    }
                }
                line(CGPoint(x: 0, y: target.y), CGPoint(x: size.width, y: target.y), ink, 0.5)
                line(CGPoint(x: target.x, y: 0), CGPoint(x: target.x, y: size.height), ink, 0.5)
                let quiet = whiteprint.opacity(Light.half)
                let sheet = outline(CGRect(x: 0, y: 0, width: 1, height: 1))
                // Project the same split tree down onto its footprint. Guides still line up after a resize.
                for drop in [depth, depth * 0.5] {
                    let offset = CGAffineTransform(translationX: 0, y: drop)
                    context.fill(sheet.applying(offset), with: .color(whiteprint.opacity(Light.faint)))
                    for frame in frames.values {
                        let pane = frame.applying(CGAffineTransform(scaleX: 0.001, y: 0.001))
                        context.stroke(outline(pane).applying(offset), with: .color(quiet), lineWidth: LineWeight.rule)
                    }
                }
                for p in [point(0, 0), point(1, 0), point(1, 1), point(0, 1)] {
                    let bottom = CGPoint(x: p.x, y: p.y + depth)
                    line(p, bottom, quiet, 0.7)
                    context.fill(Path(CGRect(x: bottom.x - 1, y: bottom.y - 1, width: 2, height: 2)),
                                 with: .color(whiteprint))
                }
                context.fill(sheet, with: .color(ground))
                for (id, frame) in frames {
                    let pane = frame.applying(CGAffineTransform(scaleX: 0.001, y: 0.001))
                    let edge = outline(pane)
                    if id == tab.selectedPaneID {
                        context.fill(edge, with: .color(whiteprint.opacity(Light.soft)))
                        // The selected pane's cell grid is sampled every ten columns and five rows.
                        if let grid = terminal.surfaceSize, grid.columns > 0, grid.rows > 0 {
                            for col in stride(from: 10, to: Int(grid.columns), by: 10) {
                                let x = pane.minX + CGFloat(col) / CGFloat(grid.columns) * pane.width
                                line(point(x, pane.minY), point(x, pane.maxY), quiet, 0.5)
                            }
                            for row in stride(from: 5, to: Int(grid.rows), by: 5) {
                                let y = pane.minY + CGFloat(row) / CGFloat(grid.rows) * pane.height
                                line(point(pane.minX, y), point(pane.maxX, y), quiet, 0.5)
                            }
                        }
                    }
                    context.stroke(edge, with: .color(id == tab.selectedPaneID ? whiteprint : quiet),
                                   lineWidth: id == tab.selectedPaneID ? LineWeight.frame : LineWeight.rule)
                }
                let pane = selected.applying(CGAffineTransform(scaleX: 0.001, y: 0.001))
                let dimensionInk = whiteprint.opacity(Light.full)
                func dimension(_ a: CGPoint, _ b: CGPoint, dx: CGFloat, dy: CGFloat) {
                    let first = CGPoint(x: a.x + dx, y: a.y + dy)
                    let last = CGPoint(x: b.x + dx, y: b.y + dy)
                    let ink = dimensionInk
                    line(first, last, ink, 0.65)
                    for end in [first, last] {
                        line(CGPoint(x: end.x - dx * 0.3, y: end.y - dy * 0.3),
                             CGPoint(x: end.x + dx * 0.3, y: end.y + dy * 0.3), ink, 0.85)
                    }
                }
                dimension(point(pane.minX, pane.minY), point(pane.maxX, pane.minY), dx: -1, dy: -5)
                dimension(point(pane.maxX, pane.minY), point(pane.maxX, pane.maxY), dx: 6, dy: -1)

                context.stroke(Path(ellipseIn: CGRect(x: target.x - 5, y: target.y - 5, width: 10, height: 10)),
                               with: .color(whiteprint), lineWidth: LineWeight.rule)
                line(.init(x: target.x - 8, y: target.y), .init(x: target.x + 8, y: target.y), whiteprint)
                line(.init(x: target.x, y: target.y - 8), .init(x: target.x, y: target.y + 8), whiteprint)
                let lowerLeft = point(0, 1), lowerRight = point(1, 1), upperRight = point(1, 0)
                func lip(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: p.y + 3) }
                line(lip(lowerLeft), lip(lowerRight), quiet)
                line(lip(lowerRight), lip(upperRight), quiet)
                for p in [lowerLeft, lowerRight, upperRight] { line(p, lip(p), quiet) }
            }
            .accessibilityHidden(true)
        }
        .padding(.horizontal, Gap.inside)
        .padding(.vertical, Gap.close)
        .background(ground)
        .overlay(alignment: .top) { WorkspaceRule(.frame) }
        .accessibilityHidden(true)
        .overlay {
            ProjectionReadout(reading: Self.spokenGrid(for: tab, grid: terminal.surfaceSize))
        }
    }
}

/// The projection has one native static-text value for VoiceOver, including when two panes have equal dimensions.
private struct ProjectionReadout: NSViewRepresentable {
    let reading: String

    func makeNSView(context: Context) -> NSView {
        let view = ReadoutView(frame: .zero)
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.staticText)
        view.setAccessibilityLabel("Focused terminal grid")
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        view.setAccessibilityValue(reading)
    }

    private final class ReadoutView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
