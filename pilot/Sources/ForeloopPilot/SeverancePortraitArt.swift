import ForeloopCore
import SwiftUI

struct SeverancePortraitArt: View {
    let portrait: AgentProfile.Portrait
    let style: WorkspaceStyle
    let variant: Int
    let openness: CGFloat
    let yaw: CGFloat
    let pitch: CGFloat

    private var subject: AgentProfile.Portrait {
        var copy = portrait
        copy.person = variant < 3 ? portrait.person ?? .wave : nil
        return copy
    }

    var body: some View {
        let tint = portrait.pigment(style)
        // A chosen colour reaches the lines of the scan, not only its wash, or every colour looks the same cyan.
        let line = portrait.tint == nil ? style.ink : style.ink.portraitMix(with: tint, by: 0.42)
        switch variant {
        case 0, 1:
            FacialScan(portrait: subject, ink: line, glass: style.terminal, tint: tint,
                       radiograph: variant == 0, openness: openness, yaw: yaw, pitch: pitch)
        case 2:
            GeometryReader { bounds in
                let side = min(bounds.size.width, bounds.size.height)
                let scale: CGFloat = side < 44 ? 0.84 : 0.75
                ZStack(alignment: .top) {
                    employeeCoat(tint)
                    PortraitHead(portrait: subject, style: style, openness: openness, glance: yaw * 4)
                        .frame(width: side * scale, height: side * scale)
                        .background {
                            style.ink.opacity(Light.half)
                                .mask { PortraitHead(portrait: subject, style: style, openness: openness, glance: yaw * 4) }
                                .scaleEffect(side < 44 ? 1.07 : 1.022)
                        }
                }
                .overlay { engraving }
                .compositingGroup()
            }
        case 4:
            PortraitHead(portrait: subject, style: style, openness: openness, glance: yaw * 4)
                .opacity(Light.mid)
                .overlay { animalScan(tint) }
        default:
            PortraitHead(portrait: subject, style: style, openness: openness, glance: yaw * 4)
                .overlay { engraving }
                .compositingGroup()
        }
    }

    // Source-atop keeps the cut lines inside the print even over transparent glass.
    private var engraving: some View {
        Canvas { context, size in
            guard size.width >= 44 else { return }
            var hatch = Path()
            let side = size.width
            for x in stride(from: 0, through: side * 1.6, by: 2.6) {
                hatch.move(to: CGPoint(x: x, y: 0))
                hatch.addLine(to: CGPoint(x: x - side * 0.6, y: side))
            }
            context.stroke(hatch, with: .linearGradient(
                Gradient(colors: [style.terminal.opacity(Light.faint), style.terminal.opacity(Light.half)]),
                startPoint: .zero, endPoint: CGPoint(x: side, y: side)), lineWidth: 0.8)
        }
        .blendMode(.sourceAtop)
    }

