import ForeloopCore
import SwiftUI
import simd

struct RoadsterPortraitArt: View {
    let portrait: AgentProfile.Portrait
    let style: WorkspaceStyle
    let variant: Int
    let openness: CGFloat
    let yaw: CGFloat
    let pitch: CGFloat

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            guard side > 0 else { return }
            let paints = Paints(black: style.terminal, white: style.ink,
                                accent: portrait.tint.map(Color.init(hex:)) ?? style.focus)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            // Keep a two-unit gutter beyond the 100-unit drawing for the chin and brim at full tilt.
            context.scaleBy(x: side / 104, y: side / 104)
            let pen = Pen(context: context, paints: paints, detail: side >= 47,
                          eyes: portrait.eyes, open: max(0.06, min(1, openness)))
            if variant < 3 {
                let pose = Pose(yaw: yaw, pitch: pitch)
                let head = Driver(pen: pen, pose: pose, person: portrait.person ?? .wave,
                                  hologram: variant == 1, machine: variant == 2)
                head.draw()
            } else {
                pen.animal(portrait.shape, mechanical: variant == 4)
            }
        }
    }
}

private typealias V = SIMD3<Double>
private typealias Point = (Double, Double)

/// Resolve the three paints once per frame. All the lighting ramps come from the active HUD.
private struct Paints {
    let black: Color
    let white: Color
    let accent: Color
    private let ground: V
    private let value: V
    private let dye: V

    init(black: Color, white: Color, accent: Color) {
        self.black = black
        self.white = white
        self.accent = accent
        func components(_ color: Color) -> V {
            let c = color.resolve(in: EnvironmentValues())
            return V(Double(c.red), Double(c.green), Double(c.blue))
        }
        ground = components(black)
        value = components(white) - ground
        let pigment = components(accent) - ground
        // A black custom dye still needs reflected light on the glass and iris.
        dye = pigment + value * max(0, 0.34 - simd_reduce_max(pigment))
    }

    func tone(_ light: Double, _ tint: Double = 0) -> Color {
        let v = ground + value * light + dye * tint
        return Color(red: min(1, v.x), green: min(1, v.y), blue: min(1, v.z))
    }
}

/// Both the side instruments on the model and the flat animal insignia use these vector primitives.
private struct Pen {
    var context: GraphicsContext
    let paints: Paints
    let detail: Bool
    let eyes: AgentProfile.Portrait.Eyes
    let open: Double

    func path(_ points: [Point]) -> Path {
        Path { p in
            if let first = points.first { p.move(to: CGPoint(x: first.0, y: first.1)) }
            for (x, y) in points.dropFirst() { p.addLine(to: CGPoint(x: x, y: y)) }
        }
    }

    func fill(_ points: [Point], _ color: Color) {
        var p = path(points)
        p.closeSubpath()
        context.fill(p, with: .color(color))
    }

    func line(_ points: [Point], _ color: Color, _ width: Double = 1) {
        context.stroke(path(points), with: .color(color), style: .init(lineWidth: width, lineJoin: .round))
    }

    func disk(_ x: Double, _ y: Double, _ r: Double, _ color: Color) {
        let box = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
        context.fill(Path(ellipseIn: box), with: .color(color))
    }

    func placed(_ x: Double, _ y: Double, _ scale: Double = 1) -> Pen {
        var copy = self
        copy.context.translateBy(x: x, y: y)
        copy.context.scaleBy(x: scale, y: scale)
        return copy
    }

    /// Optical iris at the local origin. Leave the housing still as the shutter closes.
    func optic() {
        let c = paints
        disk(0, 0, 10, c.black)
        disk(0, 0, 9.1, c.tone(0.63))
        disk(0, 0, 8, c.tone(0.10))
        if detail {
            for i in 0..<12 {
                var tick = self
                tick.context.rotate(by: .degrees(Double(i) * 30))
                tick.line([(0, -9.5), (0, -7.1)], i % 3 == 0 ? c.white : c.black, 0.8)
            }
        }
        disk(0, 0, 6.5, c.tone(0.12, 0.34))
        var lens = self
        lens.context.scaleBy(x: 1, y: open)
        switch eyes {
        case .loops:
            lens.disk(0, 0, 5.5, c.tone(0.35, 0.85))
            lens.disk(0, 0, 3.4, c.black)
            lens.disk(0, 0, 1.7, c.white)
        case .dots:
            lens.disk(0, 0, 4, c.white)
        case .arcs:
            lens.line([(-5, 1), (-2, -2), (2, -2), (5, 1)], c.white, 2.5)
        case .bars:
            for x in [-3.5, 0, 3.5] { lens.line([(x, -3.6), (x, 3.6)], c.white, 2) }
        }
    }
}

