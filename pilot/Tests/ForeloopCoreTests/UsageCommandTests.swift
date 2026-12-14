import Foundation
import Testing
@testable import ForeloopCore

// `grok usage --json` and `agy usage --json`, each CLI's own documented usage command. The payloads below copy only
// the commands' field names; every value is made up.

private let now = Date(timeIntervalSince1970: 1_783_000_000)

private func iso(_ seconds: TimeInterval) -> String {
    ISO8601DateFormatter().string(from: now.addingTimeInterval(seconds))
}

@Test func grokUsageReadsItsPeriodAsTheWindowAndDropsThePlan() throws {
    let payload = Data("""
    {"status":"ok","plan":"FixturePlan","period":"weekly","usedPercent":28.75,"resetsAt":"\(iso(200_000))",
    "payAsYouGo":{"mode":"fixture-mode","usedCents":1234},"partialFailure":null}
    """.utf8)
    let usage = try #require(GrokUsage.decode(payload, now: now))
    #expect(usage.windows.count == 1)
    #expect(usage.windowMinutes == 10_080 && usage.quotaPercent == 28.75)
    #expect(usage.reset == now.addingTimeInterval(200_000))
    #expect(UsageWindowName.full(minutes: usage.windowMinutes) == "Weekly")
    // Only the readings are kept: no plan name, no spend.
    let encoded = String(decoding: try JSONEncoder().encode(usage), as: UTF8.self)
    #expect(!encoded.contains("FixturePlan") && !encoded.contains("fixture-mode") && !encoded.contains("1234"))
}

