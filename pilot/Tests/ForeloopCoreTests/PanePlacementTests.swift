import Foundation
import Testing
@testable import ForeloopCore

@Test func panePlacementScalesIndependentlyAndPrefersTheNearestEdge() {
    let box = CGRect(x: 30, y: 50, width: 500, height: 160)
    #expect(PanePlacement.at(CGPoint(x: 280, y: 130), in: box) == .swap)
    #expect(PanePlacement.at(CGPoint(x: 32, y: 130), in: box) == .left)
    #expect(PanePlacement.at(CGPoint(x: 529, y: 130), in: box) == .right)
    #expect(PanePlacement.at(CGPoint(x: 100, y: 51), in: box) == .above)
    #expect(PanePlacement.at(CGPoint(x: 110, y: 207), in: box) == .below)
    #expect(PanePlacement.at(CGPoint(x: 29, y: 80), in: box) == nil)
    #expect(PanePlacement.at(.zero, in: .zero) == nil)
}

@Test func paneDirectoryUsesOnlyTheDistinctSuffix() {
    let paths = ["/work/one/ui/Sources", "/work/two/ui/Sources", "/work/Tests", "/work/Tests", "/"]
    #expect(PaneDirectory.label(paths[0], among: paths) == "one/ui/Sources")
    #expect(PaneDirectory.label(paths[1], among: paths) == "two/ui/Sources")
    #expect(PaneDirectory.label(paths[2], among: paths) == "Tests")
    #expect(PaneDirectory.label("/", among: paths) == "/")
    #expect(PaneDirectory.label("/work/Tests/", among: paths) == "Tests")
    #expect(PaneDirectory.label("/a/app/ui/Sources", among: ["/b/app/ui/Sources"]) == "Sources")
}
