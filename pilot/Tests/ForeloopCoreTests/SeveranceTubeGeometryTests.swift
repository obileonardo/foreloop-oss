import CoreGraphics
import Testing
@testable import ForeloopCore

@Test func tubeStaysInsideItsBoundsWithContinuousTangentsAtEveryJoin() {
    for (width, height): (CGFloat, CGFloat) in [(260, 145), (680, 920), (1024, 620), (1440, 840), (2310, 1240), (5120, 920)] {
        let bounds = CGRect(x: 2, y: 3, width: width, height: height)
        let path = SeveranceTubeGeometry.outline(in: bounds)
        #expect(path.boundingBoxOfPath == bounds)
        var points = [CGPoint]()
        path.applyWithBlock { entry in
            let part = entry.pointee
            switch part.type {
            case .moveToPoint: points.append(part.points[0])
            case .addCurveToPoint: points += [part.points[0], part.points[1], part.points[2]]
            case .closeSubpath: break
            default: Issue.record("Unexpected straight segment around the CRT perimeter")
            }
        }
        #expect(points.first == points.last)
        points.removeLast()
        for i in stride(from: 0, to: points.count, by: 3) {
            let before = points[(i + points.count - 1) % points.count]
            let p = points[i]
            let after = points[i + 1]
            let dx = p.x - before.x, dy = p.y - before.y
            let ex = after.x - p.x, ey = after.y - p.y
            #expect(abs(dx * ey - dy * ex) < 1e-6)
            #expect(dx * ex + dy * ey > 0)
        }
    }
}
