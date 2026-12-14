import Foundation
import Testing
@testable import ForeloopCore

@Test func onlyHumanRoutesCanStartLimitedBatches() throws {
    var first = AgentProfile(), second = AgentProfile()
    first.name = "Builder"
    second.name = "Reviewer"
    second.platformID = "claude"
    let members = [first, second]
    func route(_ text: String) throws -> [ChannelStore.Assignment] {
        try ChannelStore.delivery(text, members: members, lead: first.id)
    }
    #expect(try route("Draft").first?.agent == first)
    let steps = try route("Shared brief @Builder Draft @Reviewer Check")
    #expect(steps.map(\.agent) == members)
    #expect(steps.map(\.text) == ["Shared brief\n\nDraft", "Shared brief\n\nCheck"])
    for unsafe in ["!ls", "@Reviewer !echo", "/use @Reviewer test", "@Missing Check", "@Builder text @Reviewer !ls",
                   String(repeating: "@Builder Task ", count: 7)] {
        #expect(throws: (any Error).self) { try route(unsafe) }
    }
    #expect(throws: (any Error).self) { try ChannelStore.delivery("No lead", members: members, lead: nil) }
}

@Test func readOnlyChannelRunsNeedMembershipButNoGitAndCannotClaimFiles() throws {
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    var registry = ProjectRegistry(), roster = AgentRoster()
    let registered = registry.register(root)
    let project = try #require(registered)
    let store = ChannelStore(url: root.appendingPathComponent("channels.sqlite"))
    var profile = AgentProfile()
    profile.name = "Reviewer"
    profile.platformID = "claude"
    let agent = try roster.save(profile)
    let channel = try store.create(name: "Review", for: project, members: [agent.id], lead: agent.id, roster: roster)
    let preview = try ChannelStore.delivery("Verify", members: [agent], lead: agent.id)
    try store.setLead(nil, in: channel, roster: roster)
    #expect(throws: (any Error).self) { try store.post("Verify", to: channel, roster: roster, expecting: preview) }
    #expect(try store.tickets(in: channel).isEmpty)
    try store.setLead(agent.id, in: channel, roster: roster)
    let posted = try store.post("Verify", to: channel, roster: roster, expecting: preview)
    let ticket = try #require(posted.first)
    let tree = ChannelStore.Worktree.readOnly(agentID: agent.id, in: channel)
    func request(_ id: UUID, paths: [String] = []) throws -> ChannelStore.RunAdmission {
        try store.requestRun(id, ticket: ticket, worktree: tree, in: channel, paths: paths, platform: "claude")
    }
    #expect(throws: (any Error).self) { try request(UUID(), paths: ["Sources/Example.swift"]) }
    guard case .acquired(let lease) = try request(UUID()) else { Issue.record("Missing read-only lease"); return }
    let other = UUID()
    if case .acquired = try request(other) { Issue.record("Duplicate task started") }
    try store.cancelWaitingRun(other, in: channel)
    let result = ManagedChannelResult(reply: "!this is a reply @Reviewer", usage: nil)
    try store.finishRun(lease, in: channel, result: result, markForReview: true)
    let tasks = try store.tickets(in: channel)
    #expect(tasks.count == 1 && tasks.first?.state == .review)
    #expect(try store.recentRuns(for: project).first?.platform == "claude")
    let discussion = try store.discussion(in: channel)
    #expect(discussion.first { $0.id == "run/" + lease.runID.uuidString }?.text == result.reply)
    #expect(discussion.first { $0.id == "run/" + other.uuidString }?.status == "Cancelled")
    let otherChannel = try store.create(name: "Private", for: project)
    let quote = try #require(discussion.first { $0.id == "run/" + lease.runID.uuidString })
    #expect(try store.verifiedQuote(quote, in: channel) == result.reply)
    #expect(throws: (any Error).self) { try store.verifiedQuote(quote, in: otherChannel) }
    #expect(try store.worktrees(in: channel).isEmpty)
    let body = "@Reviewer First @Reviewer Second @Reviewer Third"
    let batch = try ChannelStore.delivery(body, members: [agent], lead: nil)
    _ = try store.post(body, to: channel, roster: roster, expecting: batch)
    #expect(try store.discussion(in: channel, count: 2).map(\.text) == ["Second", "Third"])
    try store.setMember(agent.id, in: channel, included: false)
    #expect(throws: (any Error).self) { try store.requestRun(UUID(), ticket: tasks[0], worktree: tree, in: channel, paths: []) }
}