/// Orthographic camera. A local tangent plane lets the graphic details turn with the mesh.
private struct Pose {
    let right: V
    let down: V
    let front: V

    init(yaw: CGFloat, pitch: CGFloat) {
        let s = sin(Double(yaw)), c = cos(Double(yaw))
        let t = sin(Double(pitch)), u = cos(Double(pitch))
        right = V(c, -s * t, -s * u)
        down = V(0, u, -t)
        front = V(s, c * t, c * u)
    }

    func turn(_ v: V) -> V { right * v.x + down * v.y + front * v.z }

    func project(_ vertices: [V]) -> [Point] {
        vertices.map {
            let p = turn($0)
            return (p.x, p.y)
        }
    }

    func panel(_ pen: Pen, at p: V, facing angle: Double) -> Pen? {
        let normal = turn(V(sin(angle), 0, cos(angle)))
        guard normal.z > 0.11 else { return nil }
        let x = turn(V(cos(angle), 0, -sin(angle)))
        let o = turn(p)
        var copy = pen
        copy.context.concatenate(CGAffineTransform(a: x.x, b: x.y, c: down.x, d: down.y, tx: o.x, ty: o.y))
        return copy
    }
}

private struct Driver {
    let pen: Pen
    let pose: Pose
    let person: AgentProfile.Portrait.Person
    let hologram: Bool
    let machine: Bool
    private var c: Paints { pen.paints }

    // Cross sections run down the brow, eye socket, cheek, mouth, mandible and chin.
    // Each ring carries its own depth centre so the jaw comes forward in profile.
    private struct Section {
        let y, radius, depth, centre: Double

        init(_ y: Double, _ radius: Double, _ depth: Double, _ centre: Double = 0) {
            self.y = y
            self.radius = radius
            self.depth = depth
            self.centre = centre
        }
    }

    private var face: [Section] {
        if machine {
            return [
                Section(-41, 4, 5), Section(-38, 22, 23), Section(-29, 32, 32),
                Section(-14, 35, 36), Section(-10, 33, 36), Section(4, 33, 35),
                Section(10, 32, 32, 2), Section(22, 30, 28, 7),
                Section(34, 22, 21, 13), Section(39, 13, 13, 19), Section(40, 0, 0, 19)
            ]
        }
        let jaw: Double = switch person {
        case .wave, .bob, .bun: 18
        case .beard, .cap, .crop: 24
        default: 21
        }
        return [
            Section(-38, 0, 0), Section(-32, 22, 23), Section(-22, 28, 29),
            Section(-10, 30, 31), Section(-6, 29, 32), Section(0, 29, 29),
            Section(7, 29, 30), Section(15, 27, 27, 2), Section(23, jaw + 2, 23, 6),
            Section(29, jaw - 2, 17, 11), Section(36, 10, 10, 17), Section(38, 0, 0, 17)
        ]
    }

    private func point(_ section: Section, _ a: Double, shell: Bool = false) -> V {
        let x = section.radius * sin(a)
        var z = section.centre + section.depth * cos(a)
        if !shell && !machine && cos(a) > 0 {
            // The bridge and tip stand proud of the face, the sockets sit behind the cheekbones.
            let mid = max(0, 1 - abs(x) / 8)
            let ridge = max(0, 1 - abs(section.y - 7) / 15)
            z += 8 * mid * ridge
        }
        let flat = !shell && (person == .crop || person == .bun)
        return V(x, flat ? max(-32, section.y) : section.y, z)
    }

    /// Model the hair or helmet shell as a second loft, with a different rim for every head.
    private func crown(_ section: Section, _ a: Double) -> V {
        var p = point(section, a, shell: true)
        let edge = min(1, max(0, (section.y + 44) / 32))
        let side = 1 - max(0, cos(a))
        switch person {
        case .wave:
            p.x -= (1 - edge) * 13
            p.y -= sin(a * 2) * 7 * edge
        case .curls:
            let scallop = cos(10 * a + 2 * edge) * min(1, edge * 3) * 4
            p.x += scallop * sin(a)
            p.z += scallop * cos(a)
            p.y -= scallop * edge
            p.x *= 1.09
        case .cap:
            p.z += pow(max(0, cos(a)), 3) * pow(edge, 5) * 12
            p.x *= 1 + pow(edge, 7) * 0.12
        case .crop:
            p.y = max(-34, p.y)
            p.y -= 5 * edge
        case .bob:
            p.y += max(0, min(1, (side - 0.18) * 4)) * edge * 42
            p.x *= 1 + edge * 0.08
        case .bun:
            p.y = max(-34, p.y) + edge * (4 - 12 * max(0, cos(a)))
            p.x *= 0.96
        case .beanie:
            p.y += 3 * edge
            p.x *= 1.07
            p.z *= 1.05
        case .beard:
            p.y -= 11 * edge + cos(3 * a) * 3
            p.x += 6 * (1 - edge)
        }
        return p
    }

