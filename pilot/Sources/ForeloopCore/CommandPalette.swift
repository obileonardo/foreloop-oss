import Foundation

/// One row of the command palette (#66, D-052): a Space, a layout, a Look, a Project or a command.
public struct PaletteItem: Identifiable, Equatable, Sendable {
    /// What a row is. The order is the palette's group order when nothing is typed, Spaces first (D-052).
    public enum Kind: Int, CaseIterable, Comparable, Sendable {
        case space, layout, look, project, command

        /// The group's heading.
        public var group: String {
            switch self {
            case .space: "Spaces"
            case .layout: "Layouts"
            case .look: "Looks"
            case .project: "Projects"
            case .command: "Commands"
            }
        }

        /// What Return does to a row of this kind: the footer's button and VoiceOver's hint.
        public var verb: String {
            switch self {
            case .space: "Switch Space"
            case .layout: "Use Layout"
            case .look: "Use Look"
            case .project: "Open Project"
            case .command: "Run"
            }
        }

        /// The row's kind in a word, for VoiceOver.
        public var noun: String {
            switch self {
            case .space: "Space"
            case .layout: "layout"
            case .look: "Look"
            case .project: "project"
            case .command: "command"
            }
        }

        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    package struct PaneLocation: Equatable, Sendable {
        package let tab: Int
        package let pane: Int

        package init(tab: Int, pane: Int) {
            self.tab = tab
            self.pane = pane
        }
    }

    package var paneLocation: PaneLocation?
    public let id: String
    public let kind: Kind
    public let title: String
    /// A quiet second reading beside the title: a Space's state, a project's folder, a setting's state.
    public var detail: String
    /// Other words the row answers to. They rank below the title's own words.
    public var keywords: [String]
    /// The row's shortcut as the menus show it, or empty.
    public var shortcut: String
    /// The Space, layout, theme, Look, Project or mode in use now.
    public var isCurrent: Bool

    public init(id: String, kind: Kind, title: String, detail: String = "", keywords: [String] = [],
                shortcut: String = "", isCurrent: Bool = false) {
        self.id = id
        self.kind = kind
        self.title = title
        self.detail = detail
        self.keywords = keywords
        self.shortcut = shortcut
        self.isCurrent = isCurrent
    }
}

/// Finds the palette's rows for what was typed (#66). Every word typed must match the title or a keyword, with case,
/// accents and width ignored. A word ranks by where it lands: the whole title, the title's start, the start of one of
/// its words, its initials, anywhere inside it, then its letters in order. The best match comes first, so Return runs
/// it. Nothing typed lists every row in group order, Spaces first (D-052).
public enum PaletteSearch {
    public static func results(_ items: [PaletteItem], query: String) -> [PaletteItem] {
        let words = words(in: query)
        let indexed = Array(items.enumerated())
        guard !words.isEmpty else {
            return indexed.sorted { ($0.element.kind, $0.offset) < ($1.element.kind, $1.offset) }.map(\.element)
        }
        let phrase = words.joined(separator: " ")
        return indexed
            .compactMap { offset, item in score(item, words: words, phrase: phrase).map { (offset, item, $0) } }
            .sorted { a, b in
                if a.2 != b.2 { return a.2 > b.2 }
                if a.1.kind != b.1.kind { return a.1.kind < b.1.kind }
                return a.0 < b.0
            }
            .map(\.1)
    }

    /// Consecutive rows of one kind, in order: the headed groups shown when nothing is typed.
    public static func sections(_ items: [PaletteItem]) -> [(kind: PaletteItem.Kind, items: [PaletteItem])] {
        var sections: [(kind: PaletteItem.Kind, items: [PaletteItem])] = []
        for item in items {
            if sections.last?.kind == item.kind { sections[sections.count - 1].items.append(item) }
            else { sections.append((item.kind, [item])) }
        }
        return sections
    }

