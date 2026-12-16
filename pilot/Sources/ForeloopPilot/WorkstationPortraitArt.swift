import ForeloopCore
import SwiftUI

/// The plan, mesh, flow and trace use one head so a change of instrument keeps the same face.
struct WorkstationPortraitArt: View {
    let portrait: AgentProfile.Portrait
    let style: WorkspaceStyle
    let variant: Int
    let openness: CGFloat
    let yaw: CGFloat
    let pitch: CGFloat

    var body: some View {
        ZStack {
            Canvas { context, size in
                let side = min(size.width, size.height)
                guard side > 0 else { return }
                context.translateBy(x: size.width / 2, y: (size.height - side) / 2)
                context.scaleBy(x: side / 100, y: side / 100)
                let pigment = portrait.pigment(style)
                let plate = HeadPlate(context: context, ink: style.ink, paper: style.terminal,
                                      pigment: pigment, side: side, variant: variant)
                if variant == 0 || variant == 4 { plate.registration() }
                if variant != 4 {
                    let person = portrait.person ?? .wave
                    let view = HeadProjection(yaw: variant == 0 ? 0 : yaw, pitch: variant == 0 ? 0 : pitch)
                    plate.draw(person, view: view, mood: portrait.eyes.mood, openness: openness)
                }
            }
            if variant == 4 {
                PortraitHead(portrait: animal, style: style, openness: openness, glance: yaw * 4)
            }
        }
    }

    private var animal: AgentProfile.Portrait {
        var copy = portrait
        copy.person = nil
        return copy
    }
}

private typealias Subject = AgentProfile.Portrait.Person
private typealias Vertex = SIMD3<Double>

/// Orthographic projection about the centre of the skull. Z increases toward the viewer.
private struct HeadProjection {
    let sy, cy, sp, cp: Double

    init(yaw: CGFloat, pitch: CGFloat) {
        sy = sin(Double(yaw))
        cy = cos(Double(yaw))
        sp = sin(Double(pitch))
        cp = cos(Double(pitch))
    }

    func rotate(_ p: Vertex) -> Vertex {
        let z = p.z * cy - p.x * sy
        return Vertex(p.x * cy + (p.z - 5) * sy, 50 + (p.y - 50) * cp + (z - 5) * sp, z * cp - p.y * sp)
    }

    func project(_ p: Vertex) -> CGPoint {
        let v = rotate(p)
        return CGPoint(x: v.x, y: v.y)
    }
}

private struct HeadForm {
    let person: Subject

    // Cross sections from crown to chin. Positive depth and negative depth have separate profiles:
    // the back of the cranium ends well above the chin, while the lower face advances.
    private struct Section {
        let y, width, front, side, back, bridge, socket, cheek: Double
        init(_ y: Double, _ width: Double, _ front: Double, _ side: Double, _ back: Double,
             _ bridge: Double = 0, _ socket: Double = 0, _ cheek: Double = 0) {
            self.y = y
            self.width = width
            self.front = front
            self.side = side
            self.back = back
            self.bridge = bridge
            self.socket = socket
            self.cheek = cheek
        }
    }

    private static let profile: [Section] = [
        .init(10, 0, 0, 0, 0), .init(12, 12, 14, 0, -15),
        .init(16, 20, 22, 0, -24), .init(23, 27, 28, 0, -30),
        .init(32, 30, 31, 0, -33), .init(39, 31, 32, 0, -34, 0, 1),
        .init(43, 31, 32, 0, -34, 1, 2), .init(47, 30, 30, 0, -33, 3, -2),
        .init(51, 30, 29, 0, -32, 5, -3), .init(55, 31, 29, 1, -31, 7, -1, 2),
        .init(60, 30, 30, 2, -28, 9, 0, 3), .init(63, 29, 30, 3, -25, 12, 0, 2),
        .init(66, 28, 30, 4, -22, 9, 0, 1), .init(68, 27, 31, 5, -19, 2),
        .init(71, 26, 32, 6, -13), .init(74, 25, 34, 7, -7),
        .init(76, 24, 32, 9, 0), .init(78, 23, 34, 10, 5),
        .init(81, 21, 31, 13, 8), .init(85, 17, 32, 18, 14),
        .init(89, 11, 32, 22, 20), .init(92, 6, 30, 25, 24), .init(93, 0, 27, 27, 27)
    ]