    private func material(_ n: V, _ p: V, shell: Bool) -> Color {
        let key = max(0, simd_dot(n, V(-0.48, -0.68, 0.55)))
        let rim = pow(1 - min(1, n.z), 3)
        let glint = pow(max(0, simd_dot(n, V(-0.3, -0.4, 0.866))), 12)
        let whiskers = person == .beard && !shell && !machine && p.y > 17 - abs(p.x) * 0.4
        if hologram {
            let shine = 0.38 * rim + 0.22 * glint
            return shell || whiskers ? c.tone(0.03 + shine, 0.12 + key * 0.26)
                         : c.tone(0.06 + shine + key * 0.22, 0.32 + 0.58 * key)
        }
        if shell {
            let band = person == .beanie && p.y > -20
            let stripe = machine && (abs(p.x) < 6 || person == .cap || person == .bob)
            let base = machine ? 0.19 + 0.53 * key : 0.06 + 0.17 * key
            return c.tone(base + 0.33 * rim + 0.32 * glint, stripe || band ? 0.58 : 0.05)
        }
        if machine && p.y >= -10 && p.y < 10 {
            return c.tone(0.035 + glint * 0.3, 0.06 + rim * 0.25)
        }
        if machine || p.x > 0 {
            let panel = p.y > 9 && p.y < 23 ? 0.28 : 0.10
            return c.tone(panel + 0.36 * key + 0.4 * glint + rim * 0.31, p.y < -7 ? 0.4 : 0.05)
        }
        if whiskers { return c.tone(0.06 + key * 0.14) }
        let base = person == .curls || person == .crop ? 0.17 : 0.32
        return c.tone(base + 0.49 * key + rim * 0.14, 0.09)
    }

    private func loft(_ sections: [Section], shell: Bool) {
        let count = shell && person == .curls ? 36 : pen.detail ? 28 : 16
        var previous = [V]()
        for section in sections {
            let ring = (0..<count).map { i -> V in
                let a = Double(i) * 2 * .pi / Double(count)
                return shell ? crown(section, a) : point(section, a)
            }
            defer { previous = ring }
            guard !previous.isEmpty else { continue }
            for i in ring.indices {
                let j = (i + 1) % count
                let a = previous[i], b = previous[j], d = ring[i], e = ring[j]
                if shell && section.y == -11 {
                    // Looking up exposes only the near half of the brim. Its far side is behind the skull.
                    let angle = (Double(i) + 0.5) * 2 * .pi / Double(count)
                    if pose.turn(V(sin(angle), 0, cos(angle))).z < 0.12 { continue }
                }
                let normal = simd_cross(pose.turn(e - a), pose.turn(d - b))
                guard normal.z > 0.001 else { continue }
                let n = simd_normalize(normal)
                let center = (a + b + d + e) * 0.25
                let paint = material(n, center, shell: shell)
                let vertices = pose.project([a, b, e, d])
                var tile = pen.path(vertices)
                tile.closeSubpath()
                // Overlap adjacent facets by half a pixel to avoid antialiasing pinholes.
                pen.context.stroke(tile, with: .color(paint), lineWidth: pen.detail ? 0.54 : 1.25)
                pen.context.fill(tile, with: .color(paint))
                if shell && section.y == -12 {
                    let rim = hologram ? c.tone(0.5, 0.7) : c.tone(0.12, 0.08)
                    pen.line([vertices[2], vertices[3]], rim, person == .cap || person == .beanie ? 2.3 : 0.75)
                }
                guard pen.detail else { continue }
                if hologram {
                    let wire = c.tone(0.65, 0.5).opacity(0.24 + 0.60 * (1 - n.z))
                    pen.context.stroke(tile, with: .color(wire), lineWidth: 0.4)
                } else if !shell && (machine || center.x > 0) {
                    pen.context.stroke(tile, with: .color(c.black.opacity(0.28)), lineWidth: 0.42)
                }
            }
        }
    }

