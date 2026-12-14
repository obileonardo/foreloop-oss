import Foundation
import Testing
@testable import ForeloopCore

@Test func managedChannelResultKeepsOnlyTheFinalResponseAndReportedUsage() throws {
    let output = Data("""
        {"type":"item.completed","item":{"type":"reasoning","text":"fixture internal text"}}
        {"type":"item.completed","item":{"type":"agent_message","text":"Interim update"}}
        {"type":"item.completed","item":{"type":"agent_message","text":"Review complete.\\nTEST_TOKEN=private-fixture-value"}}
        {"type":"turn.completed","usage":{"input_tokens":200,"cached_input_tokens":50,"output_tokens":20}}
        """.utf8)
    let result = try #require(ManagedChannelResult.decodeCodexEvents(output))
    #expect(result.reply == "Review complete.\nTEST_TOKEN=[REDACTED]")
    #expect(result.usage == ManagedChannelResult.Usage(inputTokens: 200, cachedInputTokens: 50, outputTokens: 20))
    #expect(ManagedChannelResult.decodeCodexEvents(output + Data("\n{\"type\":\"turn.failed\"}".utf8)) == nil)
    #expect(ManagedChannelResult.decodeCodexEvents(Data(#"{"type":"turn.completed"}"#.utf8)) == nil)
}