    private func employeeCoat(_ tint: Color) -> some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 100, y: size.height / 100)
            let ink = style.ink
            let glass = style.terminal
            func cut(_ points: [CGPoint], _ fill: Color, _ edge: Color) {
                var shape = Path()
                shape.addLines(points)
                shape.closeSubpath()
                context.fill(shape, with: .color(fill))
                context.stroke(shape, with: .color(edge), lineWidth: size.width < 44 ? 2.2 : 1)
            }
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
            cut([p(6, 95), p(10, 84), p(39, 71), p(61, 71), p(90, 84), p(94, 95)], glass, ink)
            cut([p(38, 56), p(62, 56), p(62, 75), p(50, 85), p(38, 75)], tint, glass)
            for d: CGFloat in [-1, 1] {
                func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { p(50 + d * x, y) }
                cut([at(12, 68), at(0, 78), at(7, 95), at(17, 74)], ink, glass)
                cut([at(15, 71), at(24, 80), at(20, 82), at(24, 86), at(12, 95), at(6, 95)], glass, tint)
            }
            cut([p(46, 80), p(50, 77), p(54, 80), p(52, 85), p(55, 95), p(45, 95), p(48, 85)], glass, glass)
        }
    }

    // Eye sockets register with the eight original animals. Leave the blinking
    // eyes visible through each orbit and keep ears, horns and beaks in silhouette.
    private func animalScan(_ tint: Color) -> some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 100, y: size.height / 100)
            let detail = size.width >= 52
            let ink = style.ink
            let (x, y, radius, snout): (CGFloat, CGFloat, CGFloat, CGFloat) = switch portrait.shape {
            case .square: (32, 51, 13, 65)
            case .circle: (29, 45, 13, 60)
            case .triangle: (31, 50, 11, 77)
            case .diamond: (32, 52, 12, 69)
            case .hexagon: (31, 52, 16, 63)
            case .arch: (32, 62, 11, 71)
            case .capsule: (31, 52, 11, 61)
            case .star: (36, 56, 10, 75)
            }
            let bird = portrait.shape == .hexagon || portrait.shape == .capsule
            let top = y - radius - (portrait.shape == .arch ? 9 : 14)
            let bottom: CGFloat = bird ? (portrait.shape == .hexagon ? 78.0 : 92.0) : min(90, snout + 18)
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
            var bone = Path()
            var detailLines = Path()
            for side: CGFloat in [-1, 1] {
                func p(_ a: CGFloat, _ b: CGFloat) -> CGPoint { point(50 + side * (50 - a), b) }
                let center = p(x, y)
                let orbit = Path(ellipseIn: CGRect(x: center.x - radius, y: y - radius, width: radius * 2, height: radius * 2))
                context.stroke(orbit, with: .color(tint.opacity(Light.mid)), lineWidth: 6)
                bone.addPath(orbit)
                bone.move(to: p(50, top))
                bone.addQuadCurve(to: p(x - radius - 4, y), control: p(x - radius - 2, top))
                bone.addQuadCurve(to: p(37, snout + 6), control: p(x - radius, y + radius + 5))
                bone.addQuadCurve(to: p(50, bottom), control: p(39, bottom))
                bone.move(to: p(50, snout - 4))
                bone.addQuadCurve(to: p(bird ? 38 : 43, snout), control: p(43, snout - 4))
                bone.addLine(to: p(50, bird ? bottom : snout + 5))
                if detail {
                    for delta: CGFloat in [4, 8] {
                        detailLines.move(to: p(50, top + delta))
                        detailLines.addQuadCurve(to: p(x - radius, y - radius * 0.55),
                                                 control: p(x - delta, top + delta))
                    }
                    detailLines.move(to: p(50, top))
                    detailLines.addQuadCurve(to: p(50, snout - 4), control: p(42, y - 10))
                    if !bird {
                        for index in 0..<3 {
                            let u = CGFloat(index) * 4
                            detailLines.move(to: p(48 - u, snout + 6))
                            detailLines.addLine(to: p(48 - u, snout + (index == 2 ? 13 : 10)))
                        }
                        detailLines.move(to: p(37, snout + 6))
                        detailLines.addQuadCurve(to: p(50, snout + 11), control: p(43, snout + 12))
                    }
                }
            }
            context.stroke(bone, with: .color(ink), style: StrokeStyle(lineWidth: detail ? 1.5 : 3, lineJoin: .round))
            context.stroke(detailLines, with: .color(ink.opacity(Light.strong)), lineWidth: 0.94)
        }
    }
}

private struct FacialScan: View, Animatable {
    let portrait: AgentProfile.Portrait
    let ink: Color
    let glass: Color
    let tint: Color
    let radiograph: Bool
    var openness: CGFloat
    var yaw: CGFloat
    var pitch: CGFloat

    nonisolated var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(openness, .init(yaw, pitch)) }
        set { (openness, yaw, pitch) = (newValue.first, newValue.second.first, newValue.second.second) }
    }

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            context.scaleBy(x: side / 100, y: side / 100)
            ScanDrawing(context: context, portrait: portrait, ink: ink, glass: glass, tint: tint,
                        xray: radiograph, detail: side >= 54, openness: openness,
                        cy: cos(yaw), sy: sin(yaw), cp: cos(pitch), sp: sin(pitch)).draw()
        }
    }
}