    func draw() {
        if hologram && pen.detail {
            let base = Path(ellipseIn: CGRect(x: -27, y: 41, width: 54, height: 7))
            pen.context.stroke(base, with: .color(c.accent.opacity(0.58)), lineWidth: 0.8)
        }
        if person == .bun {
            let p = pose.turn(V(0, -36, -7))
            let knot = pen.placed(p.x, p.y)
            knot.disk(0, 0, 13, c.tone(0.30, 0.48))
            knot.disk(0, 1, 11, c.tone(0.11, 0.21))
            knot.line([(-8, -2), (-4, -7), (2, -8)], c.tone(0.46, 0.16), 1.7)
            knot.line([(-12, 0), (12, 0)], c.accent, 3.7)
        }
        for side in [-1.0, 1.0] { ear(side, near: false) }
        loft(face, shell: false)
        if machine { helmet() } else { features() }
        let width: Double = machine ? 36 : 32
        // Turn the lower edge inward to cover the underside at upward pitch.
        let hood = [Section(-44, 0, 0), Section(-41, 18, 19), Section(-33, width - 6, width - 6),
                    Section(-23, width - 1, width - 1), Section(-18, width, width),
                    Section(-12, width, width + 2), Section(-11, width - 9, width - 10)]
        loft(hood, shell: true)
        trim(hood)
        for side in [-1.0, 1.0] { ear(side, near: true) }
        if hologram && pen.detail {
            var raster = pen
            raster.context.blendMode = .sourceAtop
            for y in stride(from: -46.0, through: 42, by: 2.6) {
                raster.line([(-46, y), (46, y)], c.black.opacity(0.36), 0.65)
            }
        }
    }

    /// Follow the actual surface of the crown. On the far side of the head
    /// the individual seams disappear behind the silhouette as it turns.
    private func trim(_ hood: [Section]) {
        func seam(_ knots: [(Int, Double)], _ paint: Color, _ weight: Double) {
            var segment: [Point] = []
            for (index, angle) in knots {
                let tilt = Double(5 - index) / 5
                let normal = pose.turn(V(sin(angle), -tilt, cos(angle)))
                if normal.z <= 0.15 {
                    if segment.count > 1 { pen.line(segment, paint, weight) }
                    segment.removeAll(keepingCapacity: true)
                    continue
                }
                let p = pose.turn(crown(hood[index], angle))
                segment.append((p.x, p.y))
            }
            if segment.count > 1 { pen.line(segment, paint, weight) }
        }
        let bright = hologram ? c.tone(0.48, 0.8) : c.tone(0.74, 0.14)
        let dark = c.tone(0.04, 0.10)
        let accent = hologram ? c.tone(0.32, 0.72) : c.accent
        switch person {
        case .wave, .beard:
            let sweep: Double = person == .wave ? -1 : 1
            for (i, paint) in [accent, bright, dark].enumerated() {
                let offset = Double(i) * 0.31
                seam([(4, sweep * (1.04 - offset)), (3, sweep * (0.73 - offset)),
                      (2, sweep * (0.25 - offset)), (1, sweep * (-0.47 - offset))],
                     paint, i == 0 ? 3.1 : 1.4)
            }
        case .curls:
            for i in -3...3 {
                let a = Double(i) * 0.63
                seam([(2, a), (3, a - 0.06), (4, a - 0.17)], i == 0 ? accent : bright, 1.8)
            }
        case .cap:
            let rim = (-9...9).map { (5, Double($0) / 6) }
            seam(rim, dark, 4.5)
            seam(rim, accent, 1.6)
            for side in [-1.0, 1.0] {
                seam([(1, 0.13 * side), (2, 0.45 * side), (3, 0.61 * side), (4, 0.62 * side)], dark, 1)
            }
            if let badge = pose.panel(pen, at: V(0, -26, machine ? 33 : 29), facing: 0) {
                badge.fill([(-9, -4), (10, -4), (5, 4), (-14, 4)], dark)
                for x in [-6.0, -1, 4] { badge.line([(x - 2, 2), (x + 1, -2)], bright, 2) }
            }
        case .crop:
            for x in [-0.82, -0.66, -0.50] {
                seam([(2, x), (3, x + 0.12), (5, x + 0.17)], accent, 2.5)
            }
        case .bob:
            for side in [-1.0, 1.0] {
                seam([(1, 1.17 * side), (2, 0.91 * side), (3, 0.87 * side),
                      (4, 0.99 * side), (5, 1.00 * side)], bright, 1.4)
                seam([(3, 1.14 * side), (5, 1.17 * side)], accent, 3)
            }
        case .bun:
            for i in -2...2 {
                let a = Double(i) * 0.52
                seam([(1, a * 0.48), (2, a * 0.77), (3, a), (4, a)], i == 0 ? accent : bright, 1)
            }
        case .beanie:
            for i in -14...14 {
                let a = Double(i) * 0.19
                seam([(4, a), (5, a - 0.03)], dark.opacity(0.68), 1.4)
            }
        }
    }

