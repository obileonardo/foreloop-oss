import Foundation
import Testing
@testable import ForeloopCore

@Test func claudeStatusLineKeepsOnlyReportedContextMetricsAndSampleTime() throws {
    let now = Date(timeIntervalSince1970: 1_750_000_000)
    let payload = Data(#"{"session_id":"fixture-session","transcript_path":"/fixture/transcript","context_window":{"used_percentage":42.5,"context_window_size":200000}}"#.utf8)

    let sample = try ClaudeContext.decode(payload, now: now)
    #expect(sample.usedPercent == 42.5)
    #expect(sample.sampledAt == now)
    #expect(!sample.isStale(at: now.addingTimeInterval(300)))
    #expect(sample.isStale(at: now.addingTimeInterval(301)))
    let persisted = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(sample)) as? [String: Any])
    #expect(Set(persisted.keys) == ["sampledAt", "usedPercent", "windowTokens"])
    #expect(persisted["windowTokens"] as? Int == 200_000)
}

@Test(arguments: [
    #"{}"#,
    #"{"context_window":{"used_percentage":null}}"#,
    #"{"context_window":{"used_percentage":-5}}"#,
    #"{"context_window":{"used_percentage":120}}"#,
])
func claudeStatusLineTreatsUnavailableValuesAsUnavailable(json: String) throws {
    #expect(try ClaudeContext.decode(Data(json.utf8)).usedPercent == nil)
}

@Test func claudeStatusLineRejectsMalformedAndOversizedInput() {
    #expect(throws: DecodingError.self) { try ClaudeContext.decode(Data("invalid".utf8)) }
    #expect(throws: CocoaError.self) { try ClaudeContext.decode(Data(repeating: 32, count: 262_145)) }
}

@Test func claudeStatusLineKeepsValidQuotaWindowsAndNeverRanksExpiredOrStaleSamples() throws {
    let now = Date(timeIntervalSince1970: 1_750_000_000)
    let data = Data("""
        {"rate_limits":{"five_hour":{"used_percentage":75,"resets_at":1750000180},
        "seven_day":{"used_percentage":35,"resets_at":1750010000},"spend_limit":{"used_usd":100}},
        "transcript_path":"/fixture/never-recorded"}
        """.utf8)
    let sample = try ClaudeContext.decode(data, now: now)
    let usage = try #require(sample.usage)
    #expect(usage.windowMinutes == 300)
    #expect(usage.secondary?.windowMinutes == 10_080)
    #expect(usage.headroom(at: now) == 25)
    #expect(usage.headroom(at: now.addingTimeInterval(180)) == 65)
    #expect(usage.headroom(at: now.addingTimeInterval(301)) == nil)
    let encoded = String(decoding: try JSONEncoder().encode(sample), as: UTF8.self)
    #expect(!encoded.contains("never-recorded"))
    #expect(!encoded.contains("spend_limit"))

    let missingFiveHour = Data(#"{"rate_limits":{"five_hour":{"used_percentage":"invalid"},"seven_day":{"used_percentage":19}}}"#.utf8)
    let partial = try ClaudeContext.decode(missingFiveHour, now: now)
    #expect(partial.usage?.quotaPercent == 19)
    #expect(partial.usage?.windowMinutes == 10_080)
}

@Test func claudeSampleReaderRejectsSymbolicLinks() throws {
    let url = URL.temporaryDirectory.appendingPathComponent("foreloop-context-test-\(UUID())")
    defer { try? FileManager.default.removeItem(at: url) }
    try FileManager.default.createSymbolicLink(at: url, withDestinationURL: URL(fileURLWithPath: "/dev/null"))
    #expect(throws: CocoaError.self) { try ClaudeContext.load(from: url) }
}

@Test func claudeStatusLineSettingsAddOnlyTheSessionStatusCommand() throws {
    let id = UUID()
    let path = "/Applications/Elvis' Foreloop.app/Contents/MacOS/Foreloop"
    let json = try ClaudeContext.settings(executable: path, sessionID: id)
    let settings = try JSONDecoder().decode([String: [String: String]].self, from: Data(json.utf8))
    #expect(Set(settings.keys) == ["statusLine"])
    #expect(settings["statusLine"]?["type"] == "command")
    #expect(settings["statusLine"]?["command"] == "'/Applications/Elvis'\\'' Foreloop.app/Contents/MacOS/Foreloop' --receive-claude-context \(id.uuidString)")
}
