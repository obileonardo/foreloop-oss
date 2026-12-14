import Foundation
import Testing
@testable import ForeloopCore

@Test func theSelectedLidShutsWhileItsAgentWorks() {
    #expect(SeveranceLidState.of(selected: true, working: false, attention: nil) == .open)
    #expect(SeveranceLidState.of(selected: true, working: true, attention: nil) == .shut)
}

@Test func aLidOutOfSightFlapsOnlyWhenItsSpaceNeedsThePerson() {
    #expect(SeveranceLidState.of(selected: false, working: false, attention: .approval) == .flapping(2))
    #expect(SeveranceLidState.of(selected: false, working: true, attention: .question) == .flapping(1))
    #expect(SeveranceLidState.of(selected: false, working: false, attention: .finished) == .hidden)
    #expect(SeveranceLidState.of(selected: false, working: true, attention: nil) == .hidden)
    #expect(SeveranceLidState.flapping(2).flaps == 2 && SeveranceLidState.open.flaps == 0)
}

@Test func theLidMotionKeepsTheStudiesTimings() {
    // A sent prompt's motion ends within 300 ms, as a prompt is sent tens of times a day.
    #expect(SeveranceLidTiming.fall + SeveranceLidTiming.shut <= 0.3 + 1e-9)
    // With the 600 ms hold (D-060, #105): one flap is 0.18 + 0.60 + 0.20 = 0.98 s, two flaps + 0.12 s gap = 2.08 s.
    #expect(abs(SeveranceLidTiming.hold - 0.60) < 1e-9)
    #expect(abs(SeveranceLidTiming.busy(2) - 2.08) < 1e-9)
    #expect(abs(SeveranceLidTiming.busy(1) - 0.98) < 1e-9)
    #expect(SeveranceLidTiming.busy(2) < SeveranceLidTiming.period)
}

@Test func lidsMeetBothHingesAtAnyTiltAndDisappearOutsideTheBar() throws {
    for width: CGFloat in [128, 187.5, 437, 850] {
        for degrees in [-1.15, -0.5, 0, 0.5, 1.15] {
            let angle = degrees * .pi / 180
            let left = CGPoint(x: 4, y: 12)
            let right = CGPoint(x: left.x + width * cos(angle), y: left.y + width * sin(angle))
            let edge = try #require(SeveranceLidPlacement(corners: [left, right], visibleWidth: width + 8))
            #expect(edge.origin == left)
            #expect(abs(edge.width - width) < 1e-6)
            #expect(abs(edge.origin.x + cos(edge.angle) * edge.width - right.x) < 1e-6)
            #expect(abs(edge.origin.y + sin(edge.angle) * edge.width - right.y) < 1e-6)
            #expect(SeveranceLidPlacement(corners: [left, right], visibleWidth: width) == nil)
        }
    }
    #expect(SeveranceLidPlacement(corners: [CGPoint(x: -3, y: 1), CGPoint(x: 160, y: 0)], visibleWidth: 200) == nil)
}

@Test func lidLeavesRoomForAdjacentOpenDoorDuringIntake() {
    let resting = SeveranceLidBlade(open: 1, riser: 0)
    #expect(abs(resting.dx + 4.5) < 1e-6)
    #expect(abs(resting.dy - 17.4) < 1e-6)
    let freeWidth = 10 + 2 * SeveranceLidBlade.hingeInset - 2 * SeveranceLidBlade.stroke
    for phase in 0...20 {
        let intake = SeveranceLidBlade(open: 1, riser: Double(phase) / 20)
        // At their closest the shorter tip sits against the taller blade.
        let clearance = freeWidth + resting.dx + intake.dx * resting.dy / intake.dy
        #expect(clearance >= 2)
    }
}
