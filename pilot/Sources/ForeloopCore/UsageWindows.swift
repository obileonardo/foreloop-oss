import Foundation

/// A plan's usage windows, named and ordered by their length, never by where a platform's reply lists them. Codex
/// reports `primary` and `secondary` (`windowDurationMins` gives each one's length, and either can be null), Claude
/// reports `five_hour` and `seven_day`, and Antigravity names its buckets by length. A plan without a 5-hour window
/// reports only its weekly one, and the meter then says Weekly.
public enum UsageWindowName {
    /// The window's name by its length: 5-hour, Daily, Weekly, 30-day, or Usage limit when the platform gave none.
    public static func full(minutes: Int?) -> String {
        guard let minutes, minutes > 0 else { return "Usage limit" }
        if minutes == 10_080 { return "Weekly" }
        if minutes == 1_440 { return "Daily" }
        if minutes.isMultiple(of: 1_440) { return "\(minutes / 1_440)-day" }
        if minutes.isMultiple(of: 60) { return "\(minutes / 60)-hour" }
        return "\(minutes)-min"
    }

    /// The minutes used to order a window. A window of unknown length that resets more than 5 hours after it was
    /// sampled can't be the 5-hour window, so it sorts with the long windows; any other unknown one sorts first.
    public static func sortMinutes(_ window: UsageSample.Window, sampledAt: Date) -> Int {
        if let minutes = window.windowMinutes, minutes > 0 { return minutes }
        guard let reset = window.reset, reset.timeIntervalSince(sampledAt) > 5 * 3_600 else { return 0 }
        return 1_440
    }

    /// A window's length from the word a platform names it by: `weekly`, `5h`, `daily`, `7d`, `monthly`.
    public static func minutes(word: String) -> Int? {
        let word = word.lowercased().trimmingCharacters(in: .whitespaces)
        switch word {
        case "weekly", "week": return 10_080
        case "daily", "day": return 1_440
        case "monthly", "month": return 43_200
        default: break
        }
        if word.hasSuffix("h"), let hours = Int(word.dropLast()), hours > 0 { return hours * 60 }
        if word.hasSuffix("d"), let days = Int(word.dropLast()), days > 0 { return days * 1_440 }
        return nil
    }

    /// An ISO 8601 time, with or without fractional seconds.
    public static func date(iso text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }

    /// A day or longer: the weekly side of the meters.
    public static func isLong(_ window: UsageSample.Window, sampledAt: Date) -> Bool {
        sortMinutes(window, sampledAt: sampledAt) >= 1_440
    }
}

extension UsageSample {
    /// The reported windows, shortest first.
    public var windows: [Window] {
        let reported = [Window(quotaPercent: quotaPercent, windowMinutes: windowMinutes, reset: reset), secondary]
            .compactMap { $0 }
        return Self.sortedByLength(reported, sampledAt: sampledAt)
    }

    /// The window closest to its limit, which is the one that stops work first. On a tie, the longer window.
    public var headline: Window {
        windows.reduce(windows[0]) { best, window in window.quotaPercent >= best.quotaPercent ? window : best }
    }

    /// The same sample with its windows shortest first, so `quotaPercent` is the short window and `secondary` the long.
    public func sortedByLength() -> UsageSample {
        let ordered = windows
        return UsageSample(quotaPercent: ordered[0].quotaPercent, windowMinutes: ordered[0].windowMinutes,
                           reset: ordered[0].reset, sampledAt: sampledAt, secondary: ordered.dropFirst().first, plan: plan)
    }

    static func sortedByLength(_ windows: [Window], sampledAt: Date) -> [Window] {
        windows.enumerated()
            .sorted { lhs, rhs in
                let left = UsageWindowName.sortMinutes(lhs.element, sampledAt: sampledAt)
                let right = UsageWindowName.sortMinutes(rhs.element, sampledAt: sampledAt)
                return left == right ? lhs.offset < rhs.offset : left < right
            }
            .map(\.element)
    }
}
