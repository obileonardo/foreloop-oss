import Foundation

/// Selected terminal text is untrusted. Keep line breaks in the preview and mark
/// every line as a quotation. Discard terminal escapes and bidi overrides.
public struct TerminalQuote: Equatable, Sendable {
    public static let limit = 32_768
    public let text: String

    public init?(_ selected: String) {
        guard selected.utf8.count <= Self.limit else { return nil }
        let value = Self.clean(selected)
        guard !value.isEmpty else { return nil }
        text = value
    }

    public func message(reply: String, singleLine: Bool = false) -> String? {
        let answer = Self.clean(reply)
        guard !answer.isEmpty else { return nil }
        if singleLine {
            let words = text.replacingOccurrences(of: "\n", with: " ↵ ")
            return "“" + words + "”  " + answer.replacingOccurrences(of: "\n", with: " ↵ ")
        }
        let block = text.components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n")
        return block + "\n\n" + answer
    }

    private static func clean(_ string: String) -> String {
        var result = ""
        for scalar in string.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars {
            switch scalar.value {
            case 9: result += "    "
            case 10, 13, 0x2028, 0x2029: result += "\n"
            case 0..<32, 127...159, 0x202A...0x202E, 0x2066...0x2069: continue
            default: result.unicodeScalars.append(scalar)
            }
        }
        if result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "" }
        return result.trimmingCharacters(in: .newlines)
    }
}
