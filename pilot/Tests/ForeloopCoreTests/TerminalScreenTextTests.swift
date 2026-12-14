import Foundation
import Testing
@testable import ForeloopCore

private let shell = ["Last login: Sun Dec  7 09:12 on ttys001", "elvis@mac ~ % ls", "Desktop  Projects", "elvis@mac ~ % ", "", ""]

@Test func eachScreenRowIsOneLineAndBlankRowsBelowTheCursorAreDropped() {
    let screen = TerminalScreenText(rows: shell, cursor: (row: 3, column: 14))
    #expect(screen.text == "Last login: Sun Dec  7 09:12 on ttys001\nelvis@mac ~ % ls\nDesktop  Projects\nelvis@mac ~ %")
    #expect(screen.lineCount == 4)
    #expect(screen.string(for: screen.range(forLine: 2)) == "Desktop  Projects")
    #expect(screen.line(for: screen.range(forLine: 1).location) == 1)
    #expect(screen.line(for: screen.length) == 3)
}

@Test func theInsertionPointIsTheTerminalCursorNotTheEndOfTheText() {
    // An agent's input box sits above its status lines: VoiceOver must start from the box, not the last line.
    let rows = ["╭────────────╮", "│ > fix the│", "╰────────────╯", "  ? for shortcuts"]
    let screen = TerminalScreenText(rows: rows, cursor: (row: 1, column: 4))
    #expect(screen.insertionLine == 1)
    #expect(screen.insertionPoint == screen.range(forLine: 1).location + 4)
    #expect(screen.insertionPoint != screen.length)
}

@Test func aCursorPastTheRowsTextSitsAtTheRowsEnd() {
    let screen = TerminalScreenText(rows: shell, cursor: (row: 3, column: 14))
    #expect(screen.insertionPoint == NSMaxRange(screen.range(forLine: 3)))
}

@Test func aCursorOnABlankRowKeepsThatRow() {
    let screen = TerminalScreenText(rows: ["$ clear", "", "", ""], cursor: (row: 2, column: 0))
    #expect(screen.lineCount == 3)
    #expect(screen.insertionLine == 2)
    #expect(screen.insertionPoint == screen.length)
}

@Test func withoutACursorTheInsertionPointIsTheEnd() {
    let screen = TerminalScreenText(rows: shell, cursor: nil)
    #expect(screen.insertionPoint == screen.length)
    #expect(screen.insertionLine == 3)
}

@Test func anEmptyScreenAnswersEveryQuestionSafely() {
    let screen = TerminalScreenText(rows: ["", ""], cursor: nil)
    #expect(screen.text.isEmpty)
    #expect(screen.length == 0)
    #expect(screen.lineCount == 1)
    #expect(screen.line(for: 5) == 0)
    #expect(screen.range(forLine: 0) == NSRange(location: 0, length: 0))
    #expect(screen.string(for: NSRange(location: 0, length: 1)) == nil)
    #expect(screen.cells(for: NSRange(location: 0, length: 0)).isEmpty)
}

@Test func rangesOutsideTheTextAreRefused() {
    let screen = TerminalScreenText(rows: shell, cursor: nil)
    #expect(screen.string(for: NSRange(location: screen.length, length: 1)) == nil)
    #expect(screen.string(for: NSRange(location: -1, length: 1)) == nil)
    #expect(screen.range(forLine: 99) == NSRange(location: screen.length, length: 0))
}

@Test func wideCharactersTakeTwoColumns() {
    // "日本" fills columns 0 to 3, so the cursor at column 4 is after it, and the emoji's cells start at 5.
    let screen = TerminalScreenText(rows: ["日本 🙂x"], cursor: (row: 0, column: 4))
    #expect(screen.insertionPoint == 2)
    #expect(screen.cells(for: NSRange(location: 3, length: 2)).first?.columns == 5..<7)
    #expect(screen.cells(for: NSRange(location: 5, length: 1)).first?.columns == 7..<8)
    #expect(screen.index(atRow: 0, column: 1) == 0)
    #expect(screen.index(atRow: 0, column: 6) == 3)
}

@Test func aRangeAcrossRowsCoversEachRowItTouches() {
    let screen = TerminalScreenText(rows: shell, cursor: nil)
    let line1 = screen.range(forLine: 1)
    let line2 = screen.range(forLine: 2)
    let cells = screen.cells(for: NSRange(location: line1.location + 10, length: NSMaxRange(line2) - line1.location - 10))
    #expect(cells.count == 2)
    #expect(cells[0].row == 1 && cells[0].columns == 10..<16)
    #expect(cells[1].row == 2 && cells[1].columns == 0..<17)
}

@Test func anEmptyRangeCoversOneCell() {
    let screen = TerminalScreenText(rows: shell, cursor: nil)
    let cells = screen.cells(for: NSRange(location: screen.range(forLine: 1).location + 3, length: 0))
    #expect(cells.count == 1)
    #expect(cells[0].row == 1 && cells[0].columns == 3..<4)
}

@Test func aCellPastARowsTextMapsToTheRowsEnd() {
    let screen = TerminalScreenText(rows: shell, cursor: nil)
    #expect(screen.index(atRow: 2, column: 40) == NSMaxRange(screen.range(forLine: 2)))
    #expect(screen.index(atRow: 9, column: 0) == screen.range(forLine: 3).location)
}
