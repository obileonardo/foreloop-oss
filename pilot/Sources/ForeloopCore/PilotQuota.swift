import Foundation

/// What one of Roadster's tapes reads once there is a sample: its value on the 0 to 100 scale, where the threshold
/// line sits, whether the value is past it, and the two lines of its foot (RESETS over 14:20).
public struct PilotTapeReading: Equatable, Sendable {
    /// Percent used, or percent left for context.
    public let value: Double
    /// Where the threshold line sits, if a warning is set.
    public let threshold: Double?
    /// The value is past the threshold: the pointer, the threshold line and the foot turn to the alert colour.
    public let warns: Bool
    /// The quota tapes fill to the value and turn to the alert colour past the threshold; context only fills.
    public let fillsPastThresholdInAlert: Bool
    public let footLabel: String
    public let footValue: String

    public init(value: Double, threshold: Double?, warns: Bool, fillsPastThresholdInAlert: Bool, footLabel: String,
                footValue: String) {
        self.value = value
        self.threshold = threshold
        self.warns = warns
        self.fillsPastThresholdInAlert = fillsPastThresholdInAlert
        self.footLabel = footLabel
        self.footValue = footValue
    }
}

/// A quota sample as Roadster's tapes read it (roadster-spec 3): the windows sorted onto the tapes by length, the
/// tape's name, its reading and what VoiceOver says. Only what the platform reported is read; a window with no
/// sample has no reading.
public struct PilotQuota: Equatable, Sendable {
    /// The short window (5 hours) for the first tape.
    public let short: UsageSample.Window?
    /// The long window (a week) for the second.
    public let long: UsageSample.Window?

    /// Sorts the sample's windows by length, whichever order the sample lists them in. Two windows of the same kind
    /// keep the sample's order.
    public init(sample: UsageSample?) {
        let windows = [sample.map { UsageSample.Window(quotaPercent: $0.quotaPercent, windowMinutes: $0.windowMinutes,
                                                        reset: $0.reset) }, sample?.secondary].compactMap { $0 }
        let sampledAt = sample?.sampledAt ?? .distantPast
        let isLong: (UsageSample.Window) -> Bool = { UsageWindowName.isLong($0, sampledAt: sampledAt) }
        if windows.count > 1, isLong(windows[0]) == isLong(windows[1]) {
            short = windows[0]
            long = windows[1]
        } else {
            short = windows.first { !isLong($0) }
            long = windows.first(where: isLong)
        }
    }

    /// The tape's name: 5H, WEEK, DAY, or the window's length.
    public static func label(_ minutes: Int?) -> String {
        guard let minutes, minutes > 0 else { return "Quota" }
        if minutes == 10_080 { return "Week" }
        if minutes == 1_440 { return "Day" }
        if minutes.isMultiple(of: 1_440) { return "\(minutes / 1_440)D" }
        if minutes.isMultiple(of: 60) { return "\(minutes / 60)H" }
        return "\(minutes)M"
    }

    /// A window's reading: its percent used, the warning line, and under it the reset (or OVER and the reset once
    /// past the warning, or when it was sampled if the platform gave no reset).
    public static func reading(_ window: UsageSample.Window, limit: Double?, sampledAt: Date?, at date: Date,
                               calendar: Calendar = .current) -> PilotTapeReading {
        let value = max(0, min(100, window.quotaPercent))
        let warns = limit.map { value >= $0 } ?? false
        let foot: (String, String)
        if warns, let limit {
            foot = ("Over \(Int(limit))", window.reset.map { resetText($0, at: date, calendar: calendar) } ?? "")
        } else if let reset = window.reset {
            foot = ("Resets", resetText(reset, at: date, calendar: calendar))
        } else {
            let minutes = sampledAt.map { max(0, Int(date.timeIntervalSince($0) / 60)) }
            foot = ("Sampled", minutes.map(ageText) ?? "")
        }
        return PilotTapeReading(value: value, threshold: limit, warns: warns, fillsPastThresholdInAlert: true,
                                footLabel: foot.0, footValue: foot.1)
    }

    /// How long ago a sample was taken, in its largest whole unit, so it fits one line under a tape: "Just now",
    /// "12m ago", "3h ago", "7d ago" (a week-old sample once read "10080m ago").
    public static func ageText(minutes: Int) -> String {
        switch minutes {
        case ..<1: "Just now"
        case ..<60: "\(minutes)m ago"
        case ..<1_440: "\(minutes / 60)h ago"
        default: "\(minutes / 1_440)d ago"
        }
    }

    /// Context left from the percent used: the threshold at 10 percent left, under it a warning.
    public static func context(used: Double, stale: Bool, age: String) -> PilotTapeReading {
        let left = max(0, min(100, 100 - used))
        return PilotTapeReading(value: left, threshold: 10, warns: left <= 10, fillsPastThresholdInAlert: false,
                                footLabel: left <= 10 ? "Under 10" : stale ? "Stale" : "Sampled", footValue: age)
    }

    /// A reset within the next 20 hours as its time; further off, with its weekday.
    public static func resetText(_ reset: Date, at date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? .current
        formatter.setLocalizedDateFormatFromTemplate(reset.timeIntervalSince(date) < 20 * 3_600 ? "jmm" : "EEEjmm")
        return formatter.string(from: reset)
    }

    /// The tape as VoiceOver reads it after its name: "42 percent used, resets 14:20".
    public static func spoken(_ window: UsageSample.Window?, limit: Double?, failed: Bool, at date: Date,
                              calendar: Calendar = .current) -> String {
        guard let window else { return failed ? "Not available, refresh failed" : "Not available" }
        var parts = ["\(Int(window.quotaPercent.rounded())) percent used"]
        if let limit, window.quotaPercent >= limit { parts.append("over the \(Int(limit)) percent warning") }
        if let reset = window.reset { parts.append("resets " + resetText(reset, at: date, calendar: calendar)) }
        if failed { parts.append("refresh failed") }
        return parts.joined(separator: ", ")
    }

    /// This Mac's memory on the tape: the percent of physical memory in use, with no threshold line, and under it the
    /// memory pressure macOS reports. Critical pressure turns it to the alert colour; elevated pressure reads in words.
    public static func memory(_ sample: SystemMemory) -> PilotTapeReading {
        PilotTapeReading(value: max(0, min(100, sample.usedPercent)), threshold: nil,
                         warns: sample.pressure == .critical, fillsPastThresholdInAlert: false,
                         footLabel: "Pressure", footValue: sample.pressure?.name ?? "Unknown")
    }

    /// Context left as VoiceOver reads it: "38 percent left".
    public static func spokenContext(_ reading: PilotTapeReading?) -> String {
        guard let reading else { return "Not available" }
        return "\(Int(reading.value.rounded())) percent left" + (reading.warns ? ", under the 10 percent warning" : "")
    }
}
