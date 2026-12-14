import Foundation
import Testing
@testable import ForeloopCore

// Every meter names a window by its length, never by the slot a platform listed it in, and draws only the windows the
// plan reports: Elvis's Codex plan has no 5-hour window, so its one window reads Weekly.

private let now = Date(timeIntervalSince1970: 1_796_000_000)

@Test func windowNamesComeFromLength() {
    #expect(UsageWindowName.full(minutes: 300) == "5-hour")
    #expect(UsageWindowName.full(minutes: 10_080) == "Weekly")
    #expect(UsageWindowName.full(minutes: 1_440) == "Daily")
    #expect(UsageWindowName.full(minutes: 43_200) == "30-day")
    #expect(UsageWindowName.full(minutes: 480) == "8-hour")
    #expect(UsageWindowName.full(minutes: 90) == "90-min")
    #expect(UsageWindowName.full(minutes: nil) == "Usage limit")
    #expect(UsageWindowName.full(minutes: 0) == "Usage limit")
}

@Test func weeklyOnlyCodexReadsWeeklyInWhicheverSlotItArrives() async throws {
    // Codex documents `primary` and `secondary` as nullable: a weekly-only plan can send its window in either.
    for reply in [
        #"{"primary":null,"secondary":{"usedPercent":34,"windowDurationMins":10080,"resetsAt":1796300000}}"#,
        #"{"primary":{"usedPercent":34,"windowDurationMins":10080,"resetsAt":1796300000},"secondary":null}"#,
    ] {
        let sample = try #require(await readCodexFixture(rateLimits: reply))
        let current = try #require(sample.currentWindows(at: now))
        #expect(current.windows.count == 1)
        #expect(current.windowMinutes == 10_080 && current.secondary == nil)
        #expect(UsageWindowName.full(minutes: current.headline.windowMinutes) == "Weekly")
        let tapes = PilotQuota(sample: current)
        #expect(tapes.short == nil && tapes.long?.quotaPercent == 34)
    }
}

@Test func codexWindowsAreOrderedByLengthNotSlot() async throws {
    // The weekly window in `primary` and the 5-hour one in `secondary` still read 5-hour first.
    let reply = #"{"primary":{"usedPercent":61,"windowDurationMins":10080,"resetsAt":1796300000},"secondary":{"usedPercent":28,"windowDurationMins":300,"resetsAt":1796003600}}"#
    let sample = try #require(await readCodexFixture(rateLimits: reply))
    let current = try #require(sample.currentWindows(at: now))
    #expect(current.windowMinutes == 300 && current.quotaPercent == 28)
    #expect(current.secondary?.windowMinutes == 10_080 && current.secondary?.quotaPercent == 61)
    // The headline is the window nearest its limit, whichever it is.
    #expect(current.headline.windowMinutes == 10_080)
}

