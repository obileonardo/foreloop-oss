import CoreGraphics
import Foundation

/// One analytic outline for the clip, bezel, contact shadow and light on the CRT.
package enum SeveranceTubeGeometry {
    package static func outline(in rect: CGRect) -> CGPath {
        guard rect.width > 4, rect.height > 4 else { return CGPath(rect: rect, transform: nil) }
        let short = min(rect.width, rect.height)
        let bowX = min(14, max(5, short * 0.015), short * 0.06)
        let bowY = min(13, max(5, short * 0.014), short * 0.06)
        let radius = min(56, max(28, short * 0.062), short * 0.24)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        for turn in 0..<4 {
            let horizontal = turn.isMultiple(of: 2)
            let w = (horizontal ? rect.width : rect.height) / 2
            let h = (horizontal ? rect.height : rect.width) / 2
            let dx = horizontal ? bowX : bowY
            let dy = horizontal ? bowY : bowX
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                switch turn {
                case 0: CGPoint(x: rect.midX + x, y: rect.midY + y)
                case 1: CGPoint(x: rect.midX - y, y: rect.midY + x)
                case 2: CGPoint(x: rect.midX - x, y: rect.midY - y)
                default: CGPoint(x: rect.midX + y, y: rect.midY - x)
                }
            }

            // Each half-edge bows as (3t² - t³) / 2, horizontal at its
            // midpoint and easing to zero curvature as the corner takes over.
            let x = w - dx - radius
            let y = h - dy - radius
            let top = point(x, -h + dy)
            let side = point(w - dx, -y)
            path.addCurve(to: top, control1: point(x / 3, -h), control2: point(2 * x / 3, -h + dy / 2))

            // Intersect the two edge tangents. Draw the two halves of a
            // softened corner in that basis. Their outer controls are collinear
            // with the edges, and their shared controls mirror across the join.
            let slope = 1.5 * dy / x
            let inverseSlope = 1.5 * dx / y
            let run = radius * (1 - inverseSlope) / (1 - slope * inverseSlope)
            let tip = point(x + run, -h + dy + run * slope)
            func towardTip(_ p: CGPoint, _ t: CGFloat) -> CGPoint {
                CGPoint(x: p.x + (tip.x - p.x) * t, y: p.y + (tip.y - p.y) * t)
            }
            let a = towardTip(top, 0.48)
            let b = towardTip(side, 0.48)
            let join = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            path.addCurve(to: join, control1: towardTip(top, 0.19), control2: a)
            path.addCurve(to: side, control1: b, control2: towardTip(side, 0.19))
            path.addCurve(to: point(w, 0), control1: point(w - dx / 2, -2 * y / 3), control2: point(w, -y / 3))
        }
        path.closeSubpath()
        return path
    }
}
