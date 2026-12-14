import Foundation

/// Work Method puts recent proof first. SessionSummary appends at the end.
enum ProjectStatusExcerpt {
    static func make(_ text: String, budget: Int) -> String? {
        guard budget >= 4_096 else { return nil }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        var sections: [String] = []
        var included = IndexSet()
        let available = budget - 256

        func include(_ range: Range<Int>, upTo limit: Int) {
            var remaining = limit
            var block = [Substring]()
            for index in range {
                if included.contains(index) { break }
                remaining -= lines[index].utf8.count + 1
                if remaining < 0 { break }
                block.append(lines[index])
                included.insert(index)
            }
            let content = block.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !content.isEmpty { sections.append(content) }
        }

        let headings = lines.indices.filter { lines[$0].hasPrefix("## ") }
        let first = headings.first ?? lines.count
        include(0..<first, upTo: available / 10)
        for heading in ["## Resume here", "## Waiting on you"] {
            if let start = headings.first(where: {
                lines[$0].trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(heading) == .orderedSame
            }) {
                let end = headings.first { $0 > start } ?? lines.count
                include(start..<end, upTo: available / 6)
            }
        }
        if let last = headings.last(where: { lines[$0].contains(" session · ") }) {
            let end = lines[last...].firstIndex { $0.hasPrefix("<!-- foreloop-session-") } ?? lines.count
            include(last..<end, upTo: available / 3)
        } else if !headings.contains(where: { lines[$0].lowercased().hasPrefix("## proof") }) {
            // Work Method's long proof log ends with the oldest evidence.
            var start = lines.count
            var remaining = available / 3
            while start > 0, remaining > lines[start - 1].utf8.count {
                remaining -= lines[start - 1].utf8.count + 1
                start -= 1
            }
            include(start..<lines.count, upTo: available / 3)
        }
        if let start = headings.first(where: { !included.contains($0) && !lines[$0].contains(" session · ") }) {
            let end = headings.first { $0 > start } ?? lines.count
            include(start..<end, upTo: available / 5)
        }
        guard !sections.isEmpty else { return nil }
        return "[Selected sections from a longer status file]\n" + sections.joined(separator: "\n\n[…]\n\n")
    }
}
