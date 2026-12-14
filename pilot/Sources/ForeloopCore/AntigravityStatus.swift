import Foundation

/// The Antigravity CLI's status line, read the way Claude's is (`ClaudeContext`): Foreloop passes a session-only
/// `--settings` status line to `agy`, and `agy` pipes its documented session JSON to that command. Only the context
/// percentage and the quota buckets are kept; the account email and every other field are dropped on arrival.
///
/// https://antigravity.google/docs/cli/statusline: `quota` "maps quota bucket IDs to their status: remaining_fraction
/// or remaining_amount, reset_time, reset_in_seconds, and disabled (optional)". The docs' example bucket is
/// `gemini-weekly`; the `/usage` docs say a model group shares "a weekly limit and a five-hour limit". A bucket's
/// length comes from its ID (`-weekly`, `-5h`, `-daily`); an ID with no length keeps an unnamed window.
public enum AntigravityStatus {
    private static let inputLimit = 256 * 1024

    public static func decode(_ data: Data, now: Date = .now) throws -> ContextSample {
        guard data.count <= inputLimit else { throw CocoaError(.fileReadTooLarge) }
        let status = try JSONDecoder().decode(StatusLine.self, from: data)
        let percent = status.contextWindow?.usedPercentage.flatMap { (0...100).contains($0) ? $0 : nil }
        let windows = quotaWindows(status.quota ?? [:], model: status.model?.id, now: now)
        let usage = windows.first.flatMap {
            UsageSample(quotaPercent: $0.quotaPercent, windowMinutes: $0.windowMinutes, reset: $0.reset,
                        sampledAt: now, secondary: windows.count > 1 ? windows.last : nil).currentWindows(at: now)
        }
        return ContextSample(usedPercent: percent, sampledAt: now, usage: usage,
                             windowTokens: status.contextWindow?.size)
    }

    /// The bucket's window length from its ID: `gemini-weekly` is a week, `gemini-5h` five hours.
    public static func windowMinutes(bucket: String) -> Int? {
        bucket.split(separator: "-").last.flatMap { UsageWindowName.minutes(word: String($0)) }
    }

    /// The windows of one model group, never a mix: the session's model group when the model names one (`gemini-*`
    /// for a Gemini model), else the group nearest its limit (`nearestLimitGroup`).
    static func quotaWindows(_ quota: [String: Bucket], model: String?, now: Date) -> [UsageSample.Window] {
        var groups: [String: [UsageSample.Window]] = [:]
        for (id, bucket) in quota where bucket.disabled != true {
            guard let window = bucket.window(minutes: windowMinutes(bucket: id), now: now) else { continue }
            groups[group(of: id), default: []].append(window)
        }
        let modelWords = Set(words(model ?? ""))
        let matched = groups.keys.filter { !words($0).isEmpty && Set(words($0)).isSubset(of: modelWords) }
        if let best = matched.map({ words($0).count }).max() {
            let windows = matched.filter { words($0).count == best }.sorted().flatMap { groups[$0] ?? [] }
            return closestToLimitPerLength(windows, now: now)
        }
        return nearestLimitGroup(groups.keys.sorted().compactMap { groups[$0] }, now: now)
    }

    /// The windows of the group whose most-used window is nearest its limit (the first on a tie): with no model to go
    /// by, the group that stops work first.
    static func nearestLimitGroup(_ groups: [[UsageSample.Window]], now: Date) -> [UsageSample.Window] {
        let live = groups.map { group in group.filter { $0.reset.map { $0 > now } ?? true } }.filter { !$0.isEmpty }
        guard let chosen = live.max(by: { peak($0) < peak($1) }) else { return [] }
        return closestToLimitPerLength(chosen, now: now)
    }

    private static func peak(_ windows: [UsageSample.Window]) -> Double {
        windows.map(\.quotaPercent).max() ?? 0
    }

    /// For each length, the window closest to its limit; the shortest and the longest are kept, shortest first.
    static func closestToLimitPerLength(_ windows: [UsageSample.Window], now: Date) -> [UsageSample.Window] {
        var byLength: [Int: UsageSample.Window] = [:]
        for window in windows {
            let key = window.windowMinutes ?? 0
            if let held = byLength[key], held.quotaPercent >= window.quotaPercent { continue }
            byLength[key] = window
        }
        let ordered = UsageSample.sortedByLength(byLength.values.sorted { ($0.windowMinutes ?? 0) < ($1.windowMinutes ?? 0) },
                                                 sampledAt: now)
        guard let first = ordered.first, let last = ordered.last else { return [] }
        return ordered.count > 1 ? [first, last] : [first]
    }