    private func ear(_ side: Double, near: Bool) {
        let center = pose.turn(V(side * (machine ? 34 : 30), 3, -1))
        guard (center.z > 3) == near else { return }
        if !machine && (side < 0 || hologram) {
            pen.disk(center.x, center.y, 5, hologram ? c.tone(0.36, 0.54) : c.tone(0.58))
            pen.disk(center.x, center.y, 3, c.tone(0.17, 0.20))
            if person == .bob || person == .bun {
                pen.disk(center.x, center.y + 6, 2, c.white)
            }
            return
        }
        let angle = side * 1.26
        guard let mount = pose.panel(pen, at: V(side * (machine ? 36 : 32), 2, 2), facing: angle) else { return }
        let p = mount.placed(0, 0, machine ? 1.26 : 1)
        p.fill([(-12, -7), (-6, -13), (8, -13), (12, -9), (12, 6),
                (5, 13), (-8, 13), (-12, 8)], c.tone(0.39))
        p.line([(-12, 4), (-12, -7), (-6, -13), (8, -13)], c.white, 1.2)
        p.disk(0, 0, 10, c.black)
        p.disk(0, 0, 8.5, c.tone(0.30))
        p.disk(0, 0, 7, c.tone(0.08))
        p.line([(-5, 0), (-3, -3), (3, -3), (5, 0)], c.accent, 2)
        if pen.detail {
            for x in [-4.0, 0, 4] { p.line([(x, 8), (x, 11)], c.black, 1.5) }
        }
    }

    private func features() {
        for side in [-1.0, 1.0] {
            guard let eye = pose.panel(pen, at: V(12 * side, 0, 27), facing: side * 0.42) else { continue }
            if side > 0 && !hologram {
                eye.fill([(-10, -5), (-5, -11), (6, -11), (15, -6), (15, 3),
                          (6, 11), (-4, 11), (-10, 5)], c.black)
                eye.line([(-9, -6), (-5, -10), (6, -10), (14, -6)], c.accent, 2.5)
                eye.optic()
                eye.fill([(-7, 12), (5, 12), (15, 4), (13, 14), (6, 21), (-2, 21)], c.tone(0.46))
                eye.line([(-8, 11), (5, 11), (15, 3)], c.white, 1)
                eye.line([(-3, 23), (5, 23), (12, 16)], c.black, 3)
                if pen.detail {
                    eye.line([(1, 14), (6, 14), (15, 6)], c.black, 1)
                    eye.line([(0, 17), (4, 17), (7, 14)], c.accent, 1.4)
                    eye.disk(5, 18, 1.1, c.black)
                    eye.line([(-2, -11), (-2, -15), (2, -19)], c.white, 1.2)
                    eye.line([(10, -9), (16, -16)], c.black, 1.8)
                }
            } else {
                humanEye(eye, side)
            }
        }
        if let p = pose.panel(pen, at: V(0, 0, 29), facing: 0) {
            let shadow = hologram ? c.tone(0.02, 0.2) : c.tone(0.16)
            pen.fill(pose.project([V(-2, -3, 31), V(-6, 11, 31), V(-2, 14, 31),
                                  V(4, 13, 32), V(6, 10, 31), V(2, 3, 33)]), shadow)
            pen.fill(pose.project([V(-2, -3, 31), V(-2, 9, 37), V(4, 11, 33), V(2, 1, 33)]),
                     c.tone(0.78, 0.16))
            p.line([(-5, 12), (-3, 12), (-1, 13)], c.black, 1.1)
            if person == .beard {
                p.fill([(-14, 23), (-9, 16), (-3, 15), (0, 16), (3, 15),
                        (9, 16), (14, 23), (5, 19), (-5, 19)], c.black)
            }
            let smile: Double = person == .wave || person == .curls ? 17.8 : 20
            p.fill([(-10, smile), (-3, 17.8), (0, 18.6), (3, 17.8), (10, 20), (1, 21)], c.black)
            p.line([(-6, 21), (0, 23), (5, 22)], c.tone(0.58, 0.25), 1.5)
            if !hologram {
                p.line([(0, -19), (0, -7), (4, -3), (4, 4), (8, 9), (8, 14), (15, 21)],
                       c.black, 2.4)
                p.line([(0, -16), (0, -7), (4, -3), (4, 4)], c.accent, 1)
                pen.line(pose.project([V(0, 37, 21), V(0, 30, 27), V(6, 24, 28), V(13, 24, 24)]),
                         c.black, 2.1)
                if pen.detail {
                    p.line([(3, 35), (3, 31), (8, 26), (12, 26)], c.tone(0.6), 0.9)
                    p.disk(3, 32, 1.5, c.black)
                    p.disk(3, 32, 0.75, c.white)
                }
            }
        }
    }

