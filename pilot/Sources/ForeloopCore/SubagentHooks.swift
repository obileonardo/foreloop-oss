import Foundation

/// Optional integration. A new file is created only after explicit confirmation.
/// Existing files are never replaced or merged.
public enum SubagentHooks: String, CaseIterable, Sendable {
    case codex = "Codex"
    case antigravity = "Antigravity"
    case gemini = "Gemini"
    case vibe = "Vibe"

    static let geminiTools = ["codebase_investigator", "cli_help", "generalist"]

    public func destination(home: URL, codexHome: String?) -> URL {
        if self == .vibe { return home.appendingPathComponent(".vibe/hooks.toml") }
        if self == .gemini { return home.appendingPathComponent(".gemini/settings.json") }
        if self == .antigravity { return home.appendingPathComponent(".gemini/config/hooks.json") }
        if let custom = codexHome, custom.hasPrefix("/") {
            return URL(fileURLWithPath: custom, isDirectory: true).appendingPathComponent("hooks.json")
        }
        return home.appendingPathComponent(".codex/hooks.json")
    }

    public func command(executable: URL) -> String {
        let receiver = "'" + executable.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let kind = switch self {
        case .codex: "worker"
        case .antigravity: "worker-agy"
        case .gemini: "worker-gemini"
        case .vibe: "worker-vibe"
        }
        return "if [ -n \"$FORELOOP_ATTENTION\" ] && [ \"$FORELOOP_ATTENTION_RECEIVER\" = \(receiver) ]; then \(receiver) --receive-attention \(kind); fi"
    }

    public func template(executable: URL) throws -> Data {
        let command = command(executable: executable)
        let handler: [String: Any] = ["type": "command", "command": command, "timeout": self == .gemini ? 3000 : 3]
        let group: [String: Any] = ["hooks": [handler]]
        let invocation: [String: Any] = ["hooks": [handler], "matcher": "^invoke_subagent$"]
        let gemini: [String: Any] = ["hooks": [handler], "matcher": "^(" + Self.geminiTools.joined(separator: "|") + ")$"]
        let config: [String: Any]
        switch self {
        case .vibe:
            let quoted = String(decoding: try JSONEncoder().encode(command), as: UTF8.self)
                .replacingOccurrences(of: "\\/", with: "/")
            let entries = ["pre_agent", "post_agent"].map { event in
                """
                [[hooks]]
                name = "foreloop-\(event)"
                type = "\(event)"
                command = \(quoted)
                timeout = 3.0
                strict = false

                """
            }
            return Data(entries.joined(separator: "\n").utf8)
        case .gemini: config = ["hooks": ["BeforeTool": [gemini], "AfterTool": [gemini]]]
        case .codex: config = ["hooks": ["SubagentStart": [group], "SubagentStop": [group]]]
        case .antigravity: config = ["foreloop-subagents": ["PreToolUse": [invocation], "PostToolUse": [invocation], "Stop": [group]]]
        }
        return try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    public func create(at url: URL, executable: URL) throws -> Bool {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        return try ProjectFileAccess.withRoot(directory) {
            try ProjectFileAccess.create(url.lastPathComponent, data: template(executable: executable), in: $0, mode: 0o600)
        }
    }
}
