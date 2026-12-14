import Foundation
import Testing
@testable import ForeloopCore

// Antigravity's usage comes only from its documented status-line payload
// (https://antigravity.google/docs/cli/statusline): the context percentage and the quota buckets.

private let now = Date(timeIntervalSince1970: 1_783_000_000)

@Test func antigravityDocsExampleReadsAsAWeeklyWindow() throws {
    // The quota and context parts of the docs' own example payload, with the account fields the CLI also sends.
    let payload = Data("""
    {"cwd":"/tmp/demo","email":"person@example.com","plan_tier":"fixture","model":{"id":"gemini-3.1-pro","display_name":"Gemini"},
    "context_window":{"context_window_size":1048576,"used_percentage":14.24,"remaining_percentage":85.76},
    "quota":{"gemini-weekly":{"remaining_fraction":0.9378,"reset_time":"2026-07-06T07:50:32Z","reset_in_seconds":560580}}}
    """.utf8)
    let sample = try AntigravityStatus.decode(payload, now: now)
    #expect(sample.usedPercent == 14.24)
    let usage = try #require(sample.usage)
    #expect(usage.windows.count == 1)
    #expect(usage.windowMinutes == 10_080 && usage.quotaPercent == 6.2)
    #expect(usage.reset == (try Date("2026-07-06T07:50:32Z", strategy: .iso8601)))
    #expect(UsageWindowName.full(minutes: usage.headline.windowMinutes) == "Weekly")
    // Nothing but the readings is kept.
    let encoded = String(decoding: try JSONEncoder().encode(sample), as: UTF8.self)
    #expect(!encoded.contains("example.com") && !encoded.contains("fixture") && !encoded.contains("/tmp/demo"))
}

@Test func antigravityKeepsTheSessionModelsGroupAndBothLengths() throws {
    let payload = Data("""
    {"model":{"id":"gemini-3.1-pro"},"quota":{
    "gemini-5h":{"remaining_fraction":0.25,"reset_in_seconds":3600},
    "gemini-weekly":{"remaining_fraction":0.6,"reset_in_seconds":400000},
    "claude-5h":{"remaining_fraction":0.01,"reset_in_seconds":3600},
    "gpt-weekly":{"remaining_fraction":0.5,"disabled":true}}}
    """.utf8)
    let usage = try #require(try AntigravityStatus.decode(payload, now: now).usage)
    #expect(usage.windows.map(\.windowMinutes) == [300, 10_080])
    #expect(usage.windows.map(\.quotaPercent) == [75, 40])
    #expect(usage.reset == now.addingTimeInterval(3_600))
}

@Test func antigravityWithoutAModelTakesTheGroupNearestItsLimit() throws {
    let payload = Data("""
    {"quota":{"gemini-weekly":{"remaining_fraction":0.9},"claude-weekly":{"remaining_fraction":0.3},
    "gemini-5h":{"remaining_amount":120}}}
    """.utf8)
    let usage = try #require(try AntigravityStatus.decode(payload, now: now).usage)
    // `remaining_amount` alone has no total, so that bucket isn't drawn; the weekly reads the most-used group.
    #expect(usage.windows.count == 1 && usage.windowMinutes == 10_080 && usage.quotaPercent == 70)
}

@Test func antigravityWithoutAModelNeverMixesTwoGroupsWindows() throws {
    // Gemini's 5-hour window is nearest a limit, so Gemini's two windows show, not Claude's busier weekly.
    let payload = Data("""
    {"model":{"id":"unlisted-model"},"quota":{
    "gemini-5h":{"remaining_fraction":0.05,"reset_in_seconds":3600},
    "gemini-weekly":{"remaining_fraction":0.7,"reset_in_seconds":400000},
    "claude-weekly":{"remaining_fraction":0.2,"reset_in_seconds":300000}}}
    """.utf8)
    let usage = try #require(try AntigravityStatus.decode(payload, now: now).usage)
    #expect(usage.windows.map(\.windowMinutes) == [300, 10_080])
    #expect(usage.windows.map(\.quotaPercent) == [95, 30])
}

@Test func antigravityBucketLengthsComeFromTheirIDs() {
    #expect(AntigravityStatus.windowMinutes(bucket: "gemini-weekly") == 10_080)
    #expect(AntigravityStatus.windowMinutes(bucket: "gemini-5h") == 300)
    #expect(AntigravityStatus.windowMinutes(bucket: "claude-daily") == 1_440)
    #expect(AntigravityStatus.windowMinutes(bucket: "gpt-30d") == 43_200)
    #expect(AntigravityStatus.windowMinutes(bucket: "gemini") == nil)
    #expect(AntigravityStatus.windowMinutes(bucket: "gemini-pro") == nil)
}

@Test(arguments: [
    #"{}"#,
    #"{"quota":null,"context_window":null}"#,
    #"{"quota":{"gemini-weekly":{"remaining_fraction":1.4}},"context_window":{"used_percentage":130}}"#,
    #"{"quota":{"gemini-weekly":"broken"},"context_window":{"used_percentage":"broken"}}"#,
    #"{"quota":{"gemini-weekly":{"remaining_fraction":0.5,"reset_time":"2020-01-01T00:00:00Z"}}}"#,
])
func antigravityTreatsMissingOrInvalidReadingsAsMissing(json: String) throws {
    let sample = try AntigravityStatus.decode(Data(json.utf8), now: now)
    #expect(sample.usedPercent == nil && sample.usage == nil)
}

@Test func antigravityRejectsMalformedAndOversizedInput() {
    #expect(throws: DecodingError.self) { try AntigravityStatus.decode(Data("invalid".utf8)) }
    #expect(throws: CocoaError.self) { try AntigravityStatus.decode(Data(repeating: 32, count: 262_145)) }
}

@Test func antigravitySettingsKeepTheBuiltInStatusLine() throws {
    let id = UUID()
    let settings = try AntigravityStatus.settings(executable: "/Apps/Fore loop's.app/Contents/MacOS/ForeloopPilot",
                                                  sessionID: id)
    let parsed = try #require(JSONSerialization.jsonObject(with: Data(settings.utf8)) as? [String: [String: Any]])
    let line = try #require(parsed["statusLine"])
    #expect(line["type"] as? String == "command")
    #expect(line["stack_with_default"] as? Bool == true)
    #expect(line["command"] as? String
        == #"'/Apps/Fore loop'\''s.app/Contents/MacOS/ForeloopPilot' --receive-antigravity-status "# + id.uuidString)
}