    private static func group(of bucket: String) -> String {
        let parts = bucket.lowercased().split(separator: "-")
        return parts.dropLast().joined(separator: "-")
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "." }).map(String.init)
    }

    /// The session-only settings `agy --settings` takes: Foreloop's status-line command, below the CLI's own line
    /// (`stack_with_default`), so the person's built-in status line stays as it was.
    /// With no `sessionID` the command keeps no meter sample; with `attention` it also reports when the agent is
    /// working, idle or waiting on a tool confirmation (D-046).
    public static func settings(executable: String, sessionID: UUID?, attention: UUID? = nil) throws -> String {
        var command = shellQuote(executable) + " --receive-antigravity-status " + (sessionID?.uuidString ?? "-")
        if let attention { command += " " + attention.uuidString }
        let settings: [String: Any] = ["statusLine": ["type": "command", "command": command, "stack_with_default": true]]
        return String(decoding: try JSONSerialization.data(withJSONObject: settings, options: [.sortedKeys]), as: UTF8.self)
    }

    public static func receive(from input: FileHandle, to url: URL) throws {
        try receive(try read(input), to: url)
    }

    public static func receive(_ data: Data, to url: URL) throws {
        try JSONEncoder().encode(try decode(data)).write(to: url, options: .atomic)
    }

    public static func read(_ input: FileHandle) throws -> Data {
        var data = Data()
        while let chunk = try input.read(upToCount: min(16_384, inputLimit + 1 - data.count)), !chunk.isEmpty {
            data.append(chunk)
            guard data.count <= inputLimit else { throw CocoaError(.fileReadTooLarge) }
        }
        return data
    }

    private static func shellQuote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private struct StatusLine: Decodable {
        let contextWindow: Context?
        let quota: [String: Bucket]?
        let model: Model?

        private enum CodingKeys: String, CodingKey {
            case contextWindow = "context_window"
            case quota
            case model
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            contextWindow = try? fields.decodeIfPresent(Context.self, forKey: .contextWindow)
            model = try? fields.decodeIfPresent(Model.self, forKey: .model)
            // One malformed bucket drops only itself.
            let raw = (try? fields.decodeIfPresent([String: Lenient<Bucket>].self, forKey: .quota)) ?? nil
            quota = raw?.compactMapValues(\.value)
        }

        struct Context: Decodable {
            let usedPercentage: Double?
            let size: Int?

            private enum CodingKeys: String, CodingKey {
                case usedPercentage = "used_percentage"
                case size = "context_window_size"
            }

            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                usedPercentage = try fields.decodeIfPresent(Double.self, forKey: .usedPercentage)
                size = try? fields.decode(Int.self, forKey: .size)
            }
        }

        struct Model: Decodable {
            let id: String?
        }
    }

    struct Bucket: Decodable {
        let remainingFraction: Double?
        let resetTime: String?
        let resetInSeconds: Double?
        let disabled: Bool?

        private enum CodingKeys: String, CodingKey {
            case remainingFraction = "remaining_fraction"
            case resetTime = "reset_time"
            case resetInSeconds = "reset_in_seconds"
            case disabled
        }

        /// The bucket as a window. Only `remaining_fraction` gives a percentage; a bucket that reports
        /// `remaining_amount` alone has no total to measure against, so it isn't drawn.
        func window(minutes: Int?, now: Date) -> UsageSample.Window? {
            guard let remainingFraction, (0...1).contains(remainingFraction) else { return nil }
            let reset = resetTime.flatMap(UsageWindowName.date(iso:))
                ?? resetInSeconds.flatMap { $0 >= 0 && $0 < 400 * 86_400 ? now.addingTimeInterval($0) : nil }
            return UsageSample.Window(quotaPercent: ((1 - remainingFraction) * 1_000).rounded() / 10,
                                      windowMinutes: minutes, reset: reset)
        }
    }

    private struct Lenient<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
    }
}