    private func humanEye(_ mount: Pen, _ side: Double) {
        var eye = mount
        eye.context.scaleBy(x: side, y: 1)
        let lit = hologram ? c.tone(0.74, 0.45) : c.white
        let arch: Double = person == .wave || person == .bob ? -11 : -8
        eye.fill([(-8, -6), (3, arch), (10, -7), (4, arch + 3), (-7, -3)], c.black)
        if pen.detail {
            eye.line([(-6, 5), (1, 6), (9, 3)], c.tone(0.04, 0.1).opacity(0.52), 1.1)
            eye.line([(-3, 9), (7, 8), (11, 5)], lit.opacity(0.43), 1)
        }
        if person == .crop {
            let frame: [Point] = [(-10, -6), (10, -6), (12, -2), (8, 7), (-4, 7), (-10, 2), (-10, -6)]
            eye.fill(frame, c.tone(0.13, 0.2))
            eye.line(frame, c.black, 2.5)
            eye.line([(-10, -5), (9, -5)], lit, 1.4)
        }
        if pen.eyes == .arcs || pen.open < 0.2 {
            eye.line([(-7, 1), (0, -2 * pen.open), (8, 0)], c.black, 2.8)
            return
        }
        eye.context.scaleBy(x: 1, y: pen.open)
        eye.fill([(-8, 1), (-3, -3), (4, -3), (9, -1), (3, 4), (-4, 3)], c.black)
        eye.fill([(-6, 1), (-2, -1.6), (6, -1.6), (3, 2), (-3, 2)], lit)
        if pen.eyes == .bars {
            eye.line([(0, -2), (0, 3)], c.black, 3.2)
        } else {
            eye.disk(0, 0, 2.9, c.black)
            if pen.eyes == .loops {
                eye.disk(0, 0, 1.9, c.tone(0.12, 0.67))
                eye.disk(0, 0, 1.1, c.black)
            }
        }
        if pen.detail { eye.disk(-1, -1, 0.85, lit) }
    }

    private func helmet() {
        let split = person == .curls || person == .bun || person == .crop
        for side in [-1.0, 1.0] {
            guard var p = pose.panel(pen, at: V(side * 14, 0, 32), facing: side * 0.43) else { continue }
            p.context.scaleBy(x: side, y: 1)
            p.line([(-15, -9), (3, -10), (14, -8), (19, -4)], c.tone(0.7), 1)
            p.line([(-15, 7), (8, 7), (17, 2)], c.black, 2.4)
            p.fill([(-13, 8), (6, 8), (17, 3), (15, 13), (5, 24), (0, 24)], c.tone(0.42))
            p.fill([(-11, 8), (6, 8), (17, 3), (8, 12), (-4, 14)], c.tone(0.75))
            p.line([(-1, 15), (8, 14), (17, 6)], c.black, 1.6)
            if split {
                p.placed(0, -1, 0.9).optic()
            } else {
                let height = (person == .beard ? 6.0 : 4) * pen.open
                p.fill([(-15, -height), (5, -height), (17, -5), (8, height), (-15, height)],
                       c.tone(0.12, 0.87))
                p.line([(-15, 0), (6, 0), (14, -3)], c.tone(0.78, 0.5), max(0.6, 2 * pen.open))
                switch pen.eyes {
                case .bars:
                    for x in [-4.0, 0, 4] { p.line([(x, -height), (x, height)], c.black, 1.6) }
                case .loops:
                    p.disk(0, 0, height, c.black)
                    p.disk(0, 0, height * 0.55, c.white)
                case .dots:
                    p.disk(0, 0, height * 0.8, c.white)
                case .arcs:
                    p.line([(-5, height), (0, -height), (5, height)], c.black, 2)
                }
            }
            if pen.detail {
                p.line([(3, 18), (9, 16), (15, 10)], c.accent, 1.1)
                for i in 0..<3 {
                    let x = Double(i) * 3
                    p.line([(x - 2, 9), (x, 11)], c.black, 1.2)
                }
            }
        }
        if let p = pose.panel(pen, at: V(0, 0, 35), facing: 0) {
            let width: Double = person == .beard || person == .crop ? 16 : 12
            p.fill([(-5, 8), (5, 8), (width, 21), (width - 4, 31), (0, 36),
                    (4 - width, 31), (-width, 21)], c.tone(0.08))
            p.fill([(0, 8), (5, 8), (width, 21), (0, 17), (-width, 21), (-5, 8)], c.tone(0.50))
            p.fill([(0, 8), (5, 8), (width, 21), (0, 17)], c.tone(0.29))
            for i in 0..<3 {
                let y = 22.0 + Double(i) * 4
                let x = width - 4 - Double(i)
                p.line([(-x, y), (0, y - 1.5), (x, y)], i == 2 ? c.accent : c.tone(0.56), 1.6)
            }
            p.line([(4 - width, 32), (0, 36), (width - 4, 32)], c.tone(0.68), 1.25)
        }
    }
}