@Test func claudeWithBothWindowsKeepsBothNamedByKey() throws {
    let data = Data(#"{"rate_limits":{"seven_day":{"used_percentage":48,"resets_at":1796500000},"five_hour":{"used_percentage":31,"resets_at":1796003600}}}"#.utf8)
    let usage = try #require(try ClaudeContext.decode(data, now: now).usage)
    #expect(usage.windows.map(\.windowMinutes) == [300, 10_080])
    #expect(usage.windows.map(\.quotaPercent) == [31, 48])
    #expect(usage.headline.quotaPercent == 48)
}

@Test func absentWindowsDrawNothing() throws {
    // No rate limits at all: no usage, so no window is drawn.
    let none = try ClaudeContext.decode(Data(#"{"context_window":{"used_percentage":12}}"#.utf8), now: now)
    #expect(none.usage == nil)
    #expect(PilotQuota(sample: none.usage).short == nil && PilotQuota(sample: none.usage).long == nil)
    // A window past its reset is gone, and the other stays.
    let sample = UsageSample(quotaPercent: 40, windowMinutes: 300, reset: now.addingTimeInterval(-1), sampledAt: now,
                             secondary: UsageSample.Window(quotaPercent: 70, windowMinutes: 10_080,
                                                           reset: now.addingTimeInterval(86_400)))
    let current = try #require(sample.currentWindows(at: now))
    #expect(current.windows.count == 1 && current.windowMinutes == 10_080)
    // Both past their resets: nothing current.
    #expect(UsageSample(quotaPercent: 40, windowMinutes: 300, reset: now.addingTimeInterval(-1), sampledAt: now)
        .currentWindows(at: now) == nil)
}

@Test func aWindowPastItsLimitReadsAsFullAndANegativeOneIsDropped() throws {
    // Over the limit is the reading that matters most, so it stays on the meter at 100% rather than vanishing.
    let over = UsageSample(quotaPercent: 112, windowMinutes: 10_080, reset: now.addingTimeInterval(86_400), sampledAt: now)
    let current = try #require(over.currentWindows(at: now))
    #expect(current.windows.count == 1 && current.quotaPercent == 100 && current.windowMinutes == 10_080)
    // A negative or non-finite percentage is no reading at all.
    #expect(UsageSample(quotaPercent: -3, windowMinutes: 300, reset: nil, sampledAt: now).currentWindows(at: now) == nil)
    #expect(UsageSample(quotaPercent: .nan, windowMinutes: 300, reset: nil, sampledAt: now).currentWindows(at: now) == nil)
    // Exactly 0 and exactly 100 are real readings.
    let edges = UsageSample(quotaPercent: 0, windowMinutes: 300, reset: nil, sampledAt: now,
                            secondary: UsageSample.Window(quotaPercent: 100, windowMinutes: 10_080, reset: nil))
    let both = try #require(edges.currentWindows(at: now))
    #expect(both.windows.map(\.quotaPercent) == [0, 100])
    #expect(both.headline.windowMinutes == 10_080)
}

@Test func windowsOfUnknownLengthSortByTheirReset() {
    let sampledAt = now
    // Resets in two days: it can't be the 5-hour window, so it sorts with the long ones but keeps no name.
    let far = UsageSample.Window(quotaPercent: 10, windowMinutes: nil, reset: now.addingTimeInterval(2 * 86_400))
    let near = UsageSample.Window(quotaPercent: 20, windowMinutes: 300, reset: now.addingTimeInterval(3_600))
    #expect(UsageWindowName.isLong(far, sampledAt: sampledAt))
    #expect(!UsageWindowName.isLong(near, sampledAt: sampledAt))
    let sample = UsageSample(quotaPercent: 10, windowMinutes: nil, reset: far.reset, sampledAt: sampledAt, secondary: near)
    #expect(sample.windows == [near, far])
    let tapes = PilotQuota(sample: sample)
    #expect(tapes.short == near && tapes.long == far)
    #expect(UsageWindowName.full(minutes: far.windowMinutes) == "Usage limit")
    // No length and no reset: it can't be placed, so it stays on the short side.
    #expect(!UsageWindowName.isLong(UsageSample.Window(quotaPercent: 5, windowMinutes: nil, reset: nil), sampledAt: now))
}

@Test func staleAndMissingSamplesAreLabelled() {
    let sample = UsageSample(quotaPercent: 30, windowMinutes: 10_080, reset: nil, sampledAt: now)
    #expect(!sample.isStale(at: now.addingTimeInterval(300)))
    #expect(sample.isStale(at: now.addingTimeInterval(301)))
    // A stale sample still reads, but it no longer counts as headroom.
    #expect(sample.headroom(at: now) == 70)
    #expect(sample.headroom(at: now.addingTimeInterval(301)) == nil)
    let reading = PilotQuota.reading(sample.headline, limit: nil, sampledAt: now, at: now.addingTimeInterval(600))
    #expect(reading.footLabel == "Sampled" && reading.footValue == "10m ago")
    #expect(PilotQuota.spoken(nil, limit: nil, failed: false, at: now) == "Not available")
}

private func readCodexFixture(rateLimits: String) async -> UsageSample? {
    let executable = URL.temporaryDirectory.appendingPathComponent("foreloop-codex-windows-\(UUID())")
    defer { try? FileManager.default.removeItem(at: executable) }
    let script = """
    #!/bin/sh
    IFS= read -r request
    printf '%s\\n' '{"id":1,"result":{"userAgent":"fixture"}}'
    IFS= read -r request
    IFS= read -r request
    printf '%s\\n' '{"id":2,"result":{"rateLimits":\(rateLimits)}}'
    """
    do {
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    } catch {
        return nil
    }
    return await CodexUsage.read(binary: executable.path)
}
