import ForeloopCore
import Testing

@Test func fiveSpacesFillEveryLayout() {
    for available in [840.0, 1216.0, 2297.0] {
        for gap in [-1.0, 0.0, 2.0, 10.0] {
            let row = SpaceKeyWidths(available: available, count: 5, minimum: 139, gap: gap)
            #expect(!row.scrolls)
            #expect(abs(row.cell * 5 + 4 * gap - available) < 0.0001)
        }
    }
}

@Test func spaceBarFitsAtBoundaryAndScrollsBelowIt() {
    for count in 1...64 {
        for gap in [-1.0, 0.0, 2.0, 10.0] {
            let exact = Double(count) * 140 + Double(count - 1) * gap
            let fit = SpaceKeyWidths(available: exact, count: count, minimum: 140, gap: gap)
            #expect(fit.cell == 140 && !fit.scrolls)
            let tight = SpaceKeyWidths(available: exact - 1, count: count, minimum: 140, gap: gap)
            #expect(tight.cell >= 140 && tight.scrolls)
            if count > 1 {
                let width = tight.cell * Double(count - 1) + gap * Double(count - 2)
                #expect(abs(width - (exact - 1)) < 0.0001)
            }
        }
    }
}

@Test func emptyAndSingleSpaceRowsStayFinite() {
    let empty = SpaceKeyWidths(available: 0, count: 0, minimum: 124)
    #expect(empty.cell == 124)
    let shell = SpaceKeyWidths(available: 721, count: 1, minimum: 124)
    #expect(shell.cell == 721 && !shell.scrolls)
}
