import ForeloopCore
import SwiftUI

// The raw values are part of the on-disk profile format and the picker identifiers.
extension AgentProfile.Portrait.Shape {
    var subject: String {
        switch self {
        case .square: "Bear"
        case .circle: "Otter"
        case .triangle: "Fox"
        case .diamond: "Lynx"
        case .hexagon: "Owl"
        case .arch: "Hare"
        case .capsule: "Raven"
        case .star: "Ram"
        }
    }
}

extension AgentProfile.Portrait.Person {
    var subject: String {
        switch self {
        case .wave: "Swept hair"
        case .curls: "Curls"
        case .cap: "Brimmed cap"
        case .crop: "Short cut"
        case .bob: "Bob haircut"
        case .bun: "Top knot"
        case .beanie: "Knit cap"
        case .beard: "Beard"
        }
    }
}

struct PortraitHead: View, Animatable {
    let portrait: AgentProfile.Portrait
    let style: WorkspaceStyle
    var openness: CGFloat
    /// Where the eyes look, from one side to the other.
    var glance: CGFloat = 0
    /// Flat areas only, for a drawing that is cut into pixels afterwards.
    var blocky = false

    nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(openness, glance) }
        set { (openness, glance) = (newValue.first, newValue.second) }
    }

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            context.scaleBy(x: side / 100, y: side / 100)
            let paints = PortraitPaints(portrait, style)
            let drawing = HeadDrawing(context: context, ink: paints.ink, paper: paints.paper, coat: paints.coat,
                        shade: paints.shade, light: paints.light, hair: paints.hair, edge: paints.edge,
                        detail: side >= 44 && !blocky, blocky: blocky, mood: portrait.eyes.mood, openness: openness, glance: glance)
            if let person = portrait.person { drawing.draw(person) } else { drawing.draw(portrait.shape) }
        }
    }
}

/// The seven paints of a flat head. Hair is lighter than the ground on a dark layout, or it would sink into it.
struct PortraitPaints {
    let ink, paper, coat, shade, light, hair, edge: Color
    var all: [Color] { [ink, paper, coat, shade, light, hair] }

    init(_ portrait: AgentProfile.Portrait, _ style: WorkspaceStyle) {
        let pigment = portrait.pigment(style)
        ink = style.isDark ? style.collaborationInk : style.ink
        paper = style.isDark ? style.ink : style.elevated
        coat = pigment.portraitMix(with: ink, by: 0.17).portraitMix(with: paper, by: 0.12)
        shade = coat.portraitMix(with: ink, by: 0.58)
        light = coat.portraitMix(with: paper, by: 0.70)
        hair = style.isDark ? pigment.portraitMix(with: ink, by: 0.48) : ink.portraitMix(with: pigment, by: 0.14)
        edge = ink.portraitMix(with: paper, by: 0.52)
    }
}

extension Color {
    // The app also supports macOS 14, before Color.mix.
    func portraitMix(with other: Color, by fraction: Double) -> Color {
        let a = resolve(in: EnvironmentValues())
        let b = other.resolve(in: EnvironmentValues())
        func blend(_ x: Float, _ y: Float) -> Double { Double(x) + Double(y - x) * fraction }
        return Color(red: blend(a.red, b.red), green: blend(a.green, b.green), blue: blend(a.blue, b.blue))
    }
}

/// The drawings share a 100 pt artboard. Only the main outline gets a keyline.
/// Keep the distinguishing marks wide enough to survive a 1x, 30 pt roster.
private struct HeadDrawing {
    var context: GraphicsContext
    let ink: Color
    let paper: Color
    let coat: Color
    let shade: Color
    let light: Color
    let hair: Color
    let edge: Color
    let detail: Bool
    let blocky: Bool
    let mood: PortraitMood
    let openness: CGFloat
    let glance: CGFloat

