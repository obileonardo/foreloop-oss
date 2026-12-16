import ForeloopCore
import SwiftUI
import simd

/// A small phosphor portrait. Only a pose or appearance change requests another frame.
struct SiloSculpture: View {
    let portrait: AgentProfile.Portrait
    let style: WorkspaceStyle
    let openness: CGFloat
    let yaw: CGFloat
    let pitch: CGFloat

    private static let frames: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 8 * 1024 * 1024
        return cache
    }()

    var body: some View {
        GeometryReader { bounds in
            let side = min(bounds.size.width, bounds.size.height)
            if let image = frame(side: side) {
                Image(decorative: image, scale: 1).resizable().interpolation(.high)
                    .frame(width: side, height: side)
            } else {
                PortraitHead(portrait: portrait, style: style, openness: openness)
            }
        }
    }

    private func frame(side: CGFloat) -> CGImage? {
        let person = portrait.person ?? .wave
        let n = min(360, max(80, Int((side * 2).rounded())))
        let angle = Float(yaw), tilt = Float(pitch)
        let blink = Float(max(0, min(1, openness)))
        let tint = portrait.pigment(style)
        let palette = [style.terminal, tint, style.ink].map { $0.resolve(in: EnvironmentValues()) }
        let key = "\(person.rawValue)/\(portrait.eyes.rawValue)/\(n)/\(angle)/\(tilt)/\(blink)/\(palette)" as NSString
        if let image = Self.frames.object(forKey: key) { return image }
        guard let model = Bust.models[person] else { return nil }
        let renderer = BustRaster(size: n, yaw: angle, pitch: tilt)
        guard let image = renderer.draw(model, palette: palette, mood: portrait.eyes.mood, blink: blink) else { return nil }
        Self.frames.setObject(image, forKey: key, cost: n * n * 4)
        return image
    }
}

private typealias Point3 = SIMD3<Float>
private typealias Person = AgentProfile.Portrait.Person

/// Positions and connectivity come from the bundled MediaPipe canonical face (see MediaPipe-LICENSE).
/// Its open boundary stops at the temples and jaw. Close it toward the occiput before adding the hair.
private struct Bust {
    struct Vertex {
        var position: Point3
        var normal: Point3
        var reflectance: Float
    }

    var vertices: [Vertex] = []
    var triangles: [SIMD3<Int>] = []
    let person: Person

    static let models: [Person: Bust] = {
        guard let file = Bundle.module.url(forResource: "canonical_face_model", withExtension: "obj", subdirectory: "Faces"),
              let obj = try? String(contentsOf: file, encoding: .utf8) else { return [:] }
        var points: [Point3] = []
        var faces: [SIMD3<Int>] = []
        for line in obj.split(separator: "\n") {
            if line.hasPrefix("v ") {
                let fields = line.split(separator: " ").dropFirst().compactMap { Float($0) }
                guard fields.count == 3 else { return [:] }
                points.append(Point3(fields))
            } else if line.hasPrefix("f ") {
                let indices = line.split(separator: " ").dropFirst().compactMap { $0.split(separator: "/").first.flatMap { Int($0) } }
                guard indices.count == 3, indices.allSatisfy({ (1...468).contains($0) }) else { return [:] }
                faces.append(SIMD3<Int>(indices) &- 1)
            }
        }
        guard points.count == 468, faces.count == 898 else { return [:] }
        var models: [Person: Bust] = [:]
        for subject in Person.allCases {
            var model = Bust(person: subject)
            model.face(points, faces: faces)
            model.hair()
            models[subject] = model
        }
        return models
    }()

