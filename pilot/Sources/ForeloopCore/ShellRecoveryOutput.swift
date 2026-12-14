import Foundation

/// Read-only context from completed commands. Never a source of terminal input.
package struct ShellRecoveryOutput: Sendable {
    package private(set) var text: [UUID: String] = [:]
    private static let paneLimit = 8_192
    private static let fileLimit = 1_048_576

    package init() {}

    package mutating func append(_ cards: [CommandOutputCard], to pane: UUID) {
        for card in cards where !card.interactive && !card.truncated {
            guard !SafetyGuards.isExcludedPath(card.directory),
                  card.command.first?.isWhitespace == false,
                  card.command.range(of: #"(?i)(?:\.env\b|\.pem\b|\.key\b|\.netrc\b|id_rsa|id_ed25519|\b(?:env|printenv|keychain|security)\b|credentials\.json|auth\.json)"#,
                                     options: .regularExpression) == nil else { continue }
            // Shell arguments can carry private input even when the result is safe.
            let output = Self.scrub(card.output)
            guard !output.isEmpty else { continue }
            let excerpt = output + "\n[Exit \(card.status)]"
            let combined = (text[pane].map { $0 + "\n\n" } ?? "") + excerpt
            let bytes = combined.utf8.suffix(Self.paneLimit)
            let start = bytes.firstIndex { $0 & 0xC0 != 0x80 } ?? bytes.endIndex
            text[pane] = String(decoding: bytes[start...], as: UTF8.self)
        }
    }

    private static func scrub(_ input: String) -> String {
        let plain = CommandOutputParser.plainText(input)
        // Discard whole credential-bearing lines including shell and JSON assignments.
        let assignments = #"(?im)^.*(?:(?:token|password|passwd|secret|api[-_]?key|authorization|cookie|credential)[\w-]*['"]?\s*[:=]|--(?:token|password|secret|api-key)\s|https?://[^/\s]+@).*$"#
        return plain.replacingOccurrences(of: assignments, with: "[REDACTED]", options: .regularExpression)
            .replacingOccurrences(of: #"(?<![\w-])[A-Za-z0-9_+/=-]{32,}(?![\w-])"#,
                                  with: "[REDACTED]", options: .regularExpression)
    }

    package mutating func restrict(to ids: Set<UUID>) {
        text = text.filter { ids.contains($0.key) }
    }

    package func save(to file: URL) throws {
        if text.isEmpty { try RecoveryFile.clear(file); return }
        try RecoveryFile.write(JSONEncoder().encode(text), to: file, limit: Self.fileLimit)
    }

    package static func read(from file: URL, panes: Set<UUID>) throws -> Self {
        var result = Self()
        guard let bytes = try RecoveryFile.read(file, limit: fileLimit) else { return result }
        let decoded = try JSONDecoder().decode([UUID: String].self, from: bytes)
        for (id, value) in decoded where panes.contains(id) && value.utf8.count <= paneLimit {
            result.text[id] = scrub(value)
        }
        return result
    }
}
