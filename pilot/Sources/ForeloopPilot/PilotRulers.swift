import ForeloopCore
import GhosttyTerminal
import SwiftUI

// The grid instrument (study B): rulers along the terminal's top and left edges that read off its real grid, as the
// Track Mode G-meter reads off its crosshair. Ticks fall on the terminal's own cell boundaries (the engine's cell
// size over the display scale, from the Look's padding), so column 20 on the ruler is column 20 on screen.

/// The terminal well with a column ruler over it and a row ruler beside it.
struct PilotRuledTerminal: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle

    static let topRuler: CGFloat = 24
    static let leftRuler: CGFloat = 26

    var body: some View {
        // A split tab has no single grid to read off the outer edges.
        let single = (space.activeTab?.layout.paneIDs.count ?? 1) == 1
        GeometryReader { geometry in
            let well = CGSize(width: max(0, geometry.size.width - Self.leftRuler),
                              height: max(0, geometry.size.height - Self.topRuler))
            ZStack(alignment: .topLeading) {
                Group {
                    if single, let terminal = space.terminalState {
                        PilotGridRulers(terminal: terminal, style: style, well: well,
                                        showsColumns: model.spacePair == nil || model.showSpaceOverview)
                    } else {
                        PilotRulerLines(style: style, well: well, grid: nil)
                    }
                }
                .accessibilityHidden(true)
                if let pair = model.spacePair, !model.showSpaceOverview {
                    let usable = max(0, well.width - 2)
                    let left = model.leftSpaceWidth(usableWidth: usable)
                    ForEach([pair.left, pair.right], id: \.self) { id in
                        if let member = model.spaces.first(where: { $0.id == id }) {
                            let isLeft = id == pair.left
                            PilotSpaceColumns(space: member, style: style)
                                .frame(width: isLeft ? left : usable - left, height: Self.topRuler)
                                .offset(x: Self.leftRuler + (isLeft ? 0 : left + 2))
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                }
                TerminalWell(model: model, style: style)
                    .frame(width: well.width, height: well.height)
                    .padding(.leading, Self.leftRuler)
                    .padding(.top, Self.topRuler)
            }
        }
    }
}

/// Where the terminal's cells fall inside the well, in points.
struct PilotGridGeometry: Equatable {
    let originX: CGFloat
    let originY: CGFloat
    let cellWidth: CGFloat
    let cellHeight: CGFloat
    let columns: Int
    let rows: Int

    /// The grid as the engine reports it: its surface sits at the bottom of the well (tab and find bars stack above
    /// it), and its cells start the Look's padding in from the surface's top left.
    init?(metrics: TerminalGridMetrics?, scale: CGFloat, padding: CGFloat, well: CGSize) {
        guard let metrics, scale > 0, metrics.cellWidthPixels > 0, metrics.cellHeightPixels > 0,
              metrics.columns > 0, metrics.rows > 0 else { return nil }
        cellWidth = CGFloat(metrics.cellWidthPixels) / scale
        cellHeight = CGFloat(metrics.cellHeightPixels) / scale
        let surfaceHeight = min(well.height, CGFloat(metrics.heightPixels) / scale)
        originX = padding
        originY = well.height - surfaceHeight + padding
        columns = Int(metrics.columns)
        rows = Int(metrics.rows)
    }
}

private struct PilotGridRulers: View {
    @ObservedObject var terminal: TerminalViewState
    let style: WorkspaceStyle
    let well: CGSize
    let showsColumns: Bool
    @Environment(\.displayScale) private var scale

    var body: some View {
        PilotRulerLines(style: style, well: well,
                        grid: PilotGridGeometry(metrics: terminal.surfaceSize, scale: scale,
                                                padding: CGFloat(style.look.padding), well: well), showsColumns: showsColumns)
    }
}

/// Follow the curve of the glass without moving any marks off their row or column.
private struct PilotRulerLines: View {
    let style: WorkspaceStyle
    let well: CGSize
    let grid: PilotGridGeometry?
    var showsColumns = true

    var body: some View {
        let mist = style.mist
        let bracket = style.bracket
        let secondary = style.secondary
        let signal = style.signal
        let left = PilotRuledTerminal.leftRuler
        let topRuler = PilotRuledTerminal.topRuler
        EdgeCanvas(depth: { _ in EdgeInsets(top: topRuler + 2, leading: left + 2, bottom: 0, trailing: 0) }) { context, size in
            func crisp(_ value: CGFloat) -> CGFloat { value.rounded() + 0.5 }
            guard let grid else { return }

            if showsColumns {
                PilotColumnScale.draw(in: context, grid: grid, left: left, width: well.width, style: style)
            }

            func bow(_ y: CGFloat) -> CGFloat {
                let fraction = min(1, max(0, y / max(1, well.height)))
                return (4 * fraction * (1 - fraction) * 4).rounded()
            }
            for row in 0...grid.rows {
                let y = crisp(topRuler + grid.originY + CGFloat(row) * grid.cellHeight)
                guard y <= topRuler + well.height + 0.5 else { break }
                let major = row.isMultiple(of: 10)
                let mid = row.isMultiple(of: 5)
                let length: CGFloat = major ? 6 : mid ? 4 : 2
                var tick = Path()
                let offset = bow(y - topRuler)
                tick.move(to: CGPoint(x: left - 1 - offset, y: y))
                tick.addLine(to: CGPoint(x: left - 1 - length - offset, y: y))
                context.stroke(tick, with: .color(mid ? mist : bracket), lineWidth: 1)
                if row > 0, row.isMultiple(of: 10) {
                    context.draw(Text(verbatim: "\(row)").font(PilotType.value(10, weight: .regular))
                        .foregroundStyle(secondary), at: CGPoint(x: (left - 9 - offset).rounded(), y: y.rounded()), anchor: .trailing)
                }
            }
            // Where the grid ends vertically: a matching diamond beside the row axis at the last row.
            let endY = crisp(topRuler + grid.originY + CGFloat(grid.rows) * grid.cellHeight)
            if endY <= topRuler + well.height + 0.5 {
                context.fill(PilotDiamond.path(center: CGPoint(x: left - 5 - bow(endY - topRuler), y: endY), width: 8, height: 7),
                             with: .color(signal))
            }
        }
        .frame(width: well.width + left, height: well.height + topRuler)
    }
}

/// A Space with nested panes has no single column scale along its top edge.
private struct PilotSpaceColumns: View {
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle

    var body: some View {
        if space.activeTab?.layout.paneIDs.count == 1, let terminal = space.terminalState {
            PilotColumnScale(terminal: terminal, style: style)
        }
    }
}

private struct PilotColumnScale: View {
    @ObservedObject var terminal: TerminalViewState
    let style: WorkspaceStyle
    @Environment(\.displayScale) private var scale

    var body: some View {
        Canvas { context, size in
            if let grid = PilotGridGeometry(metrics: terminal.surfaceSize, scale: scale,
                                            padding: CGFloat(style.look.padding), well: size) {
                Self.draw(in: context, grid: grid, left: 0, width: size.width, style: style)
            }
        }
    }

    static func draw(in context: GraphicsContext, grid: PilotGridGeometry, left: CGFloat,
                     width: CGFloat, style: WorkspaceStyle) {
        let topRuler = PilotRuledTerminal.topRuler
        func crisp(_ value: CGFloat) -> CGFloat { value.rounded() + 0.5 }
        func bow(_ x: CGFloat) -> CGFloat {
            let fraction = min(1, max(0, (x - left) / max(1, width)))
            return (4 * fraction * (1 - fraction) * 7).rounded()
        }
        for column in 0...grid.columns {
            let x = crisp(left + grid.originX + CGFloat(column) * grid.cellWidth)
            guard x <= left + width + 0.5 else { break }
            let major = column.isMultiple(of: 10)
            let mid = column.isMultiple(of: 5)
            let length: CGFloat = major ? 6 : mid ? 4 : 2
            var tick = Path()
            let offset = bow(x)
            tick.move(to: CGPoint(x: x, y: topRuler - 1 - offset))
            tick.addLine(to: CGPoint(x: x, y: topRuler - 1 - length - offset))
            context.stroke(tick, with: .color(mid ? style.mist : style.bracket), lineWidth: 1)
            if column > 0, column.isMultiple(of: 20) {
                context.draw(Text(verbatim: "\(column)").font(PilotType.value(10, weight: .regular))
                    .foregroundStyle(style.secondary), at: CGPoint(x: x.rounded(), y: 10 - offset * 0.6), anchor: .center)
            }
        }
        // Where the grid ends horizontally: the car's diamond marker at the last column.
        let endX = crisp(left + grid.originX + CGFloat(grid.columns) * grid.cellWidth)
        if endX <= left + width + 0.5 {
            context.fill(PilotDiamond.path(center: CGPoint(x: endX, y: topRuler - 5 - bow(endX)), width: 7, height: 8),
                         with: .color(style.signal))
        }
    }
}