    private mutating func face(_ points: [Point3], faces: [SIMD3<Int>]) {
        // Width at chin, chin length, zygomatic width, nasal width, smile, skin reflectance.
        let shape: (jaw: Float, chin: Float, cheek: Float, nose: Float, smile: Float, tone: Float) = switch person {
        case .wave: (0.90, 1.00, 0.96, 0.90, 0.54, 0.94)
        case .curls: (1.05, 0.92, 1.06, 1.24, 0.73, 0.73)
        case .cap: (1.15, 0.96, 1.01, 1.06, 0.27, 0.93)
        case .crop: (1.04, 1.06, 1.00, 1.28, 0.12, 0.62)
        case .bob: (0.77, 0.96, 1.00, 0.80, 0.28, 0.98)
        case .bun: (0.86, 1.03, 0.93, 0.94, 0.43, 0.79)
        case .beanie: (1.02, 0.90, 1.08, 0.88, 0.48, 0.91)
        case .beard: (1.13, 1.03, 0.98, 1.10, 0.19, 0.87)
        }
        for var p in points {
            let x = abs(p.x), y = p.y
            let jaw = min(1, max(0, (-y - 2) * 0.18))
            let cheek = max(0, 1 - abs(y) * 0.25) * max(0, 1 - abs(x - 5) * 0.4)
            p.x *= 1 + jaw * (shape.jaw - 1) + cheek * (shape.cheek - 1)
            if y < -2 { p.y += (y + 2) * (shape.chin - 1) }
            if x < 2.8 && abs(y) < 2 {
                p.x *= 1 + (shape.nose - 1) * min(1, 2.8 - x)
                p.z += (1 - shape.nose) * 1.2
            }
            if abs(y + 4.3) < 2.2 && x < 4.8 {
                let corner = max(0, 1 - abs(x - 2.6) / 2.6)
                p.y += shape.smile * corner * (1 - abs(y + 4.3) / 2.2)
                p.y += (y < -4.3 ? 0.20 : -0.20) * max(0, 1 - x / 2.5)
                p.x *= 1 + 0.14 * shape.smile
            }
            var shade = shape.tone
            if x <= 2.5 && y < -3.25 && y > -5.38 {
                shade *= y > -4.28 ? 0.72 : 0.83
                if abs(y + 4.27) < 0.31 { shade *= 0.30 }
            }
            if x > 0.45 && x < 1.3 && y < -1.26 && y > -1.68 { shade = 0.20 }
            if y > 2 && y < 3.4 && x > 1.8 && x < 4.6 { shade = 0.58 }
            if person == .beard && (y < -6.6 + 0.85 * x || (y < -2.56 && y > -3.63 && x < 2.5)) {
                shade *= 0.32 + 0.09 * sin(11 * x)
            }
            vertices.append(Vertex(position: p, normal: .zero, reflectance: shade))
        }
        triangles = faces
        for f in faces {
            let a = vertices[f.x].position
            let n = simd_cross(vertices[f.y].position - a, vertices[f.z].position - a)
            vertices[f.x].normal += n
            vertices[f.y].normal += n
            vertices[f.z].normal += n
        }
        for i in vertices.indices { vertices[i].normal = simd_normalize(vertices[i].normal) }
        let border = [10, 338, 297, 332, 284, 251, 389, 356, 454, 323, 361, 288, 397, 365, 379,
                      378, 400, 377, 152, 148, 176, 149, 150, 136, 172, 58, 132, 93, 234, 127, 162, 21, 54, 103, 67, 109]
        let edge = border.map { vertices[$0] }
        grid(36, 8) { u, v in
            let source = edge[Int((u * 36).rounded()) % 36]
            let rear = Point3(0, 1, -9.2)
            let weight = sin(v * .pi / 2)
            var p = source.position
            p.x *= cos(v * .pi / 2)
            p.y += (1 - p.y) * v * v
            p.z += (rear.z - p.z) * weight
            let n = simd_normalize(p - Point3(0, 1, -1))
            let blended = source.normal + (n - source.normal) * min(1, 2.5 * weight)
            return Vertex(position: p, normal: blended, reflectance: source.reflectance * (1 - weight * 0.7))
        }
        for sign: Float in [-1, 1] {
            grid(18, 8) { u, v in
                let a = u * 2 * Float.pi
                let y = v * sin(a)
                let x = v * cos(a) * (1 + 0.32 * y)
                let rim = max(0, 1 - abs(v - 0.83) * 6)
                let fold = max(0, 1 - abs(v - 0.53) * 6)
                let z = 0.32 + 0.46 * rim + 0.28 * fold - 0.35 * v * v
                let p = Point3(sign * (7.46 + 0.66 * x + 0.41 * y + z), 0.3 + 2.17 * y, -1.25 - x + z)
                let n = simd_normalize(Point3(sign * (0.65 + x * 0.53), y * 0.48, 0.53 - x))
                return Vertex(position: p, normal: n, reflectance: shape.tone * (0.58 + 0.51 * rim + 0.25 * fold))
            }
        }
    }