private struct ScanDrawing {
    let context: GraphicsContext
    let portrait: AgentProfile.Portrait
    let ink, glass, tint: Color
    let xray, detail: Bool
    let openness: CGFloat
    let cy, sy, cp, sp: CGFloat
    var person: AgentProfile.Portrait.Person { portrait.person ?? .wave }
    var width: CGFloat {
        switch person {
        case .curls, .beanie, .bob: 1.08
        case .wave, .bun, .beard: 0.94
        default: 1
        }
    }

    // Model units are hundredths of the artboard. The centre of rotation is
    // inside the head. Positive Z faces the viewer. Rotate, then project.
    func p(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> CGPoint {
        let front = z * cy - x * sy
        let depth = front * cp - (y - 50) * sp
        let scale = 0.96 * 340 / (340 - depth)
        return CGPoint(x: 50 + scale * (x * cy + z * sy),
                       y: 50 + scale * ((y - 50) * cp + front * sp))
    }

    func stroke(_ path: Path, _ color: Color, _ weight: CGFloat) {
        context.stroke(path, with: .color(color),
                       style: StrokeStyle(lineWidth: weight, lineCap: .round, lineJoin: .round))
    }

    func line(_ points: CGPoint...) -> Path {
        var result = Path()
        result.addLines(points)
        return result
    }

    func loop(_ sample: (CGFloat) -> CGPoint) -> Path {
        let n = detail ? 32 : 16
        var result = Path()
        for i in 0...n {
            let point = sample(2 * .pi * CGFloat(i) / CGFloat(n))
            if i == 0 { result.move(to: point) } else { result.addLine(to: point) }
        }
        result.closeSubpath()
        return result
    }

    func draw() {
        if person == .bun {
            let knot = loop { a in p(17 * cos(a), 13 + 10.8 * sin(a), -11) }
            context.fill(knot, with: .color(glass))
            stroke(knot, ink, detail ? 1.6 : 3.3)
        }
        let near: CGFloat = sy > 0 ? -1 : 1
        if person != .bob { ear(-near) }
        cranium()
        if person != .bob { ear(near) }
        crown()
        for sign: CGFloat in [-1, 1] where xray || sign * sy < 0.79 { orbit(sign) }
        if person == .crop || person == .bob {
            stroke(line(p(-3, 49, 34), p(0, 47, 35), p(3, 49, 34)), ink, 1.7)
            for side: CGFloat in [-1, 1] {
                stroke(line(p(24 * side, 48, 24), p(32 * side, 49, 15), p(33 * side, 51, 1)), ink, 1.5)
            }
        }
        if person == .beard {
            let beard = line(p(-27, 57, 13), p(-19, 71, 22), p(0, 65, 32), p(19, 71, 22), p(27, 57, 13),
                             p(22, 78, 18), p(10, 89, 21), p(0, 92, 22), p(-10, 89, 21), p(-22, 78, 18))
            context.fill(beard, with: .color(glass.opacity(xray ? 0.42 : 1)))
            stroke(beard, ink, detail ? 1.5 : 2.8)
            if detail {
                for i in -7...7 where abs(i) > 3 {
                    let x = CGFloat(i) * 3.0
                    let y = 96 - abs(x) * 0.88
                    let z = 27 - abs(x) * 0.4
                    stroke(line(p(x, 72, z), p(x * 0.9, y, z)), tint.opacity(Light.half), 1)
                }
            }
        }
        if xray { maxilla() } else { expression() }
    }

    private func ear(_ sign: CGFloat) {
        let fold = loop { a in p(sign * width * (33 + 5 * cos(a)), 54 + 10 * sin(a), -2 - 5 * cos(a)) }
        context.fill(fold, with: .color(glass))
        stroke(fold, ink.opacity(Light.full), detail ? 1.35 : 2.6)
        if detail {
            let inner = line(p(sign * width * 35, 51, -5), p(sign * width * 32, 50, 0),
                             p(sign * width * 34, 55, -3), p(sign * width * 32, 59, 0))
            stroke(inner, ink.opacity(Light.half), 1.3)
        }
    }

    // Loft separate elliptical cross sections for forehead, cheekbones,
    // jaw and chin. Offsetting the chin toward +Z preserves its profile.
    private func cranium() {
        let sections: [(y: CGFloat, radius: CGFloat, depth: CGFloat, offset: CGFloat)] = [
            (8, 2, 2, -3), (11, 15, 16, -3), (17, 24, 24, -3), (26, 30, 30, -3),
            (36, 32, 33, -2), (45, 32, 34, -1), (54, 31, 33, 0), (60, 30, 31, 1),
            (68, 27, 26, 5), (77, 23, 20, 9), (84, 17, 14, 13), (89, 10, 8, 17),
            (91, 2, 2, 20)
        ]
        let count = detail ? 32 : 16
        let unitCircle = (0..<count).map { i in
            let angle = 2 * CGFloat.pi * CGFloat(i) / CGFloat(count)
            return CGPoint(x: sin(angle), y: cos(angle))
        }
        var rings = Path()
        var meridians = Path()
        var rows = [[CGPoint]]()
        var outline = [CGPoint]()
        for (index, row) in sections.enumerated() {
            let next = sections[min(index + 1, sections.count - 1)]
            let steps = detail && !xray ? max(1, Int((next.y - row.y) / 1.55)) : 1
            for step in 0..<steps {
                let t = CGFloat(step) / CGFloat(steps)
                let radius = width * (row.radius + t * (next.radius - row.radius))
                let y = row.y + t * (next.y - row.y)
                let depth = row.depth + t * (next.depth - row.depth)
                let offset = row.offset + t * (next.offset - row.offset)
                let ring = unitCircle.map { p(radius * $0.x, y, offset + depth * $0.y) }
                // Interpolated scan lines lie inside the hull of the control rings.
                if step == 0 { outline.append(contentsOf: ring) }
                if detail {
                    rows.append(ring)
                    rings.addLines(ring)
                    rings.closeSubpath()
                }
            }
        }
        // The shell outline is the projected hull, so a tilted crown can
        // obscure the far side. The interior grid stays visible on the X-ray.
        outline.sort { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        func boundary<S: Sequence>(_ points: S) -> [CGPoint] where S.Element == CGPoint {
            var hull = [CGPoint]()
            for q in points {
                while hull.count > 1 {
                    let a = hull[hull.count - 2], b = hull[hull.count - 1]
                    if (b.x - a.x) * (q.y - a.y) > (b.y - a.y) * (q.x - a.x) { break }
                    hull.removeLast()
                }
                hull.append(q)
            }
            return hull
        }
        var shell = Path()
        shell.addLines(boundary(outline) + boundary(outline.reversed()))
        shell.closeSubpath()
        context.fill(shell, with: .color(glass))
        let light = p(-12, 38, 26)
        let wash = Gradient(colors: [tint.opacity(xray ? Light.mid : Light.full), tint.opacity(xray ? Light.soft : Light.low), ink.opacity(Light.strong)])
        context.fill(shell, with: .radialGradient(wash, center: light, startRadius: 0, endRadius: 54))
        if detail {
            for i in stride(from: 0, to: count, by: xray ? 2 : 4) {
                meridians.addLines(rows.map { $0[i] })
            }
            stroke(meridians, ink.opacity(xray ? 0.23 : 0.15), 0.54)
            stroke(rings, ink.opacity(xray ? 0.28 : 0.44), xray ? 0.65 : 0.55)
        }
        stroke(shell, tint.opacity(Light.mid), detail ? 4.0 : 5.0)
        stroke(shell, ink, detail ? 1.35 : 2.8)
    }

    private func crown() {
        // Each longitudinal strand ends at this employee's hairline. Cull
        // back-facing surface patches so the fringe lifts with a tilted head.
        let steps = detail ? 10 : 5
        let count = detail ? 64 : 32
        let cap = person == .cap || person == .beanie
        var rows = [[CGPoint]](repeating: [], count: steps + 1)
        for i in 0..<count {
            let a = (CGFloat(i) + 0.5) * 2 * .pi / CGFloat(count)
            let front = max(0, cos(a))
            let wave = sin(a)
            let height: CGFloat = switch person {
            case .cap, .beanie: 34 + 4 * (1 - front)
            case .curls: 50 - 24 * front + 3 * cos(10 * a)
            case .bob: 76 - 42 * min(1, 2 * front)
            case .bun: 48 - 22 * front + 4 * sin(4 * wave)
            case .wave: 49 - 21 * front - 6 * sin(4 * wave)
            case .crop: 47 - 16 * min(1, 1.55 * front)
            case .beard: 52 - 24 * front + 5 * sin(3 * wave)
            }
            let radius: CGFloat = cap || person == .bob ? 36 : 34
            let top: CGFloat = person == .bun ? 9 : 6
            for j in 0...steps {
                let t = CGFloat(j) / CGFloat(steps)
                let y = top + (height - top) * t * t
                let slope = max(0, (40 - y) / (40 - top))
                let r = radius * sqrt(1 - slope * slope)
                rows[j].append(p(r * width * sin(a), y, r * cos(a) - 1))
            }
        }
        var surface = Path(), rim = Path(), lines = Path(), seam = Path()
        var facing = [[Bool]](repeating: [Bool](repeating: false, count: count), count: steps + 2)
        for j in 1...steps {
            for i in 0..<count {
                let n = (i + 1) % count
                let a = rows[j - 1][i], b = rows[j][i], c = rows[j][n]
                facing[j][i] = (c.x - b.x) * (b.y - a.y) > (c.y - b.y) * (b.x - a.x)
            }
        }
        for j in 1...steps {
            for i in 0..<count where facing[j][i] {
                let n = (i + 1) % count
                let a = rows[j - 1][i], b = rows[j][i], c = rows[j][n], d = rows[j - 1][n]
                surface.addLines([a, b, c, d])
                surface.closeSubpath()
                if !facing[j - 1][i] { rim.addLines([a, d]) }
                if !facing[j][(i + count - 1) % count] { rim.addLines([a, b]) }
                if !facing[j][n] { rim.addLines([c, d]) }
                if !facing[j + 1][i] { rim.addLines([b, c]) }
                if detail {
                    if person == .beanie && j == steps { lines.addLines([a, b]) }
                    else { lines.addLines([b, c]) }
                }
                if person == .beanie && j == steps - 1 { seam.addLines([b, c]) }
            }
        }
        context.fill(surface, with: .color(glass.opacity(xray ? 0.48 : 0.95)))
        stroke(lines, tint.opacity(xray ? 0.32 : 0.58), 0.7)
        stroke(rim, ink.opacity(xray ? 0.66 : 1), detail ? 1.45 : 2.8)
        stroke(seam, ink, detail ? 2.2 : 3.5)
        if person == .curls { curls() }
        if person == .cap {
            let brim = loop { a in p(5 + 34 * cos(a), 35 + 2 * sin(a) + 1.4 * cos(a), 20 + 16 * sin(a)) }
            context.fill(brim, with: .color(glass))
            stroke(brim, ink, detail ? 1.6 : 3)
        }
    }

    private func curls() {
        for i in -3...3 {
            let a = CGFloat(i) * 0.50
            let x = width * 32 * sin(a)
            let y = 18 + 22 * abs(sin(a)) - 5 * abs(sin(2 * a))
            let z = 5 + 12 * cos(a)
            if x * sy > 18 { continue }
            let center = p(x, y, z)
            let radius: CGFloat = 9.5 + cos(3 * a)
            let curl = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
            context.fill(curl, with: .color(glass.opacity(xray ? 0.62 : 0.94)))
            stroke(curl, ink.opacity(Light.full), detail ? 1.2 : 2.5)
            if detail {
                var ridge = Path()
                ridge.addArc(center: center, radius: radius * 0.63, startAngle: .degrees(170), endAngle: .degrees(300), clockwise: false)
                stroke(ridge, tint, 1.1)
            }
        }
    }

    private func orbit(_ sign: CGFloat) {
        let x = 13.5 * width
        let y: CGFloat = xray ? 50 : 49
        // Tangent to the front of the cheek. The far orbit foreshortens.
        func eye(_ u: CGFloat, _ v: CGFloat, _ lift: CGFloat = 0) -> CGPoint {
            p(sign * (x + u), y + v, 29 - u * 0.48 + lift)
        }
        let socket = loop { a in eye(11.2 * cos(a), 9.8 * sin(a) - 1.3 * cos(a)) }
        if xray || person == .crop || person == .bob {
            context.fill(socket, with: .color(glass.opacity(xray ? 0.94 : 0.58)))
            stroke(socket, tint.opacity(Light.mid), detail ? 4.8 : 3.8)
            stroke(socket, ink, detail ? 1.4 : 2.4)
            if detail && xray {
                let arch = line(eye(-10, -6), eye(-5, -11), eye(5, -13), eye(13, -9), eye(14, -1),
                                eye(12, 7), eye(7, 10), eye(4, 15), eye(0, 17))
                stroke(arch, ink.opacity(Light.full), 1.25)
            }
        }
        let mood = portrait.eyes.mood
        var brow = Path()
        let cocked: CGFloat = mood.frown == 0 && sign == -1 && (person == .wave || person == .curls) ? 2.5 : 0
        let lift = cocked + mood.brow * 3.4, drop = mood.frown * 7
        brow.move(to: eye(-9, -11 - lift + drop))
        brow.addQuadCurve(to: eye(9, -10 - lift), control: eye(1, -15.5 - lift + drop * 0.6))
        stroke(brow, glass, detail ? 4.4 : 6)
        stroke(brow, ink, detail ? 2.6 : 4.2)
        let open = max(0, min(1, openness))
        if mood.shut || open < 0.16 {
            var lid = Path()
            lid.move(to: eye(-6.5, 2.2))
            lid.addQuadCurve(to: eye(6.5, 2.2), control: eye(0, mood.shut ? -8.5 : -open * 6))
            stroke(lid, glass, detail ? 5 : 6.4)
            stroke(lid, ink, detail ? 2.7 : 4)
            return
        }
        let rx: CGFloat = (mood.lids > 1 ? 6 : 4.8) * (detail ? 1 : 1.15)
        let ry = rx * open
        let iris = loop { a in eye(rx * cos(a), ry * sin(a), 0.5) }
        stroke(iris, glass, detail ? 2.6 : 3.7)
        context.fill(iris, with: .color(ink))
        if mood.lids > 1 {
            context.fill(loop { a in eye(rx * 0.58 * cos(a), ry * 0.58 * sin(a), 1) }, with: .color(glass))
            context.fill(loop { a in eye(rx * 0.24 * cos(a), ry * 0.24 * sin(a), 1.2) }, with: .color(ink))
        } else if mood.lids < 1 {
            // The lid is glass over the light of the eye, with its edge drawn. Frowning slants it inwards.
            let cut = -ry + 2 * ry * (1 - mood.lids), slant = mood.frown * 2.4
            let shade = line(eye(-rx - 1.5, cut + slant, 1.4), eye(rx + 1.5, cut - slant, 1.4),
                             eye(rx + 1.5, -ry - 2, 1.4), eye(-rx - 1.5, -ry - 2, 1.4))
            context.fill(shade, with: .color(glass))
            stroke(line(eye(-rx - 1, cut + slant, 1.5), eye(rx + 1, cut - slant, 1.5)), ink, detail ? 2 : 3.2)
        }
    }

    /// The jaw is what moves on a skull: it drops to speak or laugh, and closes tight to concentrate.
    private func maxilla() {
        let mood = portrait.eyes.mood
        let drop = mood.parted * 5, curl = mood.smile * 2.4
        for s: CGFloat in [-1, 1] {
            func bone(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> CGPoint { p(s * x * width, y, z) }
            let jaw = line(bone(29, 56, 11), bone(24, 66, 13), bone(23, 74, 14),
                           bone(14, 84 + drop * 0.6, 21), bone(8, 87 + drop * 0.7, 24), bone(0, 88 + drop * 0.7, 25))
            stroke(jaw, tint.opacity(Light.low), 5)
            stroke(jaw, ink, detail ? 1.75 : 3)
            let cheek = line(bone(27, 52, 16), bone(24, 58, 23), bone(16, 61, 27),
                             bone(12, 69, 28), bone(6, 70, 31), bone(0, 70, 32))
            stroke(cheek, ink.opacity(Light.full), detail ? 1.6 : 2.8)
            let nasal = line(bone(0, 53, 34), bone(5, 63, 34), bone(3, 65, 34), bone(0, 64, 35))
            context.fill(nasal, with: .color(glass))
            stroke(nasal, ink, detail ? 1.35 : 2.3)
            if mood.parted > 0.5 {
                let wide: CGFloat = mood.smile > 0.5 ? 13 : 7
                let gap = line(bone(0, 74.5, 32), bone(wide * 0.6, 74.5 - curl * 0.3, 31), bone(wide, 74 - curl, 28),
                               bone(wide * 0.7, 77 + drop, 29), bone(0, 78 + drop, 30))
                context.fill(gap, with: .color(glass))
                stroke(gap, ink, detail ? 1.3 : 2.6)
            } else {
                stroke(line(bone(0, 77, 31), bone(7, 77 - curl * 0.4, 30), bone(13, 76 - curl, 27)), ink, detail ? 1.6 : 3)
            }
            if detail {
                for i in 0..<4 {
                    let x = 1.5 + 3 * CGFloat(i)
                    let z = 31 - x * x * 0.03
                    let h = 72 - x * x * 0.012
                    stroke(line(bone(x, h - 1, z), bone(x, h + 1.5, z)), ink, 2.25)
                    stroke(line(bone(x, h + 3 + drop, z), bone(x, h + 4.5 + drop, z)), ink.opacity(Light.strong), 2)
                }
                stroke(line(bone(17, 66, 23), bone(15, 76, 24), bone(10, 81, 25), bone(0, 83, 27)), tint, 0.9)
            }
        }
    }

    private func expression() {
        let nose = line(p(-1, 48, 32), p(-5, 61, 35), p(0, 64, 39), p(5, 62, 35))
        context.fill(nose, with: .color(glass.opacity(Light.half)))
        stroke(nose, ink, detail ? 1.6 : 2.5)
        if person == .crop {
            let moustache = line(p(-14, 71, 27), p(-7, 66, 31), p(7, 66, 31), p(14, 71, 27), p(0, 72, 32))
            context.fill(moustache, with: .color(glass))
        }
        let mood = portrait.eyes.mood
        let lit = person == .beard ? ink : glass
        let corner = 73 - mood.smile * 4
        var smile = Path()
        if mood.parted > 0.5 {
            let grin = mood.smile > 0.5
            let w: CGFloat = grin ? 13 : 5.5
            smile.move(to: p(-w, corner, 27))
            smile.addQuadCurve(to: p(w, corner, 27), control: p(0, grin ? 73 : 65, 34))
            smile.addQuadCurve(to: p(-w, corner, 27), control: p(0, grin ? 89 : 86, 32))
            context.fill(smile, with: .color(grin ? ink : glass))
            stroke(smile, grin ? glass : ink, detail ? 1.9 : 3)
        } else {
            smile.move(to: p(-11, corner, 27))
            smile.addQuadCurve(to: p(11, corner - mood.frown, 27), control: p(0, 73 + mood.smile * 8, 34))
            stroke(smile, lit, detail ? 2.4 : 4.2)
        }
        if detail {
            stroke(line(p(-5, 85, 25), p(0, 86, 26), p(5, 85, 25)), ink.opacity(Light.half), 1.25)
        }
    }
}
