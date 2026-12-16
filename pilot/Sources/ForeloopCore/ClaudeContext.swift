import Darwin
import Foundation

public struct ContextSample: Codable, Equatable, Sendable {
    public let usedPercent: Double?
    public let sampledAt: Date
    public let usage: UsageSample?
    public let windowTokens: Int?

    public init(usedPercent: Double?, sampledAt: Date, usage: UsageSample?, windowTokens: Int? = nil) {
        self.usedPercent = usedPercent
        self.sampledAt = sampledAt
        self.usage = usage
        self.windowTokens = windowTokens.flatMap { $0 > 0 ? $0 : nil }
    }

    public func isStale(at date: Date) -> Bool {
        date.timeIntervalSince(sampledAt) > 5 * 60
    }
}

public enum ClaudeContext {
    private static let inputLimit = 256 * 1024

    // https://code.claude.com/docs/en/statusline
    public static func decode(_ data: Data, now: Date = .now) throws -> ContextSample {
        guard data.count <= inputLimit else { throw CocoaError(.fileReadTooLarge) }
        let status = try JSONDecoder().decode(StatusLine.self, from: data)
        let percent = status.contextWindow?.usedPercentage
        let validPercent = percent.flatMap { (0...100).contains($0) ? $0 : nil }
        let windows = [status.rateLimits?.fiveHour?.sample(minutes: 300), status.rateLimits?.sevenDay?.sample(minutes: 10_080)]
            .compactMap { $0 }
        let usage = windows.first.flatMap {
            UsageSample(quotaPercent: $0.quotaPercent, windowMinutes: $0.windowMinutes, reset: $0.reset,
                        sampledAt: now, secondary: windows.dropFirst().first).currentWindows(at: now)
        }
        return ContextSample(usedPercent: validPercent, sampledAt: now, usage: usage,
                             windowTokens: status.contextWindow?.size)
    }