private extension Pen {
    /// Half silhouettes and eye positions for the racing team crests. The last point
    /// returns to the centreline. Mirror the cut once, then light the sides separately.
    func animal(_ shape: AgentProfile.Portrait.Shape, mechanical: Bool) {
        let contour: [Point]
        let eye: Point
        let snout: Double
        switch shape {
        case .square:
            contour = [(0,-32), (16,-28), (23,-39), (36,-39), (44,-31), (44,-20),
                       (37,-13), (42,5), (37,24), (16,39), (0,42)]
            eye = (17,0)
            snout = 18
        case .circle:
            contour = [(0,-34), (17,-30), (31,-20), (39,-23), (46,-16), (43,-5),
                       (39,-2), (40,14), (32,26), (15,34), (0,36)]
            eye = (18,-5)
            snout = 11
        case .triangle:
            contour = [(0,-25), (14,-22), (44,-43), (40,-6), (48,7), (35,10),
                       (39,15), (20,25), (7,40), (0,44)]
            eye = (17,0)
            snout = 29
        case .diamond:
            contour = [(0,-28), (15,-25), (34,-44), (37,-10), (46,0), (38,1),
                       (47,13), (37,12), (42,21), (17,31), (8,39), (0,42)]
            eye = (16,0)
            snout = 19
        case .hexagon:
            contour = [(0,-32), (18,-27), (44,-39), (41,-9), (45,4),
                       (37,22), (16,34), (0,44)]
            eye = (19,0)
            snout = 14
        case .arch:
            contour = [(0,-13), (6,-12), (13,-37), (23,-47), (29,-45), (31,-27),
                       (23,-6), (34,10), (31,29), (14,42), (0,45)]
            eye = (15,11)
            snout = 28
        case .capsule:
            contour = [(0,-41), (21,-34), (34,-24), (42,-1), (36,-5), (42,19),
                       (32,15), (33,29), (12,35), (0,45)]
            eye = (17,-1)
            snout = 12
        case .star:
            contour = [(0,-31), (14,-29), (29,-36), (43,-27), (48,-11),
                       (41,12), (24,17), (12,41), (0,44)]
            eye = (14,3)
            snout = 29
        }
        for side in [-1.0, 1.0] {
            var half = self
            half.context.scaleBy(x: side, y: 1)
            half.animalHalf(shape, contour: contour, eye: eye, snout: snout,
                            lit: side < 0, plate: mechanical && side > 0)
        }
        let c = paints
        let bird = shape == .hexagon || shape == .capsule
        if bird {
            let width: Double = shape == .hexagon ? 10 : 15
            let tip: Double = shape == .hexagon ? 33 : 45
            fill([(-width, snout), (0, snout - 10), (width, snout), (0, tip)], c.black)
            fill([(2 - width, snout), (0, snout - 7), (width - 2, snout), (0, tip - 4)],
                 c.tone(0.17, 0.78))
            fill([(2 - width, snout), (0, snout - 7), (0, tip - 7)], c.tone(0.7, 0.29))
        } else {
            let w: Double = shape == .square || shape == .circle ? 12 : 8
            fill([(-w, snout), (0, snout - 3), (w, snout), (4, snout + 7),
                  (0, snout + 8), (-4, snout + 7)], c.black)
            line([(0, snout + 7), (0, snout + 11)], c.black, 2)
            if detail { line([(1 - w, snout), (-1, snout - 2)], c.tone(0.6), 1.3) }
        }
        if mechanical {
            line([(0, contour[0].1), (0, eye.1 - 11), (4, eye.1 - 7), (4, eye.1 + 2)],
                 c.black, 1.8)
            if detail { line([(2, eye.1 - 18), (2, eye.1 - 12), (6, eye.1 - 8)], c.accent, 1) }
        }
    }