    private var mirror: CGAffineTransform { CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 100, ty: 0) }

    private enum Line {
        case to(CGFloat, CGFloat)
        case q(CGFloat, CGFloat, CGFloat, CGFloat)
        case c(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)
    }

    private func path(_ x: CGFloat, _ y: CGFloat, _ parts: Line...) -> Path {
        Path { p in
            p.move(to: CGPoint(x: x, y: y))
            for part in parts {
                switch part {
                case let .to(x, y): p.addLine(to: CGPoint(x: x, y: y))
                case let .q(x1, y1, x, y):
                    p.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x1, y: y1))
                case let .c(x1, y1, x2, y2, x, y):
                    p.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
                }
            }
        }
    }

    private func oval(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
    }

    private func paint(_ p: Path, _ color: Color, pair: Bool = false, outline: Bool = false) {
        var shape = p
        if pair { shape.addPath(p, transform: mirror) }
        if outline {
            shape.closeSubpath()
            if !blocky { context.stroke(shape, with: .color(edge), style: StrokeStyle(lineWidth: detail ? 3.6 : 5, lineJoin: .round)) }
            context.stroke(shape, with: .color(ink), style: StrokeStyle(lineWidth: detail ? 2 : blocky ? 5 : 3, lineJoin: .round))
        }
        context.fill(shape, with: .color(color))
    }

    private func mark(_ line: Path, _ color: Color, _ width: CGFloat, pair: Bool = false) {
        var shape = line
        if pair { shape.addPath(line, transform: mirror) }
        context.stroke(shape, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    /// Both eyes, their lids and, where the face has room, their brows. `brow` is how far above the eye one sits.
    private func gaze(x: CGFloat, y: CGFloat, radius: CGFloat, brow: CGFloat? = nil, lid: Color? = nil) {
        let r = radius * (detail ? 1 : 1.12) * (mood.lids > 1 ? 1.2 : 1)
        let width = detail ? 2.8 : 4.4
        for side: CGFloat in [1, -1] {
            let cx = side > 0 ? x : 100 - x
            let centre = cx + glance * r * 0.5
            let h = max(0.09, openness)
            if mood.shut || h < 0.22 {
                let lift = mood.shut ? r * 1.9 : h * r * 1.6
                mark(path(cx - r * 1.25, y + r * 0.55, .q(cx, y + r * 0.2 - lift, cx + r * 1.25, y + r * 0.55)), ink, width * 1.15)
            } else {
                // The lid hides the top of the eye. Frowning brings its inner end down.
                let cut = y - r + 2 * r * max(0, 1 - mood.lids), slant = mood.frown * r * 0.5
                let outer = CGPoint(x: cx - side * (r + 4), y: cut - slant), inner = CGPoint(x: cx + side * (r + 4), y: cut + slant)
                var open = self
                if mood.lids < 1 {
                    open.context.clip(to: path(outer.x, outer.y, .to(inner.x, inner.y), .to(inner.x, y + r + 4), .to(outer.x, y + r + 4)))
                }
                let height = r * h
                open.paint(oval(cx, y, r + 1.5, height + 1.5), paper)
                open.paint(oval(centre, y, r * 0.94, height * 0.94), ink)
                if mood.lids > 1 {
                    open.paint(oval(centre, y, r * 0.66, height * 0.66), light)
                    open.paint(oval(centre, y, r * 0.40, height * 0.40), ink)
                }
                if detail || mood.lids > 1 {
                    open.paint(oval(centre - r * 0.28, y - height * 0.30, r * 0.22, r * 0.22 * h), paper)
                }
                if mood.lids < 1 {
                    let reach = side * 2.4
                    mark(path(outer.x + reach, outer.y + slant * 0.36, .to(inner.x - reach, inner.y - slant * 0.36)), ink, width)
                }
            }
            // A coloured brow is part of the animal and stays at rest. A drawn one appears with the expression.
            if let brow, mood.brow != 0 || (detail && lid != nil) {
                let b = y - r - brow - mood.brow * 2.6, drop = mood.frown * 5
                mark(path(cx - side * r * 1.35, b + 2 - drop * 0.35, .q(cx, b - 3 + drop * 0.35, cx + side * r * 1.15, b + drop)),
                     lid ?? ink, width * 1.2)
            }
        }
    }

    /// An animal's mouth, below its nose.
    private func lips(_ y: CGFloat, width w: CGFloat = 9) {
        if mood.parted > 0.5 && mood.smile > 0.5 {
            paint(path(50 - w, y, .q(50, y + 4, 50 + w, y), .q(50, y + 15, 50 - w, y)), ink)
            if detail { paint(path(50 - w * 0.45, y + 6, .q(50, y + 3.6, 50 + w * 0.45, y + 6), .q(50, y + 10.5, 50 - w * 0.45, y + 6)), light) }
        } else if mood.parted > 0.5 {
            paint(oval(50, y + 4, detail ? 3.2 : 4, detail ? 3.7 : 4.6), ink)
        } else if mood.frown > 0 {
            mark(path(50 - w * 0.8, y + 3, .to(50 + w * 0.8, y + 3)), ink, detail ? 2.2 : 3.4)
        } else {
            mark(path(50, y, .to(50, y + 1), .q(46, y + 5, 50 - w * 0.9, y + 2)), ink, detail ? 2.1 : 3.2, pair: true)
        }
    }

    private func muzzle(_ y: CGFloat, width w: CGFloat) {
        paint(oval(50, y + 4, w, w * 0.77), light)
        paint(path(41, y, .c(40, y - 6, 60, y - 6, 59, y), .q(50, y + 12, 41, y)), ink)
        mark(path(50, y + 4, .to(50, y + 8)), ink, 2.1)
        lips(y + 8, width: w * 0.46)
        if detail { mark(path(45, y - 2, .q(47, y - 3, 50, y - 2.5)), paper.portraitMix(with: ink, by: 0.45), 1.4) }
    }

    func draw(_ shape: AgentProfile.Portrait.Shape) {
        switch shape {
        case .square: bear()
        case .circle: otter()
        case .triangle: fox()
        case .diamond: lynx()
        case .hexagon: owl()
        case .arch: hare()
        case .capsule: raven()
        case .star: ram()
        }
    }

    private func bear() {
        paint(oval(20, 26, 15, 15), coat, pair: true, outline: true)
        paint(oval(20, 26, 9, 9), shade, pair: true)
        paint(path(50, 16, .c(78, 16, 89, 32, 91, 54), .c(95, 84, 78, 91, 50, 91),
                   .c(22, 91, 5, 84, 9, 54), .c(11, 32, 22, 16, 50, 16)), shade, outline: true)
        paint(path(50, 16, .c(74, 16, 87, 31, 87, 59), .c(86, 84, 14, 84, 13, 59),
                   .c(13, 31, 26, 16, 50, 16)), coat)
        paint(oval(31, 51, 12, 14), shade, pair: true)
        gaze(x: 32, y: 51, radius: 6.5, brow: 9, lid: light)
        muzzle(65, width: 22)
    }

    private func otter() {
        paint(oval(12, 47, 9, 11), shade, pair: true, outline: true)
        paint(oval(50, 53, 41, 39), coat, outline: true)
        paint(path(9, 50, .q(15, 65, 32, 55), .q(50, 42, 68, 55), .q(85, 65, 91, 50),
                   .c(92, 105, 8, 105, 9, 50)), light)
        paint(path(16, 37, .q(24, 14, 57, 18), .q(28, 20, 16, 37)), light)
        gaze(x: 29, y: 45, radius: 6, brow: 5)
        muzzle(60, width: 19)
        mark(path(30, 64, .q(16, 62, 5, 65)), ink, 2.5, pair: true)
        mark(path(31, 70, .q(18, 71, 10, 77)), ink, 2.5, pair: true)
        if detail {
            paint(oval(35, 61, 1.5, 1.5), shade, pair: true)
            paint(oval(37, 67, 1.5, 1.5), shade, pair: true)
        }
    }

    private func fox() {
        paint(path(6, 8, .q(20, 9, 36, 26), .q(50, 21, 64, 26), .q(80, 9, 94, 8),
                   .q(95, 28, 86, 45), .to(96, 61), .q(72, 66, 56, 90), .q(50, 96, 44, 90),
                   .q(28, 66, 4, 61), .to(14, 45), .q(5, 28, 6, 8)), coat, outline: true)
        paint(path(11, 15, .q(24, 22, 29, 31), .to(17, 43)), shade, pair: true)
        paint(path(5, 61, .q(18, 51, 36, 61), .to(50, 76), .to(64, 61), .q(82, 51, 95, 61),
                   .q(72, 66, 56, 90), .q(50, 95, 44, 90), .q(28, 66, 5, 61)), paper)
        paint(path(21, 40, .q(34, 40, 43, 57), .to(46, 73), .q(35, 54, 21, 40)), shade, pair: true)
        paint(path(50, 29, .to(55, 49), .to(50, 74), .to(45, 49)), light)
        gaze(x: 31, y: 50, radius: 5.7, brow: 5)
        paint(path(40, 77, .q(50, 70, 60, 77), .q(50, 94, 40, 77)), ink)
    }

    private func lynx() {
        paint(path(13, 5, .to(34, 25), .q(50, 20, 66, 25), .to(87, 5), .to(84, 39),
                   .to(96, 53), .to(88, 53), .to(96, 66), .to(69, 82), .q(50, 99, 31, 82),
                   .to(4, 66), .to(12, 53), .to(4, 53), .to(16, 39)), coat, outline: true)
        paint(path(13, 5, .to(34, 26), .to(17, 38)), ink, pair: true)
        paint(path(18, 18, .to(29, 28), .to(20, 34)), light, pair: true)
        paint(path(34, 25, .to(48, 44), .to(44, 23)), shade, pair: true)
        paint(path(11, 58, .to(32, 64), .to(25, 68), .to(44, 71), .to(36, 84)), paper, pair: true)
        paint(path(18, 42, .q(31, 39, 43, 51), .to(42, 63), .to(23, 56)), shade, pair: true)
        gaze(x: 32, y: 52, radius: 6, brow: 5)
        muzzle(69, width: 17)
        if detail { mark(path(34, 73, .to(12, 77)), ink, 1.4, pair: true) }
    }

    private func owl() {
        paint(path(6, 13, .to(36, 22), .q(50, 18, 64, 22), .to(94, 13), .to(91, 41),
                   .c(102, 79, 64, 89, 50, 94), .c(36, 89, -2, 79, 9, 41)), shade, outline: true)
        paint(path(10, 20, .q(29, 25, 50, 39), .q(71, 25, 90, 20), .to(84, 49), .to(50, 87), .to(16, 49)), coat)
        paint(oval(30, 52, 21, 21), light, pair: true)
        paint(oval(30, 52, 15, 15), shade, pair: true)
        paint(path(10, 24, .q(38, 28, 50, 44), .to(44, 47)), ink, pair: true)
        gaze(x: 31, y: 52, radius: 10)
        paint(path(43, 63, .q(50, 56, 57, 63), .to(50, 78)), ink)
        paint(path(45, 63, .to(50, 61), .to(50, 73)), coat)
        if detail { mark(path(32, 78, .to(36, 81), .to(40, 78)), light, 2, pair: true) }
    }

    private func hare() {
        paint(path(26, 47, .c(0, -12, 39, -12, 44, 39), .q(50, 37, 56, 39),
                   .c(62, -12, 101, -12, 74, 47), .c(97, 76, 80, 94, 50, 94),
                   .c(20, 94, 3, 76, 26, 47)), coat, outline: true)
        paint(path(31, 44, .c(16, 6, 27, -6, 39, 40)), shade, pair: true)
        paint(path(44, 39, .q(50, 38, 56, 39), .to(53, 66), .to(47, 66)), light)
        paint(oval(38, 78, 17, 13), light, pair: true)
        gaze(x: 32, y: 62, radius: 6, brow: 5)
        paint(path(43, 71, .q(50, 68, 57, 71), .q(50, 84, 43, 71)), ink)
        lips(80, width: 8)
        if detail { mark(path(33, 77, .to(13, 73)), shade, 1.6, pair: true) }
    }

    private func raven() {
        paint(path(14, 70, .q(3, 39, 30, 24), .to(20, 16), .to(40, 19), .to(33, 8),
                   .q(92, 13, 85, 64), .to(90, 75), .to(75, 72), .to(74, 82), .to(50, 94),
                   .to(21, 79), .to(23, 69)), shade, outline: true)
        paint(path(12, 51, .q(30, 24, 51, 29), .to(44, 19), .q(74, 22, 83, 49),
                   .q(62, 36, 50, 52), .q(30, 36, 12, 51)), coat)
        paint(path(15, 53, .q(30, 35, 46, 54), .q(29, 69, 15, 53)), light, pair: true)
        gaze(x: 31, y: 52, radius: 6.5)
        paint(path(35, 61, .q(50, 43, 65, 61), .q(56, 84, 50, 94), .q(44, 84, 35, 61)), ink)
        paint(path(37, 62, .q(50, 47, 63, 62), .to(50, 84)), light)
        paint(path(50, 55, .q(57, 55, 63, 62), .to(50, 84)), coat)
    }

    private func ram() {
        paint(path(22, 34, .q(50, 2, 78, 34), .q(91, 67, 69, 73), .q(66, 95, 50, 95),
                   .q(34, 95, 31, 73), .q(9, 67, 22, 34)), coat, outline: true)
        paint(oval(24, 41, 21, 26), shade, pair: true, outline: true)
        mark(path(36, 24, .c(7, 3, -5, 67, 23, 59), .q(36, 52, 24, 42)), light, 8, pair: true)
        paint(path(23, 43, .c(11, 28, 31, 14, 37, 23), .q(50, 8, 63, 23), .c(69, 14, 89, 28, 77, 43),
                   .q(64, 55, 50, 41), .q(36, 55, 23, 43)), light)
        paint(path(40, 48, .to(44, 72), .to(31, 68)), shade, pair: true)
        gaze(x: 36, y: 56, radius: 5.3, brow: 4)
        muzzle(75, width: 15)
        if detail { mark(path(41, 31, .q(50, 22, 57, 31)), coat, 2.8) }
    }
}

private extension HeadDrawing {
    typealias Person = AgentProfile.Portrait.Person

    func draw(_ person: Person) {
        // Shape, value and hairline carry the likeness even without a custom tint.
        let long = person == .wave || person == .beard || person == .bun
        let soft = person == .curls || person == .beanie || person == .bob
        let face = long ? 30.0 : soft ? 35.0 : 33.0
        let skin = switch person {
        case .wave, .beanie, .bun: light
        case .crop, .curls: coat
        default: coat.portraitMix(with: light, by: 0.45)
        }
        let jaw: Path = if soft {
            path(50, 20, .c(95, 20, 100, 94, 50, 94), .c(0, 94, 5, 20, 50, 20))
        } else if long {
            path(50, 16, .c(78, 16, 85, 33, 77, 67), .q(70, 94, 50, 96),
                 .q(30, 94, 23, 67), .c(15, 33, 22, 16, 50, 16))
        } else {
            path(50, 18, .q(84, 16, 82, 53), .q(81, 82, 70, 89), .q(50, 101, 30, 89),
                 .q(19, 82, 18, 53), .q(16, 16, 50, 18))
        }
        switch person {
        case .bob:
            paint(path(7, 82, .c(14, 60, -4, 8, 50, 8), .c(104, 8, 86, 60, 93, 82),
                       .q(50, 95, 7, 82)), hair, outline: true)
        case .curls, .beanie:
            paint(oval(50, 44, 42, 36), hair, outline: true)
            paint(oval(16, 57, 12, 14), hair, pair: true, outline: true)
            paint(oval(21, 71, 12, 12), shade, pair: true, outline: true)
        case .bun:
            paint(oval(50, 15, 14, 12), hair, outline: true)
            mark(path(41, 14, .q(46, 6, 56, 9)), coat, 2.6)
            paint(oval(50, 49, 36, 32), shade, outline: true)
        default: break
        }

        paint(oval(50 - face, 59, 8, 10), skin, pair: true, outline: true)
        if detail { paint(oval(50 - face - 2, 59, 3, 5), shade, pair: true) }
        paint(jaw, skin, outline: true)
        if detail {
            context.fill(jaw, with: .radialGradient(Gradient(colors: [paper.opacity(Light.soft), .clear, ink.opacity(Light.low)]),
                                                     center: CGPoint(x: 39, y: 43), startRadius: 4, endRadius: 49))
            paint(oval(31, 67, 7, 3.5), shade.opacity(Light.low), pair: true)
        }
        crown(person)
        let eyeY: CGFloat = soft ? 57 : 55
        let x: CGFloat = soft ? 33 : 35
        let glasses = person == .crop || person == .bob
        let browY = eyeY - (glasses ? 17 : 12) - mood.brow * 4
        let drop = mood.frown * 6
        // One brow sits higher on an open, curious face. It comes down level when the person concentrates.
        let cocked: CGFloat = mood.frown == 0 && (person == .wave || person == .beanie || person == .curls) ? 3 : 0
        for side: CGFloat in [1, -1] {
            func at(_ u: CGFloat) -> CGFloat { side > 0 ? u : 100 - u }
            let b = browY - (side > 0 ? cocked : 0)
            mark(path(at(x - 8), b + 2 - drop * 0.4, .q(at(x - 1), b - 4 + drop * 0.5, at(x + 6.5), b - 1 + drop)),
                 ink, person == .bun ? 3 : detail ? 4 : 4.8)
        }
        gaze(x: x, y: eyeY, radius: soft ? 6.2 : 5.5)
        if glasses {
            let lens = person == .crop ? oval(x, eyeY, 12, 12)
                : path(19, 49, .q(28, 47, 45, 53), .c(44, 71, 21, 71, 19, 49))
            mark(lens, ink, 3.3, pair: true)
            mark(path(x + 11, eyeY, .q(50, eyeY - 4, 89 - x, eyeY)), ink, 3)
        }
        // The planes of the nose have to read without extra strokes at 24 pt.
        paint(path(50, eyeY - 1, .to(44, 67), .q(48, 71, 55, 67)), skin.portraitMix(with: ink, by: 0.36))
        if detail { mark(path(51, 60, .to(53, 65)), skin.portraitMix(with: paper, by: 0.55), 2) }
        if person == .beard {
            paint(path(21, 53, .q(29, 76, 40, 72), .q(50, 68, 60, 72), .q(71, 76, 79, 53),
                       .q(80, 97, 50, 96), .q(20, 97, 21, 53)), hair)
        }
        if person == .crop { paint(path(34, 76, .q(49, 63, 66, 76), .q(48, 79, 34, 76)), hair) }
        mouth(on: person == .beard ? hair : skin, y: person == .crop ? 80 : 77)
        if person == .bob || person == .bun { paint(oval(50 - face - 1, 71, 3.3, 3.3), paper, pair: true, outline: true) }
    }

    private func mouth(on ground: Color, y: CGFloat) {
        let width = detail ? 3 : 4.2
        let line = ground == hair ? paper : ink
        if mood.parted > 0.5 && mood.smile > 0.5 {
            paint(path(35, y - 4, .q(50, y + 1, 65, y - 4), .q(50, y + 20, 35, y - 4)), ink)
            paint(path(38.5, y - 1.6, .q(50, y + 2, 61.5, y - 1.6), .q(50, y + 8, 38.5, y - 1.6)), paper)
        } else if mood.parted > 0.5 {
            paint(oval(50, y + 1, 5, 5.6), ink)
            if detail { paint(oval(50, y + 3.6, 3, 2), ground.portraitMix(with: paper, by: 0.2)) }
        } else if mood.frown > 0 {
            mark(path(41, y + 1, .to(59, y)), line, width)
        } else {
            mark(path(40, y - 1, .q(50, y + 6, 60, y - 2)), line, width)
        }
    }

    func crown(_ person: Person) {
        switch person {
        case .wave:
            paint(path(20, 54, .q(6, 17, 29, 17), .c(34, -1, 80, 4, 79, 23),
                       .q(91, 32, 79, 53), .q(73, 34, 65, 25), .q(49, 35, 26, 30)), hair, outline: true)
            paint(path(24, 26, .q(32, 6, 66, 13), .q(48, 13, 24, 26)), coat)
            mark(path(35, 24, .q(46, 20, 56, 20)), shade, 3)
        case .curls:
            for (x, y, r) in [(18.0, 36.0, 14.0), (26, 23, 13), (43, 18, 14), (62, 19, 14), (79, 31, 15)] {
                paint(oval(x, y, r, r), hair, outline: true)
                mark(path(x - 8, y - 3, .q(x - 5, y - 11, x + 4, y - 8)), coat, 3)
            }
            paint(oval(54, 30, 11, 10), hair)
        case .cap:
            paint(path(14, 38, .q(19, 6, 54, 7), .q(84, 9, 86, 38)), shade, outline: true)
            paint(path(32, 32, .q(38, 7, 55, 8), .q(71, 12, 72, 32)), coat)
            paint(path(13, 34, .q(55, 27, 93, 34), .q(97, 40, 80, 42), .q(53, 35, 13, 38)), ink, outline: true)
        case .crop:
            paint(path(18, 55, .q(4, 8, 34, 10), .q(52, 6, 70, 10), .q(94, 11, 82, 55),
                       .to(73, 31), .q(50, 34, 27, 31)), hair, outline: true)
            mark(path(24, 18, .q(38, 13, 71, 17)), coat, 3.5)
        case .bob:
            paint(path(16, 64, .q(5, 8, 50, 8), .q(94, 8, 84, 64), .to(75, 38),
                       .to(47, 38), .to(44, 28), .to(43, 38), .to(24, 38)), hair)
            mark(path(22, 30, .q(32, 12, 61, 16)), coat, 3)
        case .bun:
            paint(path(16, 55, .q(5, 17, 53, 18), .q(91, 18, 84, 58),
                       .q(73, 36, 55, 27), .q(40, 40, 25, 33)), hair)
            mark(path(25, 32, .q(42, 32, 52, 24)), shade, 4)
        case .beanie:
            paint(path(10, 38, .q(10, 5, 52, 5), .q(85, 5, 90, 38)), coat, outline: true)
            paint(path(10, 28, .q(55, 19, 91, 29), .to(90, 41), .q(50, 32, 9, 41)), shade, outline: true)
            if detail {
                for x in stride(from: 16, through: 85, by: 6) {
                    let top = 28 + pow(CGFloat(x) - 50, 2) / 370
                    mark(path(CGFloat(x), top, .to(CGFloat(x) - 1, top + 5)), coat, 2.2)
                }
            }
        case .beard:
            paint(path(20, 56, .q(10, 31, 23, 20), .q(43, -5, 84, 17), .q(79, 20, 77, 22),
                       .q(88, 34, 79, 55), .to(71, 31), .q(55, 36, 32, 29)), hair, outline: true)
            paint(path(28, 27, .q(42, 5, 71, 16), .q(52, 15, 28, 27)), coat)
        }
    }
}
