import CoreGraphics
import ForeloopCore
import Testing

@Test func choicesShareTheirRowFairly() {
    #expect(SharedWidths.fair(wanted: [], room: 100).isEmpty)
    #expect(SharedWidths.fair(wanted: [20, 30], room: 100) == [50, 50])
    // "Underline" needs more than a third; "Block" and "Bar" have it to spare.
    let cursor = SharedWidths.fair(wanted: [60, 40, 92], room: 240)
    #expect(cursor == [76, 56, 108])
    #expect(cursor.reduce(0, +) == 240)
    #expect(SharedWidths.fair(wanted: [100, 300], room: 200) == [50, 150])
}