    private func animalHalf(_ shape: AgentProfile.Portrait.Shape, contour: [Point], eye: Point,
                            snout y: Double, lit: Bool, plate: Bool) {
        let c = paints
        let dark = c.tone(0.09, 0.08)
        let bright = c.tone(0.84, 0.15)
        let base = plate ? c.tone(0.37) : c.tone(lit ? 0.27 : 0.16, 0.65)
        let shade = plate ? c.tone(0.13) : c.tone(0.11, 0.33)
        fill(contour, base)
        line(contour, lit ? bright : c.tone(0.54, 0.16), detail ? 1.4 : 2)
        switch shape {
        case .square:
            fill([(16,-28), (28,-35), (38,-31), (40,-23), (35,-17)], dark)
            fill([(4,0), (9,-14), (22,-18), (33,-8), (29,8), (12,15)], shade)
            fill([(0,8), (15,12), (26,27), (14,37), (0,38)], bright)
        case .circle:
            fill([(30,-20), (39,-19), (42,-14), (39,-6)], shade)
            fill([(0,2), (17,7), (37,0), (40,14), (31,25), (15,33), (0,36)], bright)
            for i in 0..<3 {
                let v = 12.0 + Double(i) * 5
                line([(14,v), (29,v - 1), (47,v + Double(i) * 3 - 4)], dark, 1.7)
            }
        case .triangle, .diamond:
            let fox = shape == .triangle
            fill([(17,-21), (fox ? 39 : 32,-33), (33,-9)], dark)
            fill([(20,-19), (fox ? 34 : 30,-26), (30,-13)], bright)
            fill([(0,-21), (7,-3), (3,y - 2), (0,y)], bright)
            fill([(4,y), (15,8), (27,4), (42,7), (25,17), (32,16), (6,y + 8), (0,y + 8)], bright)
            if !fox {
                fill([(5,-26), (12,-25), (11,-14)], dark)
                fill([(27,12), (43,12), (32,17)], shade)
                if detail { line([(11,21), (25,20), (43,25)], dark, 1.6) }
            }
        case .hexagon:
            disk(20, 0, 19, bright)
            disk(20, 0, 15, shade)
            fill([(0,-6), (9,-17), (38,-30), (25,-16), (8,-2)], dark)
            for i in 0..<3 {
                let x = 10.0 + Double(i) * 6
                fill([(x,20), (x + 4,18), (x,26)], bright)
            }
        case .arch:
            fill([(10,-9), (17,-35), (25,-41), (25,-24), (19,-6)], shade)
            fill([(0,-12), (5,0), (3,21), (0,27)], bright)
            fill([(0,23), (9,20), (20,30), (13,39), (0,42)], bright)
        case .capsule:
            fill([(0,-40), (17,-32), (28,-23), (9,-29), (17,-19), (0,-22)], shade)
            fill([(0,-2), (20,-15), (37,-8), (31,4), (15,14)], dark)
            fill([(15,29), (25,7), (37,14), (29,14), (31,24)], shade)
        case .star:
            fill([(7,-23), (17,-30), (30,-34), (42,-26), (46,-10), (39,7),
                  (28,9), (23,-4), (30,-12), (34,-7), (37,-16), (29,-23), (20,-21), (14,-13)], bright)
            line([(30,-12), (36,-5), (39,-16), (29,-26), (19,-23)], dark, 3)
            fill([(0,-22), (6,-2), (4,19), (11,30), (0,40)], bright)
        }
        let socket = placed(eye.0, eye.1, shape == .hexagon ? 1.27 : 1)
        if plate {
            socket.fill([(-12,-7), (-4,-15), (11,-13), (17,-7), (16,6), (5,15),
                         (-5,13), (-13,6)], c.black)
            socket.fill([(-4,-13), (10,-12), (16,-6), (11,-5), (5,-10), (-8,-9)], c.accent)
            socket.placed(0, 0, 1.04).optic()
            socket.line([(-3,13), (6,13), (16,4)], c.white, 1.25)
            if detail {
                socket.line([(-5,-13), (-5,-19), (0,-24)], c.black, 1.8)
                socket.line([(0,13), (5,13), (12,7)], c.accent, 1)
                socket.disk(10, -8, 1.2, c.white)
            }
        } else {
            socket.fill([(-12,1), (-6,-7), (11,-9), (8,2), (0,7), (-7,5)], c.black)
            socket.line([(-9,-4), (0,-9), (11,-11)], bright, 2)
            var pupil = socket
            pupil.context.scaleBy(x: 1, y: open)
            switch eyes {
            case .arcs:
                pupil.line([(-6,1), (0,-3), (6,0)], c.white, 2.6)
            case .bars:
                pupil.fill([(-6,-3), (6,-5), (5,2), (-4,3)], c.white)
                pupil.line([(0,-4), (0,3)], c.black, 2.8)
            case .dots, .loops:
                pupil.disk(0, -1, 4.8, c.white)
                if eyes == .loops { pupil.disk(0, -1, 2.6, c.black) }
            }
        }
    }
}