    private static let nextSection = (0...93).map { height in
        profile.firstIndex { $0.y >= Double(height) } ?? profile.count - 1
    }

    private func section(_ y: Double) -> Section {
        let i = Self.nextSection[min(93, max(0, Int(ceil(y))))]
        let b = Self.profile[i]
        guard i > 0 else { return b }
        let a = Self.profile[i - 1]
        let t = min(1, (y - a.y) / (b.y - a.y))
        func mix(_ l: Double, _ r: Double) -> Double { l + t * (r - l) }
        return Section(y, mix(a.width, b.width), mix(a.front, b.front), mix(a.side, b.side),
                       mix(a.back, b.back), mix(a.bridge, b.bridge), mix(a.socket, b.socket), mix(a.cheek, b.cheek))
    }

    var browLift: Double {
        switch person {
        case .wave, .bun: 2
        case .curls, .bob: 3
        case .cap, .crop: 0
        case .beanie, .beard: -1
        }
    }

    func hairline(_ a: Double) -> Double {
        let temple = max(0, 1 - cos(a))
        switch person {
        case .wave: return 24 + 14 * temple - 8 * sin(2.6 * a) + 3 * cos(5 * a)
        case .curls: return 29 + 12 * temple + 3 * cos(14 * a)
        case .cap: return 34 + 5 * temple
        case .crop: return 21 + 18 * temple + 2 * cos(6 * a)
        case .bob: return 32 + 45 * min(1, max(0, temple - 0.3) * 2.3)
        case .bun: return 21 + 17 * temple
        case .beanie: return 35 + 4 * temple + 3 * sin(a)
        case .beard: return 22 + 23 * temple
        }
    }

    func beard(_ angle: Double, _ y: Double) -> Bool {
        person == .beard && y > 79 - 24 * (1 - cos(angle)) + 4 * cos(4 * angle)
    }

    private func radius(_ s: Section) -> Double {
        let jaw = min(1, max(0, (s.y - 54) / 25))
        switch person {
        case .wave: return s.width * (0.97 - 0.07 * jaw)
        case .curls: return s.width * 1.07
        case .cap: return s.width * (1 + 0.13 * jaw)
        case .crop: return s.width * (1.04 + 0.08 * jaw)
        case .bob: return s.width * (1 - 0.12 * jaw)
        case .bun: return s.width * 0.93
        case .beanie: return s.width * 1.03
        case .beard: return s.width * (1 + 0.15 * jaw)
        }
    }

    /// Every feature is attached to the same surface as the wire crossing it.
    func feature(_ x: Double, _ y: Double) -> Vertex {
        let slice = section(y)
        let u = min(1, max(-1, x / max(1, radius(slice))))
        return point(slice, angle: asin(u))
    }

    func sample(_ angle: Double, _ y: Double) -> Vertex { point(section(y), angle: angle) }

    private func point(_ s: Section, angle a: Double) -> Vertex {
        let c = cos(a), u = sin(a)
        var x = radius(s) * u
        var y = s.y
        var z = s.side + (s.side - s.back) * c
        if c > 0 {
            // Flatten the facial plane slightly, then build up the brow, cheekbones, nose and alae.
            func bell(_ offset: Double, _ span: Double) -> Double {
                let t = offset / span
                let h = max(0, 1 - t * t)
                return h * h
            }
            z = s.side + (s.front - s.side) * c * (1.28 - 0.28 * c)
            let w = abs(x)
            let nose = person == .crop || person == .curls ? 8.5 : 6.5
            z += s.bridge * bell(w, nose)
            z += s.socket * bell(w - 13, 11) + s.cheek * bell(w - 18, 11)
            z += 5 * bell(w - 5.7, 4.5) * bell(y - 65, 4.2)
            z += 2 * bell(w - 3, 3.2) * bell(y - 73, 2.5)
        }
        let line = hairline(a)
        if y < line {
            let k = min(1, (line - y) / 5)
            let crown = min(1, max(0, (31 - y) / 21))
            var volume = 0.0
            switch person {
            case .wave: volume = 5 + 3 * sin(2 * a + y / 8)
            case .curls: volume = 6 + 2 * cos(15 * a + y / 3) + sin(1.2 * y)
            case .cap:
                volume = 3
                z += 11 * max(0, 1 - abs(y - 32) / 3) * max(0, c)
            case .crop: volume = 1.5
            case .bob: volume = 5 + max(0, y - 36) * 0.18
            case .bun: volume = 1
            case .beanie: volume = line - y < 8 ? 6 : 3
            case .beard: volume = 2.5
            }
            let spread = volume * k * min(1, s.width / 14)
            x += spread * u
            z += spread * c
            y -= crown * (person == .bun ? -4 : person == .crop ? 1 : 5)
        }
        return Vertex(x, y, z)
    }
}

