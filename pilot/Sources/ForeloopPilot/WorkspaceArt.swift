import ForeloopCore
import SwiftUI

/// The profile always owns the face. The instrument surrounding it belongs to the active layout.
struct PortraitDial: View {
    let agent: AgentProfile
    let style: WorkspaceStyle
    let animated: Bool
    var side: CGFloat = 136
    var yaw: CGFloat = 0
    var pitch: CGFloat = 0
    @Environment(\.severanceProgramStrength) private var glow
    var body: some View {
        ZStack {
            Canvas { context, size in
                let ink = style.collaborationFill
                let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
                let r = bounds.width * 0.5
                let centre = CGPoint(x: bounds.midX, y: bounds.midY)
                let thin = GraphicsContext.Shading.color(ink.opacity(0.34))
                if style.layout == .silo || style.onCRT {
                    // Side graduations stay clear of the ears, including at the smallest size.
                    for sign: CGFloat in [-1, 1] {
                        for index in -6...6 {
                            let y = centre.y + CGFloat(index) * r / 9
                            let edge = style.onCRT ? sqrt(r * r - pow(y - centre.y, 2)) : r
                            let x = centre.x + sign * edge
                            let major = index.isMultiple(of: 3)
                            var bar = Path()
                            bar.move(to: CGPoint(x: x, y: y))
                            bar.addLine(to: CGPoint(x: x - sign * (major ? 7 : 3), y: y))
                            context.stroke(bar, with: .color(ink.opacity(major ? 0.8 : 0.42)), lineWidth: major ? 1.3 : 0.8)
                        }
                    }
                }
                if style.layout == .workstation || style.layout == .silo {
                    context.stroke(Path(bounds), with: thin, lineWidth: 0.7)
                    var grid = Path()
                    for column in 1..<12 {
                        for row in 1..<12 {
                            let dot = CGRect(x: bounds.minX + CGFloat(column) * r / 6 - 0.7,
                                             y: bounds.minY + CGFloat(row) * r / 6 - 0.7, width: 1.4, height: 1.4)
                            grid.addRect(dot)
                        }
                    }
                    context.fill(grid, with: thin)
                }
                if style.layout == .silo {
                    var lines = Path()
                    for row in stride(from: bounds.minY, through: bounds.maxY, by: 4) {
                        lines.move(to: CGPoint(x: bounds.minX, y: row))
                        lines.addLine(to: CGPoint(x: bounds.maxX, y: row))
                    }
                    context.stroke(lines, with: .color(ink.opacity(0.12)), lineWidth: 0.8)
                    return
                }
                if style.onCRT {
                    let inset = bounds.insetBy(dx: 8, dy: 8)
                    context.fill(Path(ellipseIn: inset), with: .color(ink.opacity(0.09)))
                    context.stroke(Path(ellipseIn: bounds), with: thin, lineWidth: 1.5)
                    context.stroke(Path(ellipseIn: inset), with: .color(ink.opacity(0.65)), lineWidth: 1)
                    return
                }
                let scale = style.layout == .roadster ? 48 : 36
                let face = bounds.insetBy(dx: 7, dy: 7)
                context.stroke(Path(ellipseIn: face), with: thin, lineWidth: 0.7)
                for i in 0..<scale {
                    if style.layout == .roadster && (20...28).contains(i) { continue }
                    let angle = 2 * CGFloat.pi * CGFloat(i) / CGFloat(scale)
                    let major = i % (scale / 4) == 0
                    let distance = r - 5
                    let length: CGFloat = major ? 8 : i % 3 == 0 ? 4 : 2
                    func at(_ d: CGFloat) -> CGPoint {
                        CGPoint(x: centre.x + d * sin(angle), y: centre.y - d * cos(angle))
                    }
                    var tick = Path()
                    tick.move(to: at(distance - length))
                    tick.addLine(to: at(distance))
                    let tone = major && style.layout == .roadster ? style.focus : ink
                    context.stroke(tick, with: .color(tone.opacity(major ? 0.95 : 0.55)), lineWidth: major ? 1.6 : 0.8)
                }
            }
            .shadow(color: style.ink.opacity(0.43 * glow), radius: 3)
            if style.layout == .silo || style.layout == .workstation {
                SiloCornerTicks(color: style.collaborationFill, length: 11).padding(2)
            }
            AgentPortrait(portrait: agent.displayedPortrait, style: style, size: side * (style.layout == .silo ? 0.86 : 0.76),
                          animated: animated, plate: false, yaw: yaw, pitch: pitch)
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

/// Channel membership is drawn from actual selections. Empty sockets carry no invented agents.
struct WorkspaceIllustration: View {
    let style: WorkspaceStyle
    let agents: [AgentProfile]
    var icon: WorkspaceIcon = .channels
    @Environment(\.severanceProgramStrength) private var glow
    private var ink: Color { style.collaborationFill }

    var body: some View {
        ZStack {
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                for side: CGFloat in [-1, 1] {
                    for row: CGFloat in [-1, 1] {
                        var path = Path()
                        path.move(to: CGPoint(x: c.x + side * 26, y: c.y + row * 5))
                        path.addLine(to: CGPoint(x: c.x + side * 47, y: c.y + row * 5))
                        path.addLine(to: CGPoint(x: c.x + side * 65, y: c.y + row * 23))
                        path.addLine(to: CGPoint(x: c.x + side * 88, y: c.y + row * 23))
                        ctx.stroke(path, with: .color(ink.opacity(0.7)), lineWidth: 1)
                        ctx.fill(Path(ellipseIn: .init(x: c.x + side * 65 - 2, y: c.y + row * 23 - 2, width: 4, height: 4)), with: .color(ink))
                    }
                }
            }
            RoundedRectangle(cornerRadius: style.controlRadius)
                .fill(ink.opacity(0.12)).frame(width: 52, height: 52)
                .overlay { SiloCornerTicks(color: ink, length: 10).padding(1) }
            CapsaGlyph(icon: icon, style: style.look.icons, size: 29).foregroundStyle(ink)
            ForEach(0..<4, id: \.self) { index in
                Group {
                    if agents.indices.contains(index) {
                        AgentPortrait(portrait: agents[index].displayedPortrait, style: style, size: 40)
                    } else {
                        Circle().strokeBorder(ink.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [2, 3])).frame(width: 32, height: 32)
                        Circle().fill(ink.opacity(0.5)).frame(width: 5, height: 5)
                    }
                }
                .offset(x: index.isMultiple(of: 2) ? -104 : 104, y: index < 2 ? -23 : 23)
            }
        }
        .frame(width: 260, height: 92).shadow(color: ink.opacity(glow * 0.4), radius: 4)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