    private static func sphere(_ u: Float, _ v: Float) -> Point3 {
        let angle = u * 2 * Float.pi
        let h = (v - 0.5) * Float.pi
        return Point3(sin(angle) * cos(h), sin(h), cos(angle) * cos(h))
    }

    private mutating func grid(_ width: Int, _ height: Int, vertex: (Float, Float) -> Vertex) {
        for row in 0...height {
            for col in 0...width {
                let index = vertices.count
                vertices.append(vertex(Float(col) / Float(width), Float(row) / Float(height)))
                if row > 0 && col > 0 {
                    triangles.append(SIMD3(index - width - 2, index - 1, index))
                    triangles.append(SIMD3(index, index - width - 1, index - width - 2))
                }
            }
        }
    }

    /// The face is cast once and its expression is drawn on it: brows, then the mouth along the lips' own edge.
    /// `weight` thickens both on a small portrait, where a true line would be thinner than a pixel.
    mutating func express(_ mood: PortraitMood, weight: Float) {
        let brow = [55, 65, 52, 53, 46, 70].map { vertices[$0].position }
        let full: Float = person == .beard || person == .crop ? 0.79 : person == .bob || person == .bun ? 0.45 : 0.6
        let cocked = mood.frown == 0 && (person == .wave || person == .beanie)
        let raise = Float(mood.brow), frown = Float(mood.frown)
        for sign: Float in [-1, 1] {
            grid(18, 2) { u, v in
                var p = Self.along(brow, u)
                p.x *= sign
                p.y += full * weight * (v - 0.42) * (1 - 0.8 * u * u) + 0.18 * sin(4 * u)
                p.y += 0.95 * raise - frown * 1.5 * (0.72 - u) + (cocked && sign > 0 ? 0.35 : 0)
                p.z += 0.45
                return Vertex(position: p, normal: .zero, reflectance: 0.08)
            }
        }

        let upper = [78, 191, 80, 81, 82, 13, 312, 311, 310, 415, 308].map { vertices[$0].position }
        let smile = Float(mood.smile), parted = Float(mood.parted)
        let round = parted > 0.5 && smile < 0.5
        let wide: Float = round ? 0.46 : 1 + 0.22 * smile
        let deep: Float = parted > 0.5 ? (round ? 1.55 : 1.75) : 0.24 * weight
        func lip(_ u: Float, _ v: Float, _ z: Float, _ shade: Float) -> Vertex {
            var p = Self.along(upper, u)
            let edge = abs(u - 0.5) * 2, bow = sqrt(max(0, 1 - edge * edge))
            p.x *= wide
            p.y += smile * 1.15 * edge * edge - 0.15 * smile
            p.y += parted > 0.5 ? (round ? 0.75 : 0.25) * bow - v * deep * bow : (0.5 - v) * deep
            p.z += z - 0.12 * edge
            return Vertex(position: p, normal: .zero, reflectance: shade)
        }
        let bearded = person == .beard
        grid(28, 5) { u, v in lip(u, v, 0.62, bearded && parted < 0.5 ? 0.9 : 0.04) }
        if parted > 0.5 && smile > 0.5 { grid(24, 2) { u, v in lip(0.1 + 0.8 * u, 0.06 + 0.38 * v, 0.70, 1) } }
    }

    private static func along(_ line: [Point3], _ u: Float) -> Point3 {
        let t = u * Float(line.count - 1)
        let i = min(line.count - 2, Int(t))
        return line[i] + (line[i + 1] - line[i]) * (t - Float(i))
    }

