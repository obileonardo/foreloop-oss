import Foundation

/// What a paste delivers: everything on the pasteboard, item by item in order (#86). The terminal engine's own
/// reading pastes a pasteboard's files and drops its text, and an image used to go to the agent alone, so a dictation
/// app that pastes its words with screenshots lost one or the other.
public enum PastePlan {
    /// One pasteboard item, reduced to what a paste can use. An item's types are one thing in several forms; separate
    /// items are separate things.
    public struct Item: Equatable, Sendable {
        /// Its plain text.
        public var text: String?
        /// Its files: one from a modern writer, several from the older file-list type.
        public var files: [URL]
        /// A link that is not a file.
        public var link: URL?
        /// The type of its image data, when it has some.
        public var imageType: String?
        /// Whether it also offers formatted text (RTF, HTML, a web archive), as an app copying a styled selection does.
        public var hasFormattedText: Bool

        public init(text: String? = nil, files: [URL] = [], link: URL? = nil, imageType: String? = nil,
                    hasFormattedText: Bool = false) {
            self.text = text
            self.files = files
            self.link = link
            self.imageType = imageType
            self.hasFormattedText = hasFormattedText
        }
    }

    public enum Part: Equatable, Sendable {
        case text(String)
        /// Pastes as its shell-escaped path, which Claude Code and Codex attach when it names an image.
        case file(URL)
        /// Image data with no file: the index of its item, and the data's type.
        case image(item: Int, type: String)
    }

    /// The parts of a paste of `items`, in their order:
    /// - An item's files paste as paths. Its text pastes too, before them, unless it only names files on this
    ///   pasteboard: a file copied in Finder carries its name as text, and pasting that as well would type the name.
    ///   Image data beside a file is its icon or preview, and is left out.
    /// - Image data with no file is a picture of its own. Text in the same item pastes first, and the picture after
    ///   it, unless the item also has formatted text: then the picture is a rendering of that text.
    /// - A link pastes as itself, unless the text is only that link written out, as the engine does.
    /// - Text that only names files on this pasteboard is left out wherever it sits.
    public static func parts(for items: [Item]) -> [Part] {
        let files = items.flatMap(\.files)
        var parts: [Part] = []
        for (index, item) in items.enumerated() {
            let text = item.text.flatMap { $0.isEmpty || (!files.isEmpty && names($0, only: files)) ? nil : $0 }
            if !item.files.isEmpty {
                if let text { parts.append(.text(text)) }
                parts += item.files.map(Part.file)
            } else if let type = item.imageType {
                if let text { parts.append(.text(text)) }
                if text == nil || !item.hasFormattedText { parts.append(.image(item: index, type: type)) }
            } else if let link = item.link, item.text.map({ !isReading(of: $0, link) }) ?? true {
                parts.append(.text(link.absoluteString))
            } else if let text {
                parts.append(.text(text))
            }
        }
        return parts
    }

    /// Whether the agent should read the image from the clipboard itself, with Control-V, as it does in any terminal:
    /// the paste is one picture and nothing else. With anything beside it, the picture pastes as a staged file's path
    /// instead, so it keeps its place and the agent never reads a clipboard that has changed since.
    public static func isSingleImage(_ parts: [Part]) -> Bool {
        guard parts.count == 1, case .image = parts[0] else { return false }
        return true
    }

    /// The pastes that send `pieces` in order, each its own paste so an agent sees a path alone and attaches it, with
    /// a space pasted between two pieces unless one of them already has whitespace there.
    public static func pastes(_ pieces: [String]) -> [String] {
        var result: [String] = []
        for piece in pieces where !piece.isEmpty {
            if let last = result.last, last.last?.isWhitespace == false, piece.first?.isWhitespace == false {
                result.append(" ")
            }
            result.append(piece)
        }
        return result
    }

    /// Whether every line of `text` is the name, path or address of one of `files`.
    static func names(_ text: String, only files: [URL]) -> Bool {
        var references: Set<String> = []
        for file in files {
            references.insert(file.lastPathComponent)
            references.insert(file.deletingPathExtension().lastPathComponent)
            references.insert(file.path)
            references.insert(DropStaging.shellEscaped(file.path))
            references.insert(file.absoluteString)
        }
        let lines = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return !lines.isEmpty && lines.allSatisfy(references.contains)
    }

    /// Whether `link` spells nothing but `text`, once each is percent-decoded (the engine's rule).
    static func isReading(of text: String, _ link: URL) -> Bool {
        func decoded(_ value: String) -> String {
            (value.removingPercentEncoding ?? value).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return decoded(link.absoluteString) == decoded(text)
    }
}

/// What Confirm Paste says (D-050). It asks only about a paste that would run by itself: lines for a program that has
/// not turned on bracketed paste, or text holding the marker that ends a bracketed paste.
public enum PasteWarning {
    public static let endOfPasteMarker = "\u{1B}[201~"

    /// The question, in plain words, for pasting `text` into `place`. A line runs when its line break lands; text after
    /// the last break waits for Return, so only the lines ending in a break are counted.
    public static func message(for text: String, in place: String) -> String {
        let sudo = SafetyGuards.requiresPrivilegePasteApproval(text) ? " It includes sudo." : ""
        if text.contains(endOfPasteMarker) {
            return "This paste holds a hidden marker that ends a paste, so what comes after it would run as soon as it lands in \(place).\(sudo) Paste it?"
        }
        let (breaks, endsWithBreak) = lineBreaks(text)
        switch (breaks, endsWithBreak) {
        case (0, _): return "This paste would run as soon as it lands in \(place).\(sudo) Paste it?"
        case (1, true): return "This line would run as soon as it lands in \(place).\(sudo) Paste it?"
        case (1, false): return "The first line of this paste would run as soon as it lands in \(place).\(sudo) Paste it?"
        case (_, true): return "These \(breaks) lines would run as soon as they land in \(place).\(sudo) Paste them?"
        default: return "\(breaks) lines of this paste would run as soon as they land in \(place).\(sudo) Paste it?"
        }
    }

    /// The paste's line in Approvals.
    public static func approvalTitle(for text: String) -> String {
        lineBreaks(text).count > 1 ? "Paste lines that would run" : "Paste a line that would run"
    }

    /// How many line breaks `text` has (a carriage return and line feed together count once), and whether it ends in one.
    static func lineBreaks(_ text: String) -> (count: Int, endsWithBreak: Bool) {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        return (lines.count - 1, lines.count > 1 && lines.last?.isEmpty == true)
    }
}
