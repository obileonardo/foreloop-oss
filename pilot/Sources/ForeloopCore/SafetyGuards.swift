import Foundation

public enum SafetyGuards {
    /// Default protected folder names excluded from scans, handoffs, and recovery (H-09).
    public static let excludedFolderNames: Set<String> = [
        "OneDrive",
        "Secrets.noindex",
        ".ssh",
        ".gnupg",
    ]

    /// Protected folder prefixes (case-insensitive), covering corporate cloud roots such as OneDrive-*.
    public static let excludedFolderPrefixes: [String] = [
        "OneDrive-",
    ]

    public static func isExcludedPath(_ path: String, extraExcludedNames: Set<String> = []) -> Bool {
        let components = URL(fileURLWithPath: path).pathComponents
        return components.contains { component in
            excludedFolderNames.contains { $0.caseInsensitiveCompare(component) == .orderedSame }
                || extraExcludedNames.contains { $0.caseInsensitiveCompare(component) == .orderedSame }
                || excludedFolderPrefixes.contains { prefix in
                    component.count >= prefix.count
                        && component.prefix(prefix.count).caseInsensitiveCompare(prefix) == .orderedSame
                }
        }
    }

    public static func requiresPrivilegePasteApproval(_ text: String) -> Bool {
        text.range(of: #"(?<![\p{L}\p{N}_])sudo(?![\p{L}\p{N}_])"#,
                   options: .regularExpression) != nil
    }

    /// Deterministic secret redactor for transcripts, logs and hand-off packets (H-03).
    public static func redactSecrets(in input: String) -> String {
        let patterns: [(String, String)] = [
            (#"(?s)-----BEGIN [^-\r\n]*PRIVATE KEY-----.*?-----END [^-\r\n]*PRIVATE KEY-----"#, "[REDACTED_PRIVATE_KEY]"),
            (#"(?i)\b(sk-(?:proj-|ant-|live-|test-)?[A-Za-z0-9_\-]{16,})\b"#, "[REDACTED_SECRET]"),
            (#"\b(gh[pousr]_[A-Za-z0-9]{20,})\b"#, "[REDACTED_GITHUB_TOKEN]"),
            (#"\b(AIza[0-9A-Za-z\-_]{20,})\b"#, "[REDACTED_GOOGLE_KEY]"),
            (#"\b(xai-[A-Za-z0-9_\-]{16,})\b"#, "[REDACTED_XAI_KEY]"),
            (#"(?i)(Bearer\s+)[A-Za-z0-9\-._~+/]+=*"#, "$1[REDACTED_TOKEN]"),
            (#"(?m)^([A-Z0-9_]*(?:KEY|TOKEN|SECRET|PASSWORD)[A-Z0-9_]*=).+$"#, "$1[REDACTED]"),
        ]

        var output = input
        for (pattern, replacement) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(output.startIndex..., in: output)
            output = regex.stringByReplacingMatches(in: output, options: [], range: range, withTemplate: replacement)
        }
        return output
    }
}
