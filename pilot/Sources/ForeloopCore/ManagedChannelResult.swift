import Foundation

/// The data Foreloop keeps from an approved Channel run.
public struct ManagedChannelResult: Equatable, Sendable {
    public struct Usage: Equatable, Sendable {
        public let inputTokens: Int
        public let cachedInputTokens: Int?
        public let outputTokens: Int

        public init(inputTokens: Int, cachedInputTokens: Int?, outputTokens: Int) {
            self.inputTokens = inputTokens
            self.cachedInputTokens = cachedInputTokens
            self.outputTokens = outputTokens
        }
    }

    public let reply: String
    public let usage: Usage?

    public static func decodeCodexEvents(_ data: Data) -> Self? {
        decodeEvents(data, provider: .codex)
    }

    public static func decodeEvents(_ data: Data, provider: ChannelProvider) -> Self? {
        guard let turn = completedTurn(data, provider: provider), let reply = cleanedReply(turn.text) else { return nil }
        return Self(reply: reply, usage: turn.usage)
    }

    /// Decodes `{"summary": ..., "edits": [{"path": ..., "replacement": ...}]}`. Returns nil for a duplicate path.
    public static func decodeCodexEdits(_ data: Data) -> (result: Self, replacements: [String: String?])? {
        decodeEdits(data, provider: .codex)
    }

    public static func decodeEdits(_ data: Data, provider: ChannelProvider) -> (result: Self, replacements: [String: String?])? {
        struct Item: Decodable {
            let path: String
            let replacement: String?

            init(from decoder: Decoder) throws {
                enum Key: String, CodingKey { case path, replacement }
                let fields = try decoder.container(keyedBy: Key.self)
                path = try fields.decode(String.self, forKey: .path)
                replacement = try fields.decode(String?.self, forKey: .replacement)
            }
        }
        struct Draft: Decodable {
            let summary: String
            let edits: [Item]
        }
        guard let turn = completedTurn(data, provider: provider),
              let draft = try? JSONDecoder().decode(Draft.self, from: Data(turn.text.utf8)),
              let summary = cleanedReply(draft.summary) else { return nil }
        var replacements: [String: String?] = [:]
        for item in draft.edits {
            guard replacements.updateValue(item.replacement, forKey: item.path) == nil else { return nil }
        }
        return (Self(reply: summary, usage: turn.usage), replacements)
    }

    /// A completed provider turn can still fail local edit validation. Its token counts remain attributable.
    public static func reportedUsage(in data: Data, provider: ChannelProvider = .codex) -> Usage? {
        if provider != .codex { return providerResult(data, provider: provider)?.usage }
        guard data.count <= 512_000 else { return nil }
        let decoder = JSONDecoder()
        for line in data.split(separator: 10).reversed() {
            if let event = try? decoder.decode(Event.self, from: line), event.type == "turn.completed",
               let reading = event.usage?.reading { return reading }
        }
        return nil
    }

    /// Keep account details and raw error bodies out of the history. Only a recognized reset clock is shown.
    public static func failureNotice(_ data: Data, provider: ChannelProvider) -> String? {
        typealias Record = [String: Any]
        guard data.count <= 512_000 else { return nil }
        for line in data.split(separator: 10).reversed() {
            guard let json = try? JSONSerialization.jsonObject(with: line) as? Record else { continue }
            let error: String?
            switch provider {
            case .claude:
                guard json["is_error"] as? Bool == true else { continue }
                error = json["result"] as? String
            case .codex:
                guard ["turn.failed", "error"].contains(json["type"] as? String ?? "") else { continue }
                error = (json["error"] as? Record)?["message"] as? String ?? json["message"] as? String
            case .antigravity:
                guard let result = json["result"] as? Record, result["status"] as? String == "ERROR" else { continue }
                error = result["error"] as? String
            }
            guard let text = error?.lowercased() else { continue }
            if ["usage limit", "quota", "hour limit", "rate limit", "weekly limit"].contains(where: text.contains) {
                let pattern = #"\bresets? (?:at )?[0-9]{1,2}:[0-9]{2}(?: ?[ap]m)?\b"#
                let reset = text.range(of: pattern, options: .regularExpression).map { String(text[$0]) }
                return provider.title + " reached its usage limit. " + (reset.map { "The provider \($0). " } ?? "")
                    + "Try again after the reset."
            }
            if ["not logged in", "not signed in", "authentication", "unauthorized"].contains(where: text.contains) {
                return "Sign in to " + provider.title + " in its Space, then retry this task."
            }
            if ["unknown model", "invalid model", "model not found"].contains(where: text.contains) {
                return "Refresh the model list in Agents and choose an available " + provider.title + " model."
            }
        }
        return nil
    }

