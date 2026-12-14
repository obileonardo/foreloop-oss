import Foundation

/// Where a Roadster tape is graduated (study-v3, the charge-limit scale at frame t22.95). The car's scale runs 0 to
/// 100 percent but carries ticks only from 50 to 100, where the limit is set: 1 percent ticks at 11 percent of the
/// bar's height, 5 percent at 21 and 10 percent at 42, centred on the bar. A tape keeps a tick every 10 percent along
/// its whole length so the scale still reads, and graduates to the percent only inside its decision zone.
public enum PilotScale {
    public enum Tier: Equatable, Sendable {
        case major, mid, minor
    }

    /// The tier of a tick at a whole percent.
    public static func tier(_ percent: Int) -> Tier {
        percent.isMultiple(of: 10) ? .major : percent.isMultiple(of: 5) ? .mid : .minor
    }

    /// The percents a tape draws a tick at: every 10 everywhere, and inside the zone every 5 and every 1, or every 2
    /// where one percent is shorter than 3.5 pt (the tapes at the minimum window), so no two ticks touch.
    public static func ticks(zone: ClosedRange<Double>, pointsPerPercent: Double) -> [Int] {
        let minor = pointsPerPercent >= 3.5 ? 1 : 2
        return (0...100).filter { percent in
            if percent.isMultiple(of: 10) { return true }
            guard zone.contains(Double(percent)) else { return false }
            return percent.isMultiple(of: 5) || percent.isMultiple(of: minor)
        }
    }

    /// A quota tape's zone: the upper half, where a window runs out.
    public static let quotaZone: ClosedRange<Double> = 50...100
    /// A context tape's zone: the lower half, since it counts what is left.
    public static let contextZone: ClosedRange<Double> = 0...50
}
