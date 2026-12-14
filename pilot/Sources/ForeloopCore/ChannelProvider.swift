import Foundation

public enum ChannelPolicy: String, Codable, CaseIterable, Sendable {
    case ask = "Ask First"
    case balanced = "Balanced"
    case autonomous = "Autonomous"

    public static func canApply(original: String, replacement: String) -> Bool {
        let old = Array(original.utf8), new = Array(replacement.utf8)
        guard !replacement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let prefix = zip(old, new).prefix { $0 == $1 }.count
        let suffix = zip(old.dropFirst(prefix).reversed(), new.dropFirst(prefix).reversed()).prefix { $0 == $1 }.count
        let removed = old.count - prefix - suffix
        return removed <= min(64, old.count / 3) && new.count - prefix - suffix <= 4096
    }

    // Only a direct Send or a file selection initiated by the user can start work.
    // Background messages, imported data and model output never take this path.
    public func requiresReview(budget: AgentBudget.Assessment) -> Bool {
        self == .ask || budget.reason != nil
    }
}

public enum ChannelProvider: String, Sendable, CaseIterable {
    case codex, claude, antigravity

    public var title: String {
        switch self {
        case .codex: "Codex"
        case .claude: "Claude"
        case .antigravity: "Antigravity"
        }
    }

    public static func isModelID(_ value: String) -> Bool {
        value.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9._-]{0,126}$"#, options: .regularExpression) != nil
            && !value.contains(where: \.isWhitespace)
    }

    public func modelArguments(_ model: String) -> [String] {
        guard Self.isModelID(model), model != "default" else { return [] }
        return ["--model", model]
    }

    public static let claudeControls = ["-p", "--safe-mode", "--tools", "", "--strict-mcp-config",
                                        "--setting-sources", "", "--no-session-persistence", "--disable-slash-commands"]

    public func input(_ prompt: String) throws -> Data {
        guard self == .antigravity else { return Data(prompt.utf8) }
        // One NDJSON event, even if the assignment itself contains newlines or JSON.
        let message: [String: Any] = ["event": "user", "message": ["content": prompt]]
        return try JSONSerialization.data(withJSONObject: message) + Data([10])
    }

    public func arguments(model: String, schema: String?) -> [String] {
        let choice = modelArguments(model)
        switch self {
        case .codex:
            let flags = ["exec", "--json", "--ephemeral", "--ignore-user-config", "--ignore-rules", "--skip-git-repo-check",
                         "--sandbox", "read-only", "--color", "never", "-c", "approval_policy=\"never\"",
                         "-c", "web_search=\"disabled\"", "-c", "project_doc_max_bytes=0", "-c", "mcp_servers={}"]
            let disabled = ["shell_tool", "shell_snapshot", "hooks", "plugins", "computer_use",
                            "apps", "skill_mcp_dependency_install"].flatMap { ["--disable", $0] }
            return flags + disabled + choice + (schema.map { ["--output-schema", $0] } ?? []) + ["-"]
        case .claude:
            return Self.claudeControls + ["--output-format", "json", "--permission-mode", "dontAsk"] + choice
        case .antigravity:
            let settings = #"{"useG1Credits":false,"toolPermission":"strict","permissions":{"deny":["command(*)","read_file(*)","write_file(*)","read_url(*)","execute_url(*)","mcp(*)"]}}"#
            return ["--sandbox", "--mode", "plan", "--disable-slash-commands", "--settings", settings,
                    "--input-format", "stream-json", "--output-format", "stream-json"] + choice
                + (schema.map { ["--json-schema", $0] } ?? []) + ["--print", ""]
        }
    }
}

public struct ProviderModel: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public init(id: String, name: String) { self.id = id; self.name = name }

    public static func available(_ data: Data, for provider: ChannelProvider) -> [Self] {
        typealias Object = [String: Any]
        var result = [Self]()
        var seen = Set<String>()
        func add(_ id: String?, _ name: String?) {
            guard let id, id != "default", ChannelProvider.isModelID(id), seen.insert(id).inserted else { return }
            let clean = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let valid = !clean.isEmpty && clean.count <= 100 && clean.rangeOfCharacter(from: .controlCharacters) == nil
            result.append(Self(id: id, name: valid ? clean : id))
        }
        guard data.count <= 1_048_576 else { return [] }
        for line in data.split(separator: 10) {
            if provider == .antigravity {
                let parts = String(decoding: line, as: UTF8.self).split(separator: "\t", maxSplits: 1)
                if parts.count == 2 { add(String(parts[0]), String(parts[1])) }
                continue
            }
            guard let json = try? JSONSerialization.jsonObject(with: line) as? Object else { continue }
            if provider == .codex, json["id"] as? Int == 2, let payload = json["result"] as? Object {
                for row in payload["data"] as? [Object] ?? [] where row["hidden"] as? Bool != true {
                    add(row["model"] as? String ?? row["id"] as? String, row["displayName"] as? String)
                }
            } else if provider == .claude, json["type"] as? String == "control_response",
                      let control = json["response"] as? Object, control["request_id"] as? String == "foreloop",
                      let payload = control["response"] as? Object {
                for row in payload["models"] as? [Object] ?? [] {
                    add(row["value"] as? String, row["displayName"] as? String ?? row["display_name"] as? String)
                }
            }
        }
        return result
    }
}
