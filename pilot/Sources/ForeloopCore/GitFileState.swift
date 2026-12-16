/// What Git says about one file, as a word. Git's own two letters stay in the tooltip.
public enum GitFileState: String, Equatable, Sendable {
    case new = "New"
    case changed = "Changed"
    case deleted = "Deleted"
    case conflict = "Conflict"

    /// Reads a code from `git status --porcelain=v1`, with or without its spaces.
    public init(code: String) {
        let letters = Set(code.filter { !$0.isWhitespace })
        if letters.contains("U") || code == "AA" || code == "DD" { self = .conflict }
        else if letters.contains("D") { self = .deleted }
        else if letters.contains("?") || letters.contains("A") { self = .new }
        else { self = .changed }
    }

    public var needsCare: Bool { self == .deleted || self == .conflict }
}
