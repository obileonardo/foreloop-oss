import ForeloopCore
import Testing

@Test func roadsterWheelWrapsThroughBothEndsByOneSlot() {
    for count in 2...64 {
        for turn in -3...3 {
            let start = turn * count
            #expect(PilotWheelMotion.index(start - 1, count: count) == count - 1)
            #expect(PilotWheelMotion.index(start + count, count: count) == 0)
            if count > 2 {
                #expect(PilotWheelMotion.nearest(count - 1, from: start, count: count) == start - 1)
                #expect(PilotWheelMotion.nearest(0, from: start - 1, count: count) == start)
            }
        }
    }
    #expect(PilotWheelMotion.nearest(0, from: 0, count: 1) == 0)
}

@Test func roadsterWheelRetargetsWithoutJumpingOrOvershoot() {
    let forward = PilotWheelMotion(start: -1, destination: 1, began: 1)
    let current = forward.position(at: 1.09)
    let reverse = PilotWheelMotion(start: current, destination: -1, began: 1.09)
    #expect(abs(reverse.position(at: 1.09) - current) < 0.0001)
    #expect(reverse.position(at: 1.23) < current && reverse.position(at: 1.23) > -1)
    #expect(reverse.position(at: 2) == -1)
    #expect(forward.position(at: 0) == -1 && forward.position(at: 2) == 1)
}