@Test func policyRequiresBudgetExceptionsAndGuardsDestructiveReplacements() {
    for policy in ChannelPolicy.allCases {
        #expect(policy.requiresReview(budget: .reached(used: 10, limit: 10)))
        #expect(policy.requiresReview(budget: .unavailable(limit: 12)))
        #expect(policy.requiresReview(budget: .unrestricted) == (policy == .ask))
    }
    #expect(ChannelPolicy.canApply(original: "The bluu car", replacement: "The blue car"))
    #expect(!ChannelPolicy.canApply(original: "The blue car", replacement: " "))
    #expect(!ChannelPolicy.canApply(original: "Important contents", replacement: "Other information"))
}

@Test func nativeModelCataloguesAreProviderScopedAndBounded() {
    let codex = Data(#"{"id":2,"result":{"data":[{"model":"gpt-5","displayName":"GPT"},{"id":"--bad"},{"id":"gpt-5"},{"id":"other","hidden":true}]}}"#.utf8)
    let claude = Data(#"{"type":"control_response","response":{"request_id":"foreloop","response":{"models":[{"value":"default"},{"value":"sonnet","displayName":"Sonnet"}]}}}"#.utf8)
    #expect(ProviderModel.available(codex, for: .codex).map(\.id) == ["gpt-5"])
    #expect(ProviderModel.available(claude, for: .claude).map(\.id) == ["sonnet"])
    #expect(ProviderModel.available(codex, for: .claude).isEmpty)
    #expect(ProviderModel.available(Data("gemini-test\tGemini Test\nnot valid\tNo".utf8), for: .antigravity).map(\.id) == ["gemini-test"])
    for provider in ChannelProvider.allCases {
        #expect(provider.modelArguments("example") == ["--model", "example"])
        #expect(provider.modelArguments("--fake").isEmpty)
        #expect(provider.modelArguments("bad\n").isEmpty)
    }
}

@Test func managedProvidersRequireSuccessfulFinalResponsesAndOnlyAttributeMeasuredUsage() throws {
    let claude = Data(#"{"type":"result","subtype":"success","is_error":false,"result":"Checked","usage":{"input_tokens":2,"cache_read_input_tokens":4,"cache_creation_input_tokens":1,"output_tokens":3}}"#.utf8)
    let reply = try #require(ManagedChannelResult.decodeEvents(claude, provider: .claude))
    #expect(reply.reply == "Checked")
    #expect(reply.usage == .init(inputTokens: 7, cachedInputTokens: 4, outputTokens: 3))
    #expect(ManagedChannelResult.decodeEvents(Data(#"{"type":"result","subtype":"success","is_error":true,"result":"failed"}"#.utf8), provider: .claude) == nil)
    let agy = Data(#"{"event":"result","result":{"status":"SUCCESS","response":"Reviewed","usage":{"input_tokens":7,"cache_read_tokens":3,"output_tokens":2}}}"#.utf8)
    #expect(ManagedChannelResult.decodeEvents(agy, provider: .antigravity)?.usage == .init(inputTokens: 7, cachedInputTokens: 3, outputTokens: 2))
    #expect(ManagedChannelResult.decodeEvents(agy + Data([10]) + agy, provider: .antigravity) == nil)
    #expect(ManagedChannelResult.decodeEvents(Data(#"{"event":"result","result":{"status":"ERROR","response":"bad"}}"#.utf8), provider: .antigravity) == nil)
    let encoded = try ChannelProvider.antigravity.input("text\n{\"event\":\"user\"}")
    #expect(encoded.split(separator: 10).count == 1)
    let envelope = try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
    #expect((envelope?["message"] as? [String: String])?["content"] == "text\n{\"event\":\"user\"}")
    let edits = Data(#"{"type":"result","subtype":"success","is_error":false,"result":"{\"summary\":\"Fine\",\"edits\":[{\"path\":\"Test.txt\",\"replacement\":\"Test\"}]}"}"#.utf8)
    #expect(ManagedChannelResult.decodeEdits(edits, provider: .claude)?.replacements["Test.txt"] == "Test")
}

@Test func accountLimitsUseOnlyTheRecognizedResetTime() throws {
    let refusal = Data(#"{"type":"result","subtype":"success","is_error":true,"result":"You’ve hit your 5-hour limit · resets 1:40am (Private location)"}"#.utf8)
    let message = try #require(ManagedChannelResult.failureNotice(refusal, provider: .claude))
    #expect(message.contains("1:40am") && !message.contains("location"))
    #expect(ManagedChannelResult.decodeEvents(refusal, provider: .claude) == nil)
    let discussion = Data(#"{"type":"result","subtype":"success","is_error":false,"result":"The quota is important."}"#.utf8)
    #expect(ManagedChannelResult.failureNotice(discussion, provider: .claude) == nil)
}
