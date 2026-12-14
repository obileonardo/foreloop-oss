import Foundation
import ForeloopCore
import Testing

// Roadster's tapes read only what the platform reported, sorted by window length, and say it to VoiceOver as a value.

private let now = Date(timeIntervalSince1970: 1_796_000_000)
private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.locale = Locale(identifier: "en_GB")
    return calendar
}()

@Test func pilotQuotaSortsWindowsByLength() {
    let week = UsageSample.Window(quotaPercent: 86, windowMinutes: 10_080, reset: nil)
    let fiveHours = UsageSample.Window(quotaPercent: 42, windowMinutes: 300, reset: nil)
    // The long window listed first still lands on the second tape.
    let sample = UsageSample(quotaPercent: 86, windowMinutes: 10_080, reset: nil, sampledAt: now, secondary: fiveHours)
    let quota = PilotQuota(sample: sample)
    #expect(quota.short == fiveHours && quota.long == week)
    // One window fills its own tape and leaves the other without a sample.
    let onlyWeek = PilotQuota(sample: UsageSample(quotaPercent: 86, windowMinutes: 10_080, reset: nil, sampledAt: now))
    #expect(onlyWeek.short == nil && onlyWeek.long == week)
    // No sample, no readings.
    let none = PilotQuota(sample: nil)
    #expect(none.short == nil && none.long == nil)
    // Two windows of the same kind keep the sample's order.
    let twoShort = PilotQuota(sample: UsageSample(quotaPercent: 10, windowMinutes: 60, reset: nil, sampledAt: now,
                                                  secondary: fiveHours))
    #expect(twoShort.short?.windowMinutes == 60 && twoShort.long == fiveHours)
}

@Test func pilotQuotaNamesTapesByWindow() {
    #expect(PilotQuota.label(300) == "5H")
    #expect(PilotQuota.label(10_080) == "Week")
    #expect(PilotQuota.label(1_440) == "Day")
    #expect(PilotQuota.label(2_880) == "2D")
    #expect(PilotQuota.label(45) == "45M")
    #expect(PilotQuota.label(nil) == "Quota")
}

@Test func pilotQuotaReadsResetsAndWarnings() {
    let reset = now.addingTimeInterval(2 * 3_600)
    let calm = PilotQuota.reading(UsageSample.Window(quotaPercent: 42, windowMinutes: 300, reset: reset), limit: 80,
                                  sampledAt: now, at: now, calendar: utc)
    #expect(calm.value == 42 && !calm.warns && calm.threshold == 80)
    #expect(calm.footLabel == "Resets" && calm.footValue == PilotQuota.resetText(reset, at: now, calendar: utc))

    let over = PilotQuota.reading(UsageSample.Window(quotaPercent: 86, windowMinutes: 10_080,
                                                     reset: now.addingTimeInterval(3 * 86_400)),
                                  limit: 80, sampledAt: now, at: now, calendar: utc)
    #expect(over.warns && over.footLabel == "Over 80" && over.fillsPastThresholdInAlert)

    // No warning set: no threshold line and never a warning.
    let unset = PilotQuota.reading(UsageSample.Window(quotaPercent: 99, windowMinutes: 300, reset: nil), limit: nil,
                                   sampledAt: now.addingTimeInterval(-180), at: now, calendar: utc)
    #expect(unset.threshold == nil && !unset.warns && unset.footLabel == "Sampled" && unset.footValue == "3m ago")

    // A sample's age in its largest whole unit, so a week-old one fits under the tape.
    let weekOld = PilotQuota.reading(UsageSample.Window(quotaPercent: 57, windowMinutes: 10_080, reset: nil), limit: nil,
                                     sampledAt: now.addingTimeInterval(-7 * 86_400), at: now, calendar: utc)
    #expect(weekOld.footValue == "7d ago")
    #expect([0, 1, 59, 60, 119, 1_439, 1_440, 10_080].map(PilotQuota.ageText)
        == ["Just now", "1m ago", "59m ago", "1h ago", "1h ago", "23h ago", "1d ago", "7d ago"])

    // Out-of-range reports are held to the scale.
    let high = PilotQuota.reading(UsageSample.Window(quotaPercent: 140, windowMinutes: 300, reset: nil), limit: nil,
                                  sampledAt: now, at: now, calendar: utc)
    #expect(high.value == 100)
}

@Test func pilotQuotaReadsContextLeft() {
    let roomy = PilotQuota.context(used: 62, stale: false, age: "Just now")
    #expect(roomy.value == 38 && !roomy.warns && roomy.threshold == 10 && roomy.footLabel == "Sampled")
    #expect(!roomy.fillsPastThresholdInAlert)
    let tight = PilotQuota.context(used: 93, stale: false, age: "Just now")
    #expect(tight.value == 7 && tight.warns && tight.footLabel == "Under 10")
    #expect(PilotQuota.spokenContext(tight) == "7 percent left, under the 10 percent warning")
    #expect(PilotQuota.spokenContext(nil) == "Not available")
}

@Test func pilotQuotaSpeaksTheTapeAsAValue() {
    let reset = now.addingTimeInterval(2 * 3_600)
    let window = UsageSample.Window(quotaPercent: 42, windowMinutes: 300, reset: reset)
    let time = PilotQuota.resetText(reset, at: now, calendar: utc)
    #expect(PilotQuota.spoken(window, limit: 80, failed: false, at: now, calendar: utc) == "42 percent used, resets \(time)")
    let over = UsageSample.Window(quotaPercent: 86, windowMinutes: 10_080, reset: nil)
    #expect(PilotQuota.spoken(over, limit: 80, failed: true, at: now, calendar: utc)
        == "86 percent used, over the 80 percent warning, refresh failed")
    #expect(PilotQuota.spoken(nil, limit: 80, failed: false, at: now) == "Not available")
    // A reset more than 20 hours off names its day.
    let later = now.addingTimeInterval(3 * 86_400)
    #expect(PilotQuota.resetText(later, at: now, calendar: utc) != PilotQuota.resetText(reset, at: now, calendar: utc))
    #expect(PilotQuota.resetText(later, at: now, calendar: utc).count > time.count)
}