    mutating func eyes(_ mood: PortraitMood, blink: Float, weight: Float) {
        let upper = [133, 173, 157, 158, 159, 160, 161, 246, 33].map { vertices[$0].position }
        let lower = [133, 155, 154, 153, 145, 144, 163, 7, 33].map { vertices[$0].position }
        let shut = mood.shut || blink < 0.12
        let h = shut ? 0 : blink * Float(mood.lids) * (weight > 1 ? 1.45 : 1.18)
        let iris: Float = weight > 1 ? 0.74 : 0.64
        for sign: Float in [-1, 1] {
            grid(28, 12) { u, v in
                let a = Self.along(upper, u), b = Self.along(lower, u)
                let t = sin(.pi * u)
                var p = (a + b) * 0.5
                let dy = (a.y - b.y + t * 0.38) * (v - 0.5) * h
                p.y += dy + (v - 0.5) * 0.28 * weight + 0.13 * (1 - min(1, h)) * t
                // A happy eye is a closed arc; a blink is a level line.
                if mood.shut { p.y += 0.95 * t - 0.30 + (v - 0.5) * 0.16 }
                // The inner corner comes down with the brow.
                p.y -= Float(mood.frown) * 0.34 * (1 - u) * (v > 0.5 ? 1 : 0.4)
                p.z += 0.22 + 0.19 * t
                let dx = p.x + 3.18
                let r = sqrt(dx * dx + dy * dy)
                p.x *= sign
                var value: Float = 0.92
                if r < iris { value = mood.lids > 1 && r < iris * 0.78 && r > iris * 0.42 ? 0.55 : 0.04 }
                if abs(dx * sign + 0.16) < 0.12 && abs(dy - 0.17) < 0.12 { value = 1.25 }
                if v > 0.90 || v < 0.04 || shut { value = 0.05 }
                return Vertex(position: p, normal: .zero, reflectance: value)
            }
        }
    }

    private mutating func hair() {
        let style = person
        grid(68, 14) { u, v in
            let a = (u - 0.5) * 2 * Float.pi
            let front = cos(a)
            let temple = min(1, max(0, (1 - front) * 1.36))
            let side = max(0, min(1, (1 - front - 0.26) * 3.3))
            var base: Float = 7.25 - 5 * temple
            var height: Float = 8.8
            var width: Float = 8.15
            var ridge = sin(31 * a + 7 * v)
            var tone: Float = 0.33
            switch style {
            case .wave:
                base += (1.45 * sin(3 * a) - 0.7 * cos(5 * a)) * max(0, front)
                height += 0.87
                ridge = sin(31 * a - 16 * v)
            case .curls:
                base -= 1.06 + 0.50 * cos(16 * a)
                height += 1
                width += 0.86
                ridge = sin(19 * a + sin(v * 17)) * cos(27 * v + sin(6 * a))
            case .crop:
                height -= 0.47
                width += 0.14
                base -= 0.36
                tone = 0.39
            case .cap:
                base = 6.2 - 2 * temple
                width += 0.52
                tone = 0.51
                ridge = 0.14 * cos(8 * a)
            case .beanie:
                base = 5.9 - 1.45 * temple + 0.58 * sin(a)
                height += 1.1
                width += v < 0.2 ? 1.15 : 0.57
                tone = v < 0.2 ? 0.61 : 0.43
                ridge = sin(32 * a)
            case .bob:
                base = 5.9 - 12 * side + 0.2 * sin(7 * a)
                width += 0.82
                ridge = sin(28 * a + 1.8 * cos(v * 4))
            case .bun:
                base += 0.68
                ridge = cos(28 * a + 3 * v)
            case .beard:
                base += 1.1 * sin(5 * a)
                ridge = cos(25 * a - 8 * v)
            }
            base += 4 * min(0, front)
            let low = asin(min(1, max(-1, (base - 2.6) / height)))
            let latitude = low + (.pi / 2 - low) * v
            let n = Point3(sin(a) * cos(latitude), sin(latitude), front * cos(latitude))
            let bump = ridge * (style == .curls ? 0.67 : 0.11) * min(1, v * 7)
            var p = Point3(0, 2.6, -1.65) + n * Point3(width, height, width + 0.22)
            p += n * bump
            if style == .bob && p.y < 3 {
                p.x = sin(a) * width + 0.15 * ridge
                p.z = front * 8.9 - 0.1
            }
            if style == .wave { p.x -= 1.6 * v * v }
            if v == 0 {
                p.x *= 0.95
                p.z -= max(0, front) * 0.98
            } else if v < 0.08 {
                p.z += max(0, front) * 0.33
            }
            return Vertex(position: p, normal: n, reflectance: tone + ridge * 0.10)
        }
        if style == .cap {
            grid(26, 4) { u, v in
                let a = (u - 0.5) * 1.91
                let x = 8.35 * sin(a)
                let y = 6.4 - 1.15 * v - 0.71 * a * a
                let z = (7.2 + 4.75 * v) * cos(a) - 1.8
                return Vertex(position: Point3(x, y, z), normal: Point3(0, 1, 0.3), reflectance: v == 1 ? 0.16 : 0.62)
            }
        }
        if style == .bun {
            grid(30, 14) { u, v in
                let n = Self.sphere(u, v)
                let p = Point3(0, 10.25, -4.45) + n * Point3(3.9, 3.1, 3.6)
                return Vertex(position: p, normal: n, reflectance: 0.37 + 0.12 * sin(u * 91 + 4 * v))
            }
        }
    }
}

