import Foundation

public struct CommandOutputCard: Identifiable, Sendable {
    public let id = UUID()
    public let command: String
    public let directory: String
    public let output: String
    public let status: Int
    public let truncated: Bool
    public let interactive: Bool

    public var text: String {
        var parts = ["$ " + command]
        if !output.isEmpty { parts.append(output) }
        if interactive { parts.append("[Interactive terminal output omitted]") }
        if truncated { parts.append("[Output clipped]") }
        parts.append("[Exit " + String(status) + "]")
        return parts.joined(separator: "\n")
    }
}

/// Shell markers surround the output of one foreground command, independently of viewport and scrolling.
public struct CommandOutputParser: Sendable {
    private let prefix: Data
    private let limit: Int
    private let end = Data([27, 92])
    private var pending = Data()
    private var active: ShellHistoryEntry?
    private var output = Data()
    private var clipped = false

    public init(nonce: String, limit: Int = 32_768) {
        prefix = Data(("\u{1B}_FLCARD;" + nonce + ";").utf8)
        self.limit = max(1, limit)
    }

    public mutating func accept(_ bytes: Data) -> [CommandOutputCard] {
        var cards: [CommandOutputCard] = []
        pending.append(bytes)
        while let mark = pending.range(of: prefix) {
            appendOutput(pending[..<mark.lowerBound])
            pending = Data(pending[mark.lowerBound...])
            guard let stop = pending.range(of: end, in: prefix.count..<pending.endIndex) else {
                if pending.count > 24_576 { reset(); pending = Data() }
                return cards
            }
            let header = String(decoding: pending[prefix.count..<stop.lowerBound], as: UTF8.self)
            pending = Data(pending[stop.upperBound...])
            if header.hasPrefix("B;") {
                reset()
                if let data = Data(base64Encoded: String(header.dropFirst(2))),
                   let split = data.firstIndex(of: 0),
                   let directory = String(data: data[..<split], encoding: .utf8),
                   let command = String(data: data[data.index(after: split)...], encoding: .utf8),
                   !SafetyGuards.isExcludedPath(command),
                   !command.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) && $0 != "\n" && $0 != "\t" }) {
                    active = ShellHistory.entry(command: command, project: directory, directory: directory)
                }
            } else if header.hasPrefix("D;"), let active, let code = Int(header.dropFirst(2)), (0...255).contains(code) {
                let raw = String(decoding: output, as: UTF8.self)
                let interactive = raw.range(of: #"\x1b\[\?(?:1049|1047|47)h"#, options: .regularExpression) != nil
                cards.append(.init(command: active.command, directory: active.directory,
                                   output: interactive ? "" : Self.plainText(raw), status: code,
                                   truncated: clipped, interactive: interactive))
                reset()
            }
        }
        let tail = min(prefix.count - 1, pending.count)
        let split = pending.endIndex - tail
        appendOutput(pending[..<split])
        pending = Data(pending[split...])
        return cards
    }

    private mutating func appendOutput(_ bytes: Data.SubSequence) {
        guard active != nil, !bytes.isEmpty else { return }
        let room = max(0, limit - output.count)
        output.append(contentsOf: bytes.prefix(room))
        if bytes.count > room { clipped = true }
    }

    private mutating func reset() {
        active = nil
        output.removeAll(keepingCapacity: true)
        clipped = false
    }

    public static func plainText(_ text: String) -> String {
        // Remove terminal control strings, including embedded OSC hyperlinks and clipboard payloads.
        let withoutPromptSpacer = text.replacingOccurrences(of: #"\x1b\[1m\x1b\[7m[%#](?:\x1b\[[0-9;]*m)+ *\r ?\r$"#,
                                                             with: "", options: .regularExpression)
        let stripped = withoutPromptSpacer.replacingOccurrences(of: #"\x1b(?:\][^\x07\x1b]*(?:\x07|\x1b\\|\z)|[_P^X][\s\S]*?(?:\x1b\\|\z)|\[[0-?]*[ -/]*[@-~]|[ -/]*[@-~])"#,
                                                 with: "", options: .regularExpression)
        let lines = stripped.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n").map { $0.components(separatedBy: "\r").last ?? "" }
        let cleaned = lines.joined(separator: "\n").replacingOccurrences(of: #"[\x00-\x08\x0B-\x1F\x7F-\x9F]"#,
                                                                        with: "", options: .regularExpression)
        // A bounded excerpt can end before a PEM key's closing line.
        let protected = cleaned.replacingOccurrences(of: #"(?s)-----BEGIN [^-\r\n]*PRIVATE KEY-----.*?(?:-----END [^-\r\n]*PRIVATE KEY-----|\z)"#,
                                                      with: "[REDACTED_PRIVATE_KEY]", options: .regularExpression)
        return SafetyGuards.redactSecrets(in: protected.trimmingCharacters(in: .newlines))
    }
}
