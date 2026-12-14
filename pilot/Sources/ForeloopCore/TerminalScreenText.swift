import Foundation

/// The visible screen as VoiceOver reads it: one line per screen row, the way a text view gives one line per
/// visual line, so VoiceOver's lines, its cursor and the terminal's cursor all match what is on screen.
/// Offsets are UTF-16, as NSRange counts them.
public struct TerminalScreenText: Equatable, Sendable {
    /// The rows joined by newlines. Blanks at the end of a row and blank rows below the cursor are left out.
    public let text: String
    /// Where the terminal's cursor is, as a text offset, so VoiceOver reads from where typing goes.
    public let insertionPoint: Int
    /// The row the cursor is on, which is also its line.
    public let insertionLine: Int
    private let rows: [Row]

    fileprivate struct Row: Equatable, Sendable {
        let start: Int
        let length: Int
        /// The UTF-16 offset of each character in the row, and the screen column it starts at.
        let offsets: [Int]
        let columns: [Int]
        let width: Int
    }

    /// `rows` are the screen's rows from the top, as the engine reads them; `cursor` is the cursor's row and
    /// column, or nil when it is not known, which puts the insertion point at the end.
    public init(rows: [String], cursor: (row: Int, column: Int)?) {
        var kept = rows.map { $0.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) }
        let lastText = kept.lastIndex { !$0.isEmpty } ?? -1
        let cursorRow = cursor.map { min(max(0, $0.row), max(0, kept.count - 1)) }
        kept = Array(kept.prefix(max(lastText, cursorRow ?? -1) + 1))

        var built: [Row] = []
        var start = 0
        for line in kept {
            var offsets: [Int] = []
            var columns: [Int] = []
            var offset = 0
            var column = 0
            for character in line {
                offsets.append(offset)
                columns.append(column)
                offset += character.utf16.count
                column += Self.cellWidth(of: character)
            }
            built.append(Row(start: start, length: offset, offsets: offsets, columns: columns, width: column))
            start += offset + 1
        }
        self.rows = built
        self.text = kept.joined(separator: "\n")

        if let cursor, let cursorRow, cursorRow < built.count {
            insertionLine = cursorRow
            insertionPoint = built[cursorRow].start + built[cursorRow].offset(atColumn: cursor.column)
        } else {
            insertionLine = max(0, built.count - 1)
            insertionPoint = (text as NSString).length
        }
    }

    public var length: Int { (text as NSString).length }
    public var lineCount: Int { max(1, rows.count) }

    /// The line holding `index`. An index at the very end belongs to the last line.
    public func line(for index: Int) -> Int {
        guard !rows.isEmpty else { return 0 }
        let index = min(max(0, index), length)
        return rows.lastIndex { $0.start <= index } ?? 0
    }

    /// A line's text, without its newline.
    public func range(forLine line: Int) -> NSRange {
        guard rows.indices.contains(line) else { return NSRange(location: line < 0 ? 0 : length, length: 0) }
        return NSRange(location: rows[line].start, length: rows[line].length)
    }

    public func string(for range: NSRange) -> String? {
        guard range.location >= 0, range.length >= 0, NSMaxRange(range) <= length else { return nil }
        return (text as NSString).substring(with: range)
    }

    /// The screen cells a range covers, as a row and the columns from its first character to the end of its
    /// last, one row per line it touches. An empty range covers the one cell where it starts.
    public func cells(for range: NSRange) -> [(row: Int, columns: Range<Int>)] {
        guard !rows.isEmpty, range.location >= 0 else { return [] }
        let first = line(for: range.location)
        let end = min(NSMaxRange(range), length)
        let last = range.length == 0 ? first : line(for: max(range.location, end - 1))
        return (first...last).map { index in
            let row = rows[index]
            let from = index == first ? row.column(atOffset: range.location - row.start) : 0
            let to = range.length == 0 ? from + 1 : index == last ? row.column(atOffset: end - row.start) : row.width
            return (index, from..<max(to, from + 1))
        }
    }

    /// The text offset at a screen cell: the character that cell shows, or the end of the row past its text.
    public func index(atRow row: Int, column: Int) -> Int {
        guard !rows.isEmpty else { return 0 }
        let index = min(max(0, row), rows.count - 1)
        return rows[index].start + rows[index].offset(atColumn: column)
    }

    /// Two cells for wide characters: East Asian wide and full-width letters, and emoji shown as pictures.
    static func cellWidth(of character: Character) -> Int {
        guard let scalar = character.unicodeScalars.first else { return 1 }
        if scalar.properties.isEmojiPresentation || character.unicodeScalars.contains(where: { $0.value == 0xFE0F }) {
            return 2
        }
        switch scalar.value {
        case 0x1100...0x115F, 0x2E80...0x303E, 0x3041...0x33FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xA000...0xA4CF,
             0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE4F, 0xFF00...0xFF60, 0xFFE0...0xFFE6,
             0x20000...0x3FFFD:
            return 2
        default:
            return 1
        }
    }
}

fileprivate extension TerminalScreenText.Row {
    /// The offset of the character a column falls in, or the row's end past its last character.
    func offset(atColumn column: Int) -> Int {
        guard let index = columns.lastIndex(where: { $0 <= column }) else { return 0 }
        let characterEnd = index + 1 < offsets.count ? offsets[index + 1] : length
        let characterWidth = (index + 1 < columns.count ? columns[index + 1] : width) - columns[index]
        return column < columns[index] + characterWidth ? offsets[index] : characterEnd
    }

    func column(atOffset offset: Int) -> Int {
        guard offset < length, let index = offsets.lastIndex(where: { $0 <= offset }) else { return width }
        return columns[index]
    }
}