/// Interpolate the lit mesh into a small depth buffer. Nose, ears and hair then hide the
/// far side correctly, even at the ends of a drag. Each sample is one palette lookup.
private struct BustRaster {
    let size: Int
    let right, up, toward: Point3

    init(size: Int, yaw: Float, pitch: Float) {
        self.size = size
        right = Point3(cos(yaw), 0, sin(yaw))
        up = Point3(sin(yaw) * sin(pitch), cos(pitch), -cos(yaw) * sin(pitch))
        toward = simd_cross(right, up)
    }

    private func table(_ palette: [Color.Resolved]) -> [UInt32] {
        let colors = palette.map { Point3($0.red, $0.green, $0.blue) }
        let mid = colors[1] * 0.74 + colors[2] * 0.26
        return (0...255).map { index in
            let t = Float(index) / 255
            let tinted = colors[0] + t * (mid - colors[0])
            let rgb = tinted + max(0, (t - 0.63) / 0.37) * (colors[2] - tinted)
            let c = simd_clamp(rgb * 255, .zero, Point3(repeating: 255))
            return UInt32(c.x) | (UInt32(c.y) << 8) | (UInt32(c.z) << 16) | 0xff000000
        }
    }

    func draw(_ model: Bust, palette: [Color.Resolved], mood: PortraitMood, blink: Float) -> CGImage? {
        var geometry = model
        let weight: Float = size < 110 ? 1.5 : 1
        geometry.eyes(mood, blink: blink, weight: weight)
        geometry.express(mood, weight: weight)
        let light = -0.53 * right + 0.52 * up + 0.67 * toward
        let sheen = simd_normalize(light + toward)
        let scale = Float(size) / (model.person == .bun ? 24.7 : 23.5)
        let centre = Float(size) / 2
        let projected: [SIMD4<Float>] = geometry.vertices.map { vertex in
            let p = vertex.position - Point3(0, model.person == .bun ? 1.8 : 1.25, 0)
            let n = vertex.normal
            let key = max(0, simd_dot(n, light))
            let rim = 1 - abs(simd_dot(n, toward))
            let gloss = pow(max(0, simd_dot(n, sheen)), 19)
            let lighting = 0.21 + 0.68 * key + 0.25 * gloss + 0.30 * rim * rim
            let intensity = vertex.reflectance * (n == .zero ? 1 : lighting)
            return SIMD4(centre + scale * simd_dot(p, right), centre - scale * simd_dot(p, up),
                         simd_dot(p, toward), intensity * 255)
        }

        let colors = table(palette)
        var pixels = [UInt32](repeating: 0, count: size * size)
        var depth = [Float](repeating: -.infinity, count: pixels.count)
        for f in geometry.triangles {
            let a = projected[f.x], b = projected[f.y], c = projected[f.z]
            let u = b - a, v = c - a
            let area = u.x * v.y - v.x * u.y
            guard abs(area) > 0.0001 else { continue }
            let x0 = max(0, Int(ceil(min(a.x, b.x, c.x))))
            let x1 = min(size - 1, Int(max(a.x, b.x, c.x)))
            let y0 = max(0, Int(ceil(min(a.y, b.y, c.y))))
            let y1 = min(size - 1, Int(max(a.y, b.y, c.y)))
            guard x0 <= x1, y0 <= y1 else { continue }
            let dx = v.y / area, dy = -u.y / area
            for y in y0...y1 {
                let row = Float(y) - a.y
                var s = ((Float(x0) - a.x) * v.y - row * v.x) / area
                var t = (row * u.x - (Float(x0) - a.x) * u.y) / area
                for x in x0...x1 {
                    if s >= -0.0001 && t >= -0.0001 && s + t <= 1.0001 {
                        let i = y * size + x
                        let z = a.z + u.z * s + v.z * t
                        if z > depth[i] {
                            depth[i] = z
                            let level = Int(a.w + u.w * s + v.w * t)
                            pixels[i] = colors[min(255, max(0, level))]
                        }
                    }
                    s += dx
                    t += dy
                }
            }
        }
        let data = pixels.withUnsafeBytes { Data($0) }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
