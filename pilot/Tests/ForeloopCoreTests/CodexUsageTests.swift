import Foundation
import Testing
@testable import ForeloopCore

@Test func codexQuotaRefreshReadsOnlyTheDocumentedRateLimit() async throws {
    let executable = URL.temporaryDirectory.appendingPathComponent("foreloop-codex-fixture-\(UUID())")
    defer { try? FileManager.default.removeItem(at: executable) }

    let script = #"""
    #!/bin/sh
    [ "$1" = app-server ] && [ "$2" = --listen ] && [ "$3" = stdio:// ] || exit 1
    IFS= read -r request
    case "$request" in *'"method":"initialize"'*) ;; *) exit 1 ;; esac
    printf '%s\n' '{"id":1,"result":{"userAgent":"fixture"}}'
    IFS= read -r request
    [ "$request" = '{"method":"initialized"}' ] || exit 1
    IFS= read -r request
    case "$request" in *'"method":"account/rateLimits/read"'*) ;; *) exit 1 ;; esac
    printf '%s\n' '{"method":"account/updated","params":{}}'
    printf '%s\n' '{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":12,"windowDurationMins":10080}},"rateLimitsByLimitId":{"codex":{"planType":"promax","primary":{"usedPercent":28,"windowDurationMins":300,"resetsAt":1730947200},"secondary":{"usedPercent":61,"windowDurationMins":10080,"resetsAt":1731552000}}}}}'
    """#
    try script.write(to: executable, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)

    let sample = try #require(await CodexUsage.read(binary: executable.path))
    #expect(sample.plan == .pro500)
    #expect(sample.quotaPercent == 28)
    #expect(sample.windowMinutes == 300)
    #expect(sample.reset == Date(timeIntervalSince1970: 1_730_947_200))
    #expect(sample.secondary?.quotaPercent == 61)
    #expect(sample.secondary?.windowMinutes == 10_080)
    #expect(sample.secondary?.reset == Date(timeIntervalSince1970: 1_731_552_000))
    #expect(!sample.isStale(at: sample.sampledAt.addingTimeInterval(300)))
    #expect(sample.isStale(at: sample.sampledAt.addingTimeInterval(301)))
}

@Test func codexQuotaRefreshHandlesAnUnavailableServer() async {
    #expect(await CodexUsage.read(binary: "/usr/bin/false") == nil)
}

@Test func planLabelsNeverGuessFromWindowSizeAndStayOutOfHistory() throws {
    #expect(MeterPlan.codex("prolite") == .pro100)
    #expect(MeterPlan.codex("pro") == .pro200)
    #expect(MeterPlan.codex("promax") == .pro500)
    #expect(MeterPlan.codex("other") == nil)
    #expect(MeterPlan.codex(nil) == nil)
    #expect(MeterPlan.claude(status: Data(#"{"loggedIn":true,"subscriptionType":"max"}"#.utf8)) == .max)
    #expect(MeterPlan.claude(status: Data(#"{"loggedIn":true,"subscriptionType":"pro"}"#.utf8)) == .pro)
    #expect(MeterPlan.claude(status: Data(#"{"loggedIn":false,"subscriptionType":"max"}"#.utf8)) == nil)
    #expect(MeterPlan.claude(status: Data(#"{"loggedIn":true,"subscriptionType":"unknown"}"#.utf8)) == nil)
    let sample = UsageSample(quotaPercent: 42, windowMinutes: 10080, reset: nil, sampledAt: .now, plan: .pro500)
    #expect(sample.sortedByLength().currentWindows(at: .now)?.plan == .pro500)
    let data = try JSONEncoder().encode(sample)
    #expect(!String(decoding: data, as: UTF8.self).contains("plan"))
    #expect(try JSONDecoder().decode(UsageSample.self, from: data).plan == nil)
}

@Test func activeQuotaRefreshCoalescesRapidReturnsAndBacksOffOnFailure() {
    let start = Date(timeIntervalSince1970: 50)
    func due(_ age: Double, returning: Bool = false, failed: Bool = false) -> Bool {
        MeterRefresh.codexDue(last: start, at: start.addingTimeInterval(age), returning: returning, failed: failed)
    }
    #expect(MeterRefresh.codexDue(last: nil, at: start, returning: false, failed: false))
    #expect(!due(29))
    #expect(due(30))
    #expect(!due(4, returning: true))
    #expect(due(5, returning: true))
    #expect(!due(10, returning: true, failed: true))
    #expect(due(30, returning: true, failed: true))
    #expect(due(-10))
}

@Test func codexUsesOnlyItsOwnWindowsAsLimitGroupsChange() async throws {
    let binary = URL.temporaryDirectory.appendingPathComponent("foreloop-limits-\(UUID())")
    defer { try? FileManager.default.removeItem(at: binary) }
    func read(_ groups: String, id: String = "codex") async throws -> UsageSample? {
        let script = #"""
        #!/bin/sh
        read -r init
        printf '%s\n' '{"id":1,"result":{}}'
        read -r initialized
        read -r request
        printf '%s\n' '{"id":2,"result":{"rateLimits":{"limitId":"\#(id)","primary":{"usedPercent":11,"windowDurationMins":10080}},"rateLimitsByLimitId":\#(groups)}}'
        """#
        try script.write(to: binary, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: binary.path)
        return await CodexUsage.read(binary: binary.path)
    }
    let first = try await read(#"{"codex":{"primary":{"usedPercent":11,"windowDurationMins":10080}}}"#)
    #expect(first?.quotaPercent == 11)
    let next = try await read(#"{"other":{"primary":"unknown"},"codex":{"planType":"pro","secondary":{"usedPercent":24,"windowDurationMins":10080}}}"#)
    #expect(next?.quotaPercent == 24)
    #expect(next?.windowMinutes == 10080)
    #expect(next?.plan == .pro200)
    #expect(try await read(#"{"codex":null}"#) == nil)
    #expect(try await read("{}", id: "other") == nil)
    #expect(try await read(#"{"codex":{"limitId":"other","primary":{"usedPercent":45}}}"#) == nil)
    #expect(try await read(#"{"other":{"primary":{"usedPercent":90}}}"#)?.quotaPercent == 11)
}