    /// The row selected when the results change: the current Space while nothing is typed, so Return keeps you
    /// where you are and an arrow moves to its neighbour; otherwise the best match.
    public static func initialSelection(in results: [PaletteItem], query: String) -> PaletteItem.ID? {
        if words(in: query).isEmpty, let current = results.first(where: { $0.kind == .space && $0.isCurrent }) {
            return current.id
        }
        return results.first?.id
    }

    /// The row `delta` rows from `id`, held at the ends. A selection no longer in the results starts from the top.
    public static func move(from id: PaletteItem.ID?, by delta: Int, in results: [PaletteItem]) -> PaletteItem.ID? {
        guard !results.isEmpty else { return nil }
        let current = results.firstIndex { $0.id == id } ?? 0
        return results[min(max(current + delta, 0), results.count - 1)].id
    }

    /// The row's score for `query`, or nil when some word of it matches neither the title nor a keyword.
    public static func score(_ item: PaletteItem, query: String) -> Int? {
        let words = words(in: query)
        guard !words.isEmpty else { return 0 }
        return score(item, words: words, phrase: words.joined(separator: " "))
    }

    /// How much a keyword's match ranks below the same match in the title.
    static let keywordPenalty = 300
    /// Words typed in the title's own order and from its start, "split r" for Split Right.
    static let phraseBonus = 300

    private static func score(_ item: PaletteItem, words: [String], phrase: String) -> Int? {
        // A number after a label belongs to that label. "Tab 2 Pane 1" must not
        // pick "Tab 1 Pane 2", even if its folder happens to contain both numbers.
        if let location = item.paneLocation {
            for (label, value) in zip(words, words.dropFirst()) {
                guard let number = Int(value) else { continue }
                if label == "tab", number != location.tab { return nil }
                if label == "pane", number != location.pane { return nil }
            }
        }
        let title = fold(item.title)
        let keywords = item.keywords.map(fold)
        var total = 0
        for word in words {
            var best = match(word, in: title)
            for keyword in keywords {
                if let found = match(word, in: keyword) { best = max(best ?? .min, found - keywordPenalty) }
            }
            guard let best else { return nil }
            total += best
        }
        if words.count > 1, title.hasPrefix(phrase) { total += phraseBonus }
        return total
    }

    /// How well one typed word matches `text`, both folded; nil when it doesn't.
    static func match(_ word: String, in text: String) -> Int? {
        guard !word.isEmpty, !text.isEmpty else { return nil }
        // Among equal matches, the shorter text ranks first.
        let slack = max(min(text.count - word.count, 50), 0)
        if text == word { return 1000 }
        if text.hasPrefix(word) { return 900 - slack }
        let parts = text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        if let index = parts.firstIndex(where: { $0.hasPrefix(word) }) { return 700 - 10 * min(index, 10) - slack }
        if word.count > 1 {
            let initials = String(parts.compactMap(\.first))
            if initials.hasPrefix(word) { return 650 - slack }
            if initials.contains(word) { return 600 - slack }
        }
        if let range = text.range(of: word) {
            return 500 - min(text.distance(from: text.startIndex, to: range.lowerBound), 100) - slack / 2
        }
        return subsequence(Array(word), in: Array(text))
    }

    /// The word's letters found in order in `text`: higher for letters that start a word or follow each other,
    /// lower for gaps.
    private static func subsequence(_ word: [Character], in text: [Character]) -> Int? {
        var score = 200
        var start = 0
        var previous = -2
        for character in word {
            guard let found = text[start...].firstIndex(of: character) else { return nil }
            if found == previous + 1 { score += 10 }
            if found == 0 || !(text[found - 1].isLetter || text[found - 1].isNumber) { score += 15 }
            score -= min(found - start, 10)
            previous = found
            start = found + 1
        }
        return max(score, 1)
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
            .replacingOccurrences(of: "…", with: "")
    }

    static func words(in query: String) -> [String] {
        fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
    }
}