@Test func grokUsagePastItsLimitReadsAsFullAndAnUnknownPeriodStaysUnnamed() throws {
    let over = Data(#"{"period":"weekly","usedPercent":140.5,"resetsAt":"\#(iso(3_600))"}"#.utf8)
    #expect(GrokUsage.decode(over, now: now)?.quotaPercent == 100)
    let fractional = Data(#"{"period":"5h","usedPercent":12,"resetsAt":"2026-07-03T08:00:00.250Z"}"#.utf8)
    let short = try #require(GrokUsage.decode(fractional, now: now))
    #expect(short.windowMinutes == 300 && short.reset != nil)
    let unknown = try #require(GrokUsage.decode(Data(#"{"period":"fortnightly","usedPercent":5}"#.utf8), now: now))
    #expect(unknown.windowMinutes == nil && UsageWindowName.full(minutes: unknown.windowMinutes) == "Usage limit")
}

@Test(arguments: [
    #"{}"#,
    #"{"status":"error","partialFailure":{"message":"service unavailable"}}"#,
    #"{"period":"weekly","usedPercent":"high"}"#,
    #"{"period":"weekly","usedPercent":-3}"#,
    #"{"period":"weekly","usedPercent":20,"resetsAt":"2020-01-01T00:00:00Z"}"#,
    #"not json"#,
])
func grokUsageTreatsMissingOrInvalidReadingsAsMissing(json: String) {
    #expect(GrokUsage.decode(Data(json.utf8), now: now) == nil)
}

private func agyPayload(_ groups: String) -> Data {
    Data("""
    {"conversation_id":"","status":"fixture","response":"Fixture text reply","duration_seconds":0,"num_turns":0,
    "usage":{"input_tokens":0,"output_tokens":0,"thinking_tokens":0,"cache_read_tokens":0,"total_tokens":0},
    "command":{"name":"usage","data":{"description":"Fixture description","groups":[\(groups)]}}}
    """.utf8)
}

@Test func agyUsageKeepsTheGroupNearestItsLimitAndNeverMixesGroups() throws {
    // Group A's 5-hour window is nearest a limit, so both of A's windows show; B's busier weekly is not mixed in.
    let payload = agyPayload("""
    {"name":"Group A","description":"x","buckets":[
    {"id":"alpha-weekly","name":"A weekly","description":"x","window":"weekly","remaining_fraction":0.8,"reset_time":"\(iso(400_000))"},
    {"id":"alpha-5h","name":"A five","description":"x","window":"5h","remaining_fraction":0.1,"reset_time":"\(iso(3_600))"}]},
    {"name":"Group B","description":"x","buckets":[
    {"id":"beta-weekly","name":"B weekly","description":"x","window":"weekly","remaining_fraction":0.3,"reset_time":"\(iso(300_000))"},
    {"id":"beta-5h","name":"B five","description":"x","window":"5h","disabled":true,"remaining_fraction":1}]}
    """)
    let usage = try #require(AntigravityUsage.decode(payload, now: now))
    #expect(usage.windows.map(\.windowMinutes) == [300, 10_080])
    #expect(usage.windows.map(\.quotaPercent) == [90, 20])
    #expect(usage.headline.windowMinutes == 300)
    let encoded = String(decoding: try JSONEncoder().encode(usage), as: UTF8.self)
    #expect(!encoded.contains("Group") && !encoded.contains("Fixture") && !encoded.contains("alpha"))
}

@Test func agyUsageSkipsDisabledBucketsAndTakesTheLengthFromTheIDWhenWindowIsMissing() throws {
    // Group B is at its weekly limit; its disabled 5-hour bucket isn't drawn. A bucket with no `window` uses its ID.
    let payload = agyPayload("""
    {"name":"A","buckets":[{"id":"alpha-5h","remaining_fraction":0.01,"reset_time":"\(iso(1_000))"}]},
    {"name":"B","buckets":[{"id":"beta-weekly","remaining_fraction":0,"reset_time":"\(iso(350_000))"},
    {"id":"beta-5h","window":"5h","disabled":true,"remaining_fraction":1}]}
    """)
    let usage = try #require(AntigravityUsage.decode(payload, now: now))
    #expect(usage.windows.count == 1 && usage.windowMinutes == 10_080 && usage.quotaPercent == 100)
}

@Test func agyUsageDropsMalformedAndExpiredBuckets() throws {
    let payload = agyPayload("""
    {"name":"A","buckets":["broken",{"window":"weekly","remaining_fraction":1.7},
    {"window":"5h","remaining_fraction":0.5,"reset_time":"2020-01-01T00:00:00Z"},
    {"window":"weekly","remaining_fraction":0.75,"reset_time":"\(iso(90_000))"}]}
    """)
    let usage = try #require(AntigravityUsage.decode(payload, now: now))
    #expect(usage.windows.count == 1 && usage.windowMinutes == 10_080 && usage.quotaPercent == 25)
}

@Test(arguments: [
    #"{}"#,
    #"{"command":{"name":"usage","data":{"groups":[]}}}"#,
    #"{"command":{"data":{"groups":[{"buckets":[{"window":"5h","disabled":true,"remaining_fraction":0.2}]}]}}}"#,
    #"{"command":{"data":{"groups":"broken"}}}"#,
    #"[]"#,
])
func agyUsageWithNoLiveBucketHasNoReading(json: String) {
    #expect(AntigravityUsage.decode(Data(json.utf8), now: now) == nil)
}

@Test func usageCommandsRejectOversizedOutput() {
    let huge = Data(#"{"period":"weekly","usedPercent":5,"pad":""#.utf8) + Data(repeating: 97, count: 262_200)
        + Data(#""}"#.utf8)
    #expect(GrokUsage.decode(huge, now: now) == nil)
    #expect(AntigravityUsage.decode(huge, now: now) == nil)
}

@Test func windowWordsAndISOTimesParse() {
    #expect(UsageWindowName.minutes(word: "weekly") == 10_080)
    #expect(UsageWindowName.minutes(word: "Week") == 10_080)
    #expect(UsageWindowName.minutes(word: "5h") == 300)
    #expect(UsageWindowName.minutes(word: "daily") == 1_440)
    #expect(UsageWindowName.minutes(word: "7d") == 10_080)
    #expect(UsageWindowName.minutes(word: "monthly") == 43_200)
    #expect(UsageWindowName.minutes(word: "0h") == nil)
    #expect(UsageWindowName.minutes(word: "session") == nil)
    #expect(UsageWindowName.date(iso: "2026-07-06T07:50:32Z") == Date(timeIntervalSince1970: 1_783_324_232))
    #expect(UsageWindowName.date(iso: "2026-07-06T07:50:32.500Z") == Date(timeIntervalSince1970: 1_783_324_232.5))
    #expect(UsageWindowName.date(iso: "next week") == nil)
}

@Test func usageCommandReturnsWhatTheCommandPrintedAndFailsClosed() {
    #expect(UsageCommand.run(binary: "/bin/echo", arguments: ["ready"], timeout: 5) == Data("ready\n".utf8))
    #expect(UsageCommand.run(binary: "/usr/bin/false", arguments: [], timeout: 5) == nil)
    #expect(UsageCommand.run(binary: "/nonexistent/usage", arguments: [], timeout: 5) == nil)
    let started = Date.now
    #expect(UsageCommand.run(binary: "/bin/sleep", arguments: ["5"], timeout: 0.5) == nil)
    #expect(Date.now.timeIntervalSince(started) < 3)
}

@Test func usageCommandDoesNotWaitForABackgroundServiceHoldingItsOutput() {
    // The command prints and exits while a process it started keeps the pipe open, as a CLI that talks to its own
    // background service can.
    let started = Date.now
    let output = UsageCommand.run(binary: "/bin/sh", arguments: ["-c", "sleep 4 & echo ready"], timeout: 10)
    #expect(output == Data("ready\n".utf8))
    #expect(Date.now.timeIntervalSince(started) < 3)
}

@Test func meterChoicesWithNoSavedValueAreUnsetAndAChoiceRoundTrips() throws {
    // A settings file from before the toggles: no saved choice, which the app reads as on.
    let legacy = try JSONDecoder().decode(TerminalSettings.self, from: Data(#"{"copyOnSelect":false,"profiles":[]}"#.utf8))
    #expect(legacy.claudeMeters == nil && legacy.antigravityMeters == nil)
    var settings = legacy
    settings.antigravityMeters = false
    settings.claudeMeters = true
    let url = URL.temporaryDirectory.appending(path: "foreloop-meters-\(UUID().uuidString)/Terminal.json")
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    try settings.write(to: url)
    let read = try TerminalSettings.read(from: url)
    #expect(read.antigravityMeters == false && read.claudeMeters == true)
    // Unset choices aren't written at all, so an older Foreloop still reads the file.
    let unsetURL = url.deletingLastPathComponent().appending(path: "Unset.json")
    try legacy.write(to: unsetURL)
    let text = try String(contentsOf: unsetURL, encoding: .utf8)
    #expect(!text.contains("claudeMeters") && !text.contains("antigravityMeters"))
}
