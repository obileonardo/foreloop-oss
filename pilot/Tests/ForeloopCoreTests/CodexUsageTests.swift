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
    printf '%s\n' '{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":28,"windowDurationMins":300,"resetsAt":1730947200},"secondary":{"usedPercent":61,"windowDurationMins":10080,"resetsAt":1731552000}}}}'
    """#
    try script.write(to: executable, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)

    let sample = try #require(await CodexUsage.read(binary: executable.path))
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