    public static func load(from url: URL) throws -> ContextSample {
        let descriptor = url.withUnsafeFileSystemRepresentation { path in
            path.map { open($0, O_RDONLY | O_NONBLOCK | O_NOFOLLOW) } ?? -1
        }
        guard descriptor >= 0 else { throw CocoaError(.fileReadUnknown) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let data = try readBounded(from: handle, limit: 4096)
        let sample = try JSONDecoder().decode(ContextSample.self, from: data)
        guard sample.usedPercent.map({ (0...100).contains($0) }) != false,
              sample.windowTokens.map({ $0 > 0 }) != false else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return sample
    }

    /// The most status-line JSON the relay reads, to hand the person's own status line the same input
    /// (`ClaudeOwnStatusLine`). The meters decode at most `inputLimit` of it; a larger update still reaches their line.
    public static let relayedInputLimit = 1024 * 1024

    public static func readInput(from input: FileHandle) throws -> Data {
        try readBounded(from: input, limit: relayedInputLimit)
    }

    /// Decodes the meters from one status-line update and leaves them where the app reads them.
    public static func record(_ data: Data, to url: URL) throws {
        try JSONEncoder().encode(try decode(data)).write(to: url, options: .atomic)
    }

    /// The session-only `--settings`: Foreloop's status-line command and, when asked, its turn hook. When the person has
    /// a status line of their own (`ownStatusLine`), Foreloop's runs it too, and takes its `padding`, `refreshInterval`
    /// and `hideVimModeIndicator` so it looks and updates as it would without Foreloop.
    ///
    /// `attention` adds the hooks that tell Foreloop when Claude needs the person (D-046): `PermissionRequest` the
    /// moment it asks for permission, `PreToolUse` for `AskUserQuestion`, `Notification` for the types that wait on
    /// the person, `Stop` and `StopFailure` when its turn ends, and `UserPromptSubmit` when the person sends a prompt
    /// (#98). Each prints nothing and exits 0, so Claude's own prompts go on as usual; the prompt hook runs in the
    /// background (`async`), so sending a prompt never waits on it, and it reads no part of the prompt. `SessionStart`
    /// says which conversation the pane is in, so a restart can reopen that one. It runs in the background too.
    public static func settings(executable: String, sessionID: UUID, statusLine: Bool = true, trackTurns: Bool = false,
                                ownStatusLine: ClaudeOwnStatusLine? = nil, attention: UUID? = nil,
                                skillDatabase: URL? = nil) throws -> String {
        let launch = Self.shellQuote(executable)
        var settings: [String: Any] = [:]
        if statusLine {
            let command = launch + " --receive-claude-context " + sessionID.uuidString
            var line: [String: Any] = ["type": "command", "command": command]
            if let padding = ownStatusLine?.padding { line["padding"] = padding }
            if let interval = ownStatusLine?.refreshInterval { line["refreshInterval"] = interval }
            if let hide = ownStatusLine?.hideVimModeIndicator { line["hideVimModeIndicator"] = hide }
            settings["statusLine"] = line
        }
        var hooks: [String: [[String: Any]]] = [:]
        if trackTurns {
            let command = launch + " --receive-claude-turn " + sessionID.uuidString
            hooks["Stop", default: []].append(["hooks": [["type": "command", "command": command, "timeout": 2]]])
        }
        if let attention {
            let hook: [String: Any] = ["type": "command", "timeout": 2,
                                       "command": launch + " --receive-attention claude " + attention.uuidString]
            hooks["SubagentStart", default: []].append(["hooks": [hook]])
            hooks["SubagentStop", default: []].append(["hooks": [hook]])
            hooks["PermissionRequest", default: []].append(["hooks": [hook]])
            hooks["PreToolUse", default: []].append(["matcher": "AskUserQuestion", "hooks": [hook]])
            hooks["Notification", default: []].append(["hooks": [hook]])
            hooks["Stop", default: []].append(["hooks": [hook]])
            hooks["StopFailure", default: []].append(["hooks": [hook]])
            hooks["SessionStart", default: []].append(["hooks": [hook.merging(["async": true]) { $1 }]])
            let prompt: [String: Any] = ["type": "command", "timeout": 2, "async": true,
                                         "command": launch + " --receive-attention claude-prompt " + attention.uuidString]
            hooks["UserPromptSubmit", default: []].append(["hooks": [prompt]])
        }
        if let skillDatabase {
            let command = launch + " --receive-claude-skill " + sessionID.uuidString + " " + Self.shellQuote(skillDatabase.path)
            let hook: [String: Any] = ["type": "command", "timeout": 3, "command": command]
            for event in ["PreToolUse", "PostToolUse", "PostToolUseFailure"] {
                hooks[event, default: []].append(["matcher": "Skill", "hooks": [hook]])
            }
            for event in ["UserPromptExpansion", "Stop", "StopFailure", "SessionEnd"] {
                hooks[event, default: []].append(["hooks": [hook]])
            }
        }
        if !hooks.isEmpty { settings["hooks"] = hooks }
        return String(decoding: try JSONSerialization.data(withJSONObject: settings), as: UTF8.self)
    }

    public static func receiveTurn(from input: FileHandle, in directory: URL) throws {
        let data = try readBounded(from: input, limit: inputLimit)
        let event = try JSONDecoder().decode(TurnEvent.self, from: data)
        guard event.name == "Stop" else { return }
        try ProjectFileAccess.withRoot(directory) {
            _ = try ProjectFileAccess.create("turn-" + UUID().uuidString, data: Data([1]), in: $0, mode: 0o600)
        }
    }

    private static func readBounded(from handle: FileHandle, limit: Int) throws -> Data {
        var data = Data()
        while let chunk = try handle.read(upToCount: min(16_384, limit + 1 - data.count)), !chunk.isEmpty {
            data.append(chunk)
            guard data.count <= limit else { throw CocoaError(.fileReadTooLarge) }
        }
        return data
    }

    private static func shellQuote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private struct TurnEvent: Decodable {
        let name: String

        private enum CodingKeys: String, CodingKey {
            case name = "hook_event_name"
        }
    }

    private struct StatusLine: Decodable {
        let contextWindow: Window?
        let rateLimits: Limits?

        private enum CodingKeys: String, CodingKey {
            case contextWindow = "context_window"
            case rateLimits = "rate_limits"
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            contextWindow = try fields.decodeIfPresent(Window.self, forKey: .contextWindow)
            rateLimits = try? fields.decodeIfPresent(Limits.self, forKey: .rateLimits)
        }

        struct Limits: Decodable {
            let fiveHour: Window?
            let sevenDay: Window?

            private enum CodingKeys: String, CodingKey {
                case fiveHour = "five_hour"
                case sevenDay = "seven_day"
            }

            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                fiveHour = try? fields.decodeIfPresent(Window.self, forKey: .fiveHour)
                sevenDay = try? fields.decodeIfPresent(Window.self, forKey: .sevenDay)
            }
        }

        struct Window: Decodable {
            let usedPercentage: Double?
            let resetTime: Double?
            let size: Int?

            private enum CodingKeys: String, CodingKey {
                case usedPercentage = "used_percentage"
                case resetTime = "resets_at"
                case size = "context_window_size"
            }

            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                usedPercentage = try fields.decodeIfPresent(Double.self, forKey: .usedPercentage)
                resetTime = try fields.decodeIfPresent(Double.self, forKey: .resetTime)
                size = try? fields.decode(Int.self, forKey: .size)
            }

            func sample(minutes: Int) -> UsageSample.Window? {
                guard let usedPercentage, (0...100).contains(usedPercentage) else { return nil }
                if let resetTime, !(0...253_402_300_799).contains(resetTime) { return nil }
                return UsageSample.Window(quotaPercent: usedPercentage, windowMinutes: minutes,
                                          reset: resetTime.map(Date.init(timeIntervalSince1970:)))
            }
        }
    }
}