private struct HeadPlate {
    let context: GraphicsContext
    let ink: Color
    let paper: Color
    let pigment: Color
    let side: CGFloat
    let variant: Int
    private var small: Bool { side < 58 }
    private var hairline: CGFloat { max(0.36, 53 / side) }
    private var outline: CGFloat { max(1.05, 86 / side) }

    private func stroke(_ path: Path, _ color: Color, _ width: CGFloat) {
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private func dot(_ point: CGPoint, _ r: CGFloat, _ color: Color) {
        context.fill(Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r)),
                     with: .color(color))
    }

    func registration() {
        guard !small else { return }
        var ticks = Path()
        for sign: CGFloat in [-1, 1] {
            for mark in -7...7 {
                let y = 51 + CGFloat(mark) * 5
                ticks.move(to: CGPoint(x: sign * 48, y: y))
                ticks.addLine(to: CGPoint(x: sign * (mark.isMultiple(of: 3) ? 43 : 46), y: y))
            }
        }
        stroke(ticks, pigment.opacity(Light.strong), hairline)
        var axis = Path()
        axis.move(to: CGPoint(x: 0, y: 2))
        axis.addLine(to: CGPoint(x: 0, y: 98))
        axis.move(to: CGPoint(x: -46, y: 51))
        axis.addLine(to: CGPoint(x: 46, y: 51))
        context.stroke(axis, with: .color(ink.opacity(Light.half)), style: StrokeStyle(lineWidth: hairline, dash: [4, 2, 1, 2]))
    }

    func draw(_ person: Subject, view: HeadProjection, mood: PortraitMood, openness: CGFloat) {
        let form = HeadForm(person: person)
        if person == .bun { knot(view) }
        let sides = [-1.0, 1.0]
        for sign in sides where sign * view.sy >= 0 { ear(sign, view: view) }
        surface(form, view: view)
        strands(form, view: view)
        headwear(form, view: view)
        for sign in sides where sign * view.sy < 0 { ear(sign, view: view) }
        landmarks(form, view: view, mood: mood, openness: openness)
    }

    /// A tied knot: smaller than the crown it sits on, wound with hair and held by a band.
    private func knot(_ view: HeadProjection) {
        let p = view.project(Vertex(0, 9.5, -3))
        let shape = Path(ellipseIn: CGRect(x: p.x - 9.5, y: p.y - 7.5, width: 19, height: 15))
        context.fill(shape, with: .color(paper))
        context.fill(shape, with: .color(pigment.opacity(Light.strong)))
        var wound = Path()
        for step in small ? [0.0] : [-0.5, 0, 0.5] {
            wound.move(to: CGPoint(x: p.x - 8 + abs(step) * 4, y: p.y + 4 * step + 3))
            wound.addQuadCurve(to: CGPoint(x: p.x + 8 - abs(step) * 4, y: p.y + 8 * step - 3),
                               control: CGPoint(x: p.x, y: p.y + 9 * step - 5))
        }
        stroke(wound, ink, small ? outline * 0.8 : hairline * 1.5)
        stroke(shape, ink, outline)
        var band = Path()
        band.move(to: CGPoint(x: p.x - 6, y: p.y + 8))
        band.addQuadCurve(to: CGPoint(x: p.x + 6, y: p.y + 8), control: CGPoint(x: p.x, y: p.y + 10.5))
        stroke(band, ink, outline * 2)
    }

    /// Locks drawn along the head, so a head of hair is not read as a cap.
    private func strands(_ form: HeadForm, view: HeadProjection) {
        guard form.person != .cap, form.person != .beanie else { return }
        let (count, twist, reach): (Int, Double, Double) = switch form.person {
        case .wave: (7, 0.95, 0.94)
        case .curls: (9, 0.22, 0.6)
        case .crop: (9, 0.12, 0.4)
        case .bob: (7, 0.10, 0.9)
        case .bun: (8, 0, 0.98)
        default: (7, -0.7, 0.9)
        }
        var path = Path()
        for index in 0..<(small ? count / 2 + 1 : count) {
            let a = (Double(index) / Double(small ? count / 2 : count - 1) - 0.5) * 2.7
            let base = form.hairline(a) - 1
            var last: CGPoint?
            for step in 0...8 {
                let t = Double(step) / 8 * reach
                // Pulled towards the knot, or combed to one side.
                let angle = form.person == .bun ? a * (1 - 0.55 * t) : a + twist * t
                let wave = form.person == .curls ? 0.16 * sin(t * 16 + Double(index)) : 0
                let vertex = form.sample(angle + wave, base + (12 - base) * t)
                let point = view.project(vertex)
                if view.rotate(vertex).z > -2, let last { path.wire(last, point) }
                last = point
            }
        }
        stroke(path, ink.opacity(Light.strong), small ? outline * 0.9 : hairline * 1.5)
    }

    private func headwear(_ form: HeadForm, view: HeadProjection) {
        guard form.person == .cap || form.person == .beanie else { return }
        let brim = form.person == .cap
        let seam = brim ? 3.0 : 8.0
        let steps = small ? 18 : 42
        let angle = atan2(view.sy, view.cy)
        let low = max(-angle - 1.48, brim ? -1.05 : -Double.pi)
        let high = min(1.48 - angle, brim ? 1.05 : Double.pi)
        var band = Path(), stitching = Path()
        var top = [CGPoint](), bottom = [CGPoint]()
        for i in 0...steps {
            let a = low + (high - low) * Double(i) / Double(steps)
            let base = form.hairline(a)
            let upper = view.project(form.sample(a, base - seam))
            let lower = view.project(form.sample(a, base - 0.5))
            top.append(upper)
            bottom.append(lower)
            if !brim && !small { stitching.wire(upper, lower) }
        }
        band.addLines(top + bottom.reversed())
        band.closeSubpath()
        context.fill(band, with: .color(paper))
        context.fill(band, with: .color(pigment.opacity(brim ? 0.92 : 0.52)))
        stroke(stitching, ink.opacity(Light.strong), hairline)
        stroke(band, ink, outline)
    }

    private func ear(_ sign: Double, view: HeadProjection) {
        func p(_ x: Double, _ y: Double, _ z: Double) -> CGPoint { view.project(Vertex(x * sign, y, z)) }
        var ear = Path()
        ear.addLines([p(28, 48, 4), p(34, 46, 1), p(36, 49, -1), p(35, 57, -2),
                      p(32, 64, 0), p(28, 65, 2), p(27, 59, 4)])
        context.fill(ear, with: .color(paper))
        context.fill(ear, with: .color(pigment.opacity(Light.low)))
        stroke(ear, ink.opacity(Light.full), outline)
        if !small {
            var concha = Path()
            concha.addLines([p(30, 53, 4), p(33, 50, 2), p(32, 56, 3), p(30, 58, 4)])
            stroke(concha, ink, hairline * 1.5)
        }
    }

    // Reparameterise the surface, preserving the underlying anatomy. The swirl turns around
    // one eye. The traces rise on the nose and lips and fall inside the orbital hollows.
    private func sample(_ form: HeadForm, _ angle: Double, _ y: Double) -> (point: Vertex, hair: Bool) {
        func vertex(_ a: Double, _ height: Double) -> (Vertex, Bool) {
            (form.sample(a, height), height < form.hairline(a) || form.beard(a, height))
        }
        if variant == 2 {
            let u = angle * 28 - 10
            let v = y - 51
            let radius = sqrt(u * u + v * v)
            let phase = max(0, 1 - radius / 40) * 4.6
            if phase > 0 {
                let a = (10 + u * cos(phase) - v * sin(phase)) / 28
                return vertex(a, 51 + u * sin(phase) + v * cos(phase))
            }
        }
        if (variant == 1 || variant == 3) && abs(angle) < 1.55 {
            let p = form.sample(angle, y)
            let taper = min(1, min(93 - y, y - 10) * 0.06)
            let signal = p.z - 29 * cos(angle)
            let rise = variant == 3 ? 0.31 * signal + 1.35 * sin(9 * angle + y / 7) : 0.11 * signal
            return vertex(angle, y - taper * rise)
        }
        return vertex(angle, y)
    }

    private func surface(_ form: HeadForm, view: HeadProjection) {
        let columns = small ? 28 : variant == 0 ? 32 : 64
        let rows = small ? 17 : variant == 0 ? 24 : 42
        let step = 2 * Double.pi / Double(columns)
        let stride = columns + 1
        let count = stride * (rows + 1)
        var points = [Vertex]()
        points.reserveCapacity(count)
        var visible = Array(repeating: false, count: count)
        var hair = Array(repeating: false, count: count)
        var shadows = Array(repeating: false, count: count)
        for row in 0...rows {
            let y = 10 + Double(row) * 83 / Double(rows)
            for col in 0...columns {
                let a = Double(col - columns / 2) * step
                let vertex = sample(form, a, y)
                hair[points.count] = vertex.hair
                points.append(view.rotate(vertex.point))
                if row == 0 || col == 0 { continue }
                let i = points.count - stride - 2
                // Cross the two diagonals for a facing test and a fixed upper-left light.
                let u = points[i + stride + 1] - points[i]
                let v = points[i + stride] - points[i + 1]
                let nx = u.y * v.z - u.z * v.y
                let ny = u.z * v.x - u.x * v.z
                let nz = u.x * v.y - u.y * v.x
                visible[i] = nz > 0
                shadows[i] = nx + ny * 0.65 > nz * 0.28
            }
        }

        // Bin strokes and facets to keep Canvas submissions independent of the mesh resolution.
        let projected = points.map { CGPoint(x: $0.x, y: $0.y) }
        var body = Path(), cap = Path(), silhouette = Path(), rim = Path(), shade = Path()
        var latitudes = Path(), longitudes = Path(), accents = Path(), specks = Path()
        for row in 0..<rows {
            for col in 0..<columns {
                let i = row * stride + col
                guard visible[i] else { continue }
                let a = projected[i], b = projected[i + 1], c = projected[i + stride + 1], d = projected[i + stride]
                body.facet(a, b, c, d)
                if hair[i] { cap.facet(a, b, c, d) }
                if shadows[i] { shade.facet(a, b, c, d) }
                let left = i + (col == 0 ? columns - 1 : -1)
                let right = i + (col == columns - 1 ? 1 - columns : 1)
                if !visible[left] { silhouette.wire(a, d) }
                if !visible[right] { silhouette.wire(b, c) }
                if row > 0 && !visible[i - stride] { silhouette.wire(a, b) }
                if !visible[i + stride] { silhouette.wire(d, c) }
                if visible[left] && hair[left] != hair[i] { rim.wire(a, d) }
                if row > 0 && visible[i - stride] && hair[i - stride] != hair[i] { rim.wire(a, b) }
                switch variant {
                case 0:
                    if hair[i] { accents.wire(a, c) }
                    if col.isMultiple(of: 4) { longitudes.wire(a, d) }
                    if row.isMultiple(of: 4) { latitudes.wire(a, b) }
                case 1:
                    if col.isMultiple(of: 2) { longitudes.wire(a, d) }
                    if row.isMultiple(of: 2) { latitudes.wire(a, b) }
                    if !small && row.isMultiple(of: 2) && col.isMultiple(of: 2) && row + 2 <= rows && col + 2 <= columns {
                        accents.wire(a, projected[i + 2 * stride + 2])
                    }
                case 2:
                    if row.isMultiple(of: 4) { accents.wire(a, b) }
                    else if (row + col) % 7 != 0 { latitudes.wire(a, b) }
                    if (row * 11 + col * 7) % 13 == 0 {
                        specks.addEllipse(in: CGRect(x: a.x - 0.58, y: a.y - 0.58, width: 1.16, height: 1.16))
                    }
                default:
                    if row.isMultiple(of: 5) { accents.wire(a, b) }
                    else { latitudes.wire(a, b) }
                }
            }
        }
        context.fill(body, with: .color(paper))
        context.fill(body, with: .color(pigment.opacity(variant == 3 ? 0.05 : 0.14)))
        context.fill(shade, with: .color(pigment.opacity(variant == 0 ? 0.23 : 0.14)))
        context.fill(cap, with: .color(ink.opacity(Light.soft)))
        context.fill(cap, with: .color(pigment.opacity(variant == 3 ? 0.30 : 0.55)))
        stroke(longitudes, ink.opacity(variant == 0 ? 0.24 : 0.42), hairline)
        stroke(latitudes, pigment.opacity(variant == 0 ? 0.35 : 0.87), hairline * (variant == 3 && (side > 90 || small) ? 1.85 : 1.25))
        stroke(accents, ink.opacity(variant < 2 ? 0.26 : 0.84), hairline * (variant < 2 ? 1 : 1.8))
        context.fill(specks, with: .color(ink))
        stroke(rim, ink.opacity(Light.full), outline * 0.8)
        stroke(silhouette, ink.opacity(variant == 3 ? 0.42 : 0.92), outline)
    }

    private func landmarks(_ form: HeadForm, view: HeadProjection, mood: PortraitMood, openness: CGFloat) {
        func p(_ x: Double, _ y: Double) -> CGPoint { view.project(form.feature(x, y)) }
        func line(_ points: [CGPoint], _ color: Color, _ width: CGFloat) {
            var path = Path()
            path.addLines(points)
            stroke(path, color, width)
        }

        let grow = small ? 1.3 : 1.08
        for sign in [-1.0, 1.0] {
            func at(_ x: Double, _ y: Double) -> CGPoint { p(sign * x, y) }
            let turn = view.sy * sign
            let cocked = mood.frown == 0 && sign > 0 && form.person == .wave ? 1.7 : 0
            let lift = form.browLift * 0.5 + cocked + mood.brow * 3.2
            if turn < 0.78 {
                // A tapered brow, separate eyelids and a cut-out sclera stay legible over the grid.
                let drop = mood.frown * 4.5
                var brow = Path()
                brow.addLines([at(5, 45 - lift + drop), at(15, 42 - lift + drop * 0.35), at(20, 42 - lift),
                               at(24, 45 - lift - drop * 0.1), at(17, 44.6 - lift + drop * 0.35), at(6, 47.5 - lift + drop)])
                context.fill(brow, with: .color(ink))
                stroke(brow, ink, small ? 1.8 : 0.7)

                let shut = mood.shut || openness * mood.lids < 0.18
                let h = Double(openness) * mood.lids * grow
                let corner = at(5.5, 52.4), outer = at(21.5, 50.6 - mood.frown)
                var eyelid = Path()
                eyelid.move(to: corner)
                if shut {
                    let arch = mood.shut ? 8.5 * grow : 0.5
                    eyelid.addCurve(to: outer, control1: at(10, 52 - arch), control2: at(16, 51 - arch))
                    stroke(eyelid, ink, outline * (small ? 1.9 : 1.6))
                } else {
                    eyelid.addCurve(to: outer, control1: at(10, 51 - h * 4.4 + mood.frown * 2.4), control2: at(15, 50 - h * 4.4))
                    eyelid.addCurve(to: corner, control1: at(17, 51 + h * 4.2), control2: at(10, 52 + h * 3.4))
                    context.fill(eyelid, with: .color(paper))
                    let iris = at(13 + sign * view.sy * 2, 50.9)
                    let r = max(small ? 3.7 : 3, 3.5 - turn * 1.6) * (mood.lids > 1 ? 1.12 : 1)
                    var clipped = context
                    clipped.clip(to: eyelid)
                    let disk = Path(ellipseIn: CGRect(x: iris.x - r, y: iris.y - r, width: 2 * r, height: 2 * r))
                    clipped.fill(disk, with: .color(ink))
                    if mood.lids > 1 {
                        let spot = CGRect(x: iris.x - r * 0.52, y: iris.y - r * 0.52, width: r * 1.04, height: r * 1.04)
                        clipped.stroke(Path(ellipseIn: spot), with: .color(paper), lineWidth: max(0.85, hairline))
                    } else if !small {
                        clipped.fill(Path(ellipseIn: CGRect(x: iris.x - r * 0.55, y: iris.y - r * 0.6, width: r * 0.55, height: r * 0.55)), with: .color(paper))
                    }
                    stroke(eyelid, ink, outline)
                    // A heavier upper lid gives the eye its direction. It comes lower to say half closed.
                    if mood.lids <= 1 {
                        var lid = Path()
                        lid.move(to: corner)
                        lid.addCurve(to: outer, control1: at(10, 51 - h * 4.4 + mood.frown * 2.4), control2: at(15, 50 - h * 4.4))
                        stroke(lid, ink, outline * 1.8)
                    }
                }
                if !small {
                    line([at(9, 56), at(14, 57), at(19, 55)], ink.opacity(Light.half), hairline)
                    line([at(22, 54), at(25, 59), at(18, 65), at(14, 71)], ink.opacity(Light.half), hairline)
                }
            }
            if turn < 0.28 {
                line([at(4, 48), at(3, 55), at(4, 61), at(6, 62)], ink.opacity(Light.strong), outline * 0.82)
                line([at(7, 64), at(7, 66), at(4, 66), at(2, 67.5)], ink, outline)
            }
            if variant == 0 && !small {
                let temple = at(25, 39)
                let jaw = at(19, 81)
                line([temple, CGPoint(x: sign * 39, y: 25), CGPoint(x: sign * 44, y: 25)], ink.opacity(Light.strong), hairline)
                line([jaw, CGPoint(x: sign * 31, y: 89), CGPoint(x: sign * 40, y: 89)], ink.opacity(Light.strong), hairline)
                for anchor in [temple, jaw] {
                    dot(anchor, 1.7, ink)
                    dot(anchor, 1, paper)
                }
            }
        }
        line([p(-2, 67), p(0, 68), p(2, 67)], ink, outline)
        let corner = 76 - mood.smile * 4.5
        if mood.parted > 0.5 {
            let grin = mood.smile > 0.5
            let w = grin ? 13.0 : 5.5, depth = grin ? 10.0 : 8.0
            var lips = Path()
            lips.move(to: p(-w, corner))
            lips.addQuadCurve(to: p(w, corner), control: p(0, grin ? 77 : 69))
            lips.addQuadCurve(to: p(-w, corner), control: p(0, corner + depth * 1.9))
            context.fill(lips, with: .color(ink))
            if grin {
                var teeth = Path()
                teeth.move(to: p(-w * 0.82, corner + 1.4))
                teeth.addQuadCurve(to: p(w * 0.82, corner + 1.4), control: p(0, 78))
                teeth.addQuadCurve(to: p(-w * 0.82, corner + 1.4), control: p(0, corner + depth))
                context.fill(teeth, with: .color(paper))
            }
            stroke(lips, ink, outline)
        } else {
            let left = p(-12, corner), right = p(12, corner - (mood.frown > 0 ? 1 : 0))
            var lips = Path()
            lips.addLines([left, p(-4, 73.4), p(0, 74.2), p(4, 73.4), right, p(6, 79), p(0, 80), p(-6, 79)])
            context.fill(lips, with: .color(paper))
            context.fill(lips, with: .color(pigment.opacity(Light.half)))
            if !small { stroke(lips, ink.opacity(Light.strong), hairline) }
            line([left, p(-5, 76.4), p(0, 76.2), p(5, 76.4), right], ink, outline * (small ? 1.7 : 1.35))
        }
        if !small { line([p(-6, 84.5), p(0, 85.5), p(6, 84.5)], ink.opacity(Light.half), hairline) }
    }
}

private extension Path {
    mutating func wire(_ a: CGPoint, _ b: CGPoint) {
        move(to: a)
        addLine(to: b)
    }

    mutating func facet(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) {
        move(to: a)
        addLine(to: b)
        addLine(to: c)
        addLine(to: d)
        closeSubpath()
    }
}