    private struct ProviderResult: Decodable {
        let type: String?
        let subtype: String?
        let status: String?
        let isError: Bool?
        let result: String?
        let response: String?
        let usage: Counts?

        struct Counts: Decodable {
            let inputTokens: Int?
            let cacheReadInputTokens: Int?
            let cacheCreationInputTokens: Int?
            let cacheReadTokens: Int?
            let outputTokens: Int?

            func reading(_ provider: ChannelProvider) -> Usage? {
                guard let inputTokens, let outputTokens,
                      [inputTokens, outputTokens, cacheReadInputTokens ?? 0, cacheCreationInputTokens ?? 0,
                       cacheReadTokens ?? 0].allSatisfy({ (0...1_000_000_000).contains($0) }) else { return nil }
                let cached = provider == .claude ? cacheReadInputTokens : cacheReadTokens
                let input = provider == .claude ? inputTokens + (cached ?? 0) + (cacheCreationInputTokens ?? 0) : inputTokens
                return Usage(inputTokens: input, cachedInputTokens: cached.flatMap { $0 <= input ? $0 : nil }, outputTokens: outputTokens)
            }
        }
    }

    private static func providerResult(_ data: Data, provider: ChannelProvider) -> (text: String, usage: Usage?)? {
        guard data.count <= 512_000 else { return nil }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let event: ProviderResult
        if provider == .antigravity {
            struct Envelope: Decodable {
                let event: String
                let result: ProviderResult?
            }
            var completed: ProviderResult?
            for line in data.split(separator: 10) {
                guard let item = try? decoder.decode(Envelope.self, from: line),
                      completed == nil, item.event != "error" else { return nil }
                if item.event == "result" {
                    guard let result = item.result else { return nil }
                    completed = result
                }
            }
            guard let completed else { return nil }
            event = completed
        } else {
            guard let parsed = try? decoder.decode(ProviderResult.self, from: data) else { return nil }
            event = parsed
        }
        guard event.isError != true else { return nil }
        let text: String?
        switch provider {
        case .codex: return nil
        case .claude:
            guard event.type == "result", event.subtype == "success", event.isError == false else { return nil }
            text = event.result
        case .antigravity:
            guard event.status == "SUCCESS" else { return nil }
            text = event.response
        }
        guard let text else { return nil }
        return (text, event.usage?.reading(provider))
    }

    private static func completedTurn(_ data: Data, provider: ChannelProvider) -> (text: String, usage: Usage?)? {
        guard data.count <= 512_000 else { return nil }
        if provider != .codex { return providerResult(data, provider: provider) }
        let decoder = JSONDecoder()
        var reply: String?
        var completion: Event?
        for line in data.split(separator: 10) {
            guard let event = try? decoder.decode(Event.self, from: line) else { continue }
            switch event.type {
            case "turn.failed":
                return nil
            case "item.completed":
                if event.item?.type == "agent_message" { reply = event.item?.text }
            case "turn.completed":
                completion = event
            default:
                break
            }
        }
        guard let completion, let reply else { return nil }
        return (reply, completion.usage?.reading)
    }

    private static func cleanedReply(_ reply: String) -> String? {
        let text = SafetyGuards.redactSecrets(in: String(reply.unicodeScalars.filter {
            $0 == "\n" || $0 == "\t" || !CharacterSet.controlCharacters.contains($0)
        })).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return String(decoding: text.utf8.prefix(24_000), as: UTF8.self)
    }

    private struct Event: Decodable {
        let type: String
        let item: Item?
        let usage: TokenUsage?

        struct Item: Decodable {
            let type: String
            let text: String?
        }

        struct TokenUsage: Decodable {
            let inputTokens: Int?
            let cachedInputTokens: Int?
            let outputTokens: Int?

            enum CodingKeys: String, CodingKey {
                case inputTokens = "input_tokens"
                case cachedInputTokens = "cached_input_tokens"
                case outputTokens = "output_tokens"
            }

            var reading: Usage? {
                guard let inputTokens, let outputTokens, inputTokens >= 0, outputTokens >= 0 else { return nil }
                let cached = cachedInputTokens.flatMap { (0...inputTokens).contains($0) ? $0 : nil }
                return Usage(inputTokens: inputTokens, cachedInputTokens: cached, outputTokens: outputTokens)
            }
        }
    }
}
