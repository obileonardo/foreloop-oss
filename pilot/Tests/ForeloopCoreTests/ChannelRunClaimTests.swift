@testable import ForeloopCore
import Darwin
import Foundation
import SQLite3
import Testing

private func runGit(_ arguments: [String], in root: URL) throws {
    let command = Process()
    command.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    command.arguments = ["-C", root.path, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
                         "-c", "core.hooksPath=/dev/null", "-c", "commit.gpgsign=false"] + arguments
    command.environment = ["PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"]
    command.standardOutput = FileHandle.nullDevice
    command.standardError = FileHandle.nullDevice
    try command.run()
    command.waitUntilExit()
    #expect(command.terminationStatus == 0)
    guard command.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
}

func channelClaimsFixtureCheckout(root: URL, checkout: URL, branch: String) throws {
    if !FileManager.default.fileExists(atPath: root.appendingPathComponent(".git").path) {
        try runGit(["init", "-b", "main"], in: root)
        try runGit(["commit", "--allow-empty", "-m", "Fixture"], in: root)
    }
    try runGit(["worktree", "add", "-b", branch, "--", checkout.path], in: root)
}

private struct RunFixture {
    let store: ChannelStore
    let project: RegisteredProject
    let channel: ChannelStore.Channel
    let ticket: ChannelStore.Ticket
    let worktree: ChannelStore.Worktree
    let id: UUID

    init(_ root: URL, index: Int, create: Bool = true, projectAt: URL? = nil) throws {
        var projects = ProjectRegistry()
        let repository = root.appendingPathComponent("project", isDirectory: true)
        let checkout = root.appendingPathComponent("checkout-\(index)", isDirectory: true)
        if create {
            try FileManager.default.createDirectory(at: repository, withIntermediateDirectories: true)
            try channelClaimsFixtureCheckout(root: repository, checkout: checkout, branch: "job-\(index)")
        }
        let registered = projects.register(projectAt ?? repository)
        project = try #require(registered)
        store = ChannelStore(url: root.appendingPathComponent("Channels.sqlite"))
        let name = "Task \(index)"
        if create {
            var roster = AgentRoster()
            var profile = AgentProfile()
            profile.name = "Member\(index)"
            let agent = try roster.save(profile)
            channel = try store.create(name: name, for: project)
            try store.setMember(agent.id, in: channel, included: true)
            try store.post("@Member\(index) Check the fixture.", to: channel, roster: roster)
            try store.recordWorktree(for: agent.id, folder: checkout, branch: "job-\(index)", in: channel)
        } else {
            let channels = try store.channels(for: project)
            channel = try #require(channels.first(where: { $0.name == name }))
        }
        let tickets = try store.tickets(in: channel), trees = try store.worktrees(in: channel)
        ticket = try #require(tickets.first)
        worktree = try #require(trees.first)
        id = UUID()
    }

    func request(_ paths: [String]) throws -> ChannelStore.RunAdmission {
        try store.requestRun(id, ticket: ticket, worktree: worktree, in: channel, paths: paths)
    }
}

private func acquired(_ result: ChannelStore.RunAdmission) throws -> ChannelStore.RunLease {
    if case .acquired(let lease) = result { return lease }
    Issue.record("Expected a run lease, got \(result)")
    throw CocoaError(.fileWriteUnknown)
}

private func waiting(_ result: ChannelStore.RunAdmission) -> String? {
    if case .waiting(let blocker) = result { return blocker }
    return nil
}

private func fixtureRoot() -> URL {
    URL.temporaryDirectory.appendingPathComponent("foreloop-claim-\(UUID())", isDirectory: true)
}

@Test func managedWorktreeMatchesGitPrivateTempPathAndRejectsSubstitutedCheckout() throws {
    let files = FileManager.default
    let root = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent("foreloop-alias-\(UUID())")
    defer { try? files.removeItem(at: root) }
    let fixture = try RunFixture(root, index: 0)
    let tree = fixture.worktree
    let checkout = root.appendingPathComponent("checkout-0")
    #expect(tree.matches(gitPath: checkout.path, branch: tree.branch))
    #expect(tree.matches(gitPath: tree.path, branch: tree.branch))
    #expect(!tree.matches(gitPath: checkout.path, branch: "main"))
    #expect(!tree.matches(gitPath: fixture.project.path, branch: tree.branch))
    let lease = try acquired(fixture.request([]))
    try fixture.store.finishRun(lease, in: fixture.channel, result: nil)

    let replacement = root.appendingPathComponent("moved-checkout")
    try files.moveItem(at: checkout, to: replacement)
    try files.createSymbolicLink(at: checkout, withDestinationURL: replacement)
    #expect(!tree.matches(gitPath: checkout.path, branch: tree.branch))
    #expect(!tree.matches(gitPath: replacement.path, branch: tree.branch))
}

@Test func repositoryClaimsReserveOldestEligibleAndReleaseTheWholeSet() throws {
    let root = fixtureRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let first = try RunFixture(root, index: 0)
    let second = try RunFixture(root, index: 1, projectAt: URL(fileURLWithPath: first.worktree.path))
    let third = try RunFixture(root, index: 2)
    let fourth = try RunFixture(root, index: 3)
    let firstLease = try acquired(first.request(["Sources", "Tests/A.swift"]))
    #expect(try waiting(second.request(["SOURCES/Nested/File.swift", "Docs/B.md"]))?.contains("SOURCES") == true)
    let thirdLease = try acquired(third.request([]))
    #expect(try waiting(fourth.request(["Docs/B.md"]))?.contains("slots") == true)
    #expect(try waiting(second.request(["SOURCES/Nested/File.swift", "Docs/B.md"])) != nil)
    try first.store.finishRun(firstLease, in: first.channel, result: nil)
    // The younger process polls first. A free slot belongs to the older eligible writer.
    #expect(try waiting(fourth.request(["Docs/B.md"]))?.contains("Docs/B.md") == true)
    let secondLease = try acquired(second.request(["SOURCES/Nested/File.swift", "Docs/B.md"]))
    #expect(try waiting(fourth.request(["Docs/B.md"])) != nil)
    try second.store.finishRun(secondLease, in: second.channel, result: nil)
    try third.store.finishRun(thirdLease, in: third.channel, result: nil)
    let last = try acquired(fourth.request(["Docs/B.md"]))
    try fourth.store.finishRun(last, in: fourth.channel, result: nil)
    #expect(try fourth.store.coordinationEvents(for: fourth.project).contains { $0.detail.contains("Acquired") })
}

@Test func unsafePathsChangedAssignmentsAndStaleTokensCannotClaim() throws {
    let root = fixtureRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let first = try RunFixture(root, index: 0), second = try RunFixture(root, index: 1)
    let folder = URL(fileURLWithPath: first.worktree.path).appendingPathComponent("Link")
    try FileManager.default.createSymbolicLink(at: folder, withDestinationURL: root)
    for invalid in [["../A"], ["Link/new"], [".git/config"], ["Sources", "sources/A"], ["./B"], ["/etc/passwd"]] {
        #expect(throws: ChannelStore.StoreError.self) { try first.request(invalid) }
    }
    try first.store.claim("Docs", for: first.worktree.agentID, in: first.channel)
    #expect(try waiting(second.request(["docs/A"]))?.contains("ownership") == true)
    try second.store.cancelWaitingRun(second.id, in: second.channel)
    #expect(try second.store.latestRuns(in: second.channel)[second.ticket.id]?.state == .cancelled)
    #expect(try first.store.fileOwners(in: first.channel).count == 1)
    let lease = try acquired(first.request(["A"]))
    let invalid = ChannelStore.RunLease(runID: lease.runID, generation: UUID())
    #expect(throws: ChannelStore.StoreError.self) { try first.store.renewRun(invalid) }
    #expect(throws: ChannelStore.StoreError.self) { try first.store.finishRun(invalid, in: first.channel, result: nil) }
    #expect(throws: ChannelStore.StoreError.self) { try first.store.finishRun(lease.runID, in: first.channel, result: nil) }
    try first.store.finishRun(lease, in: first.channel, result: nil)
    #expect(throws: ChannelStore.StoreError.self) { try first.store.renewRun(lease) }
}

private func mutateFixtureDB(_ root: URL, statement: String) throws {
    var db: OpaquePointer?
    guard sqlite3_open(root.appendingPathComponent("Channels.sqlite").path, &db) == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
    defer { sqlite3_close(db) }
    guard sqlite3_exec(db, statement, nil, nil, nil) == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
}

@Test func expiredLeaseKeepsLiveChildAndRejectsReusedSupervisorPID() throws {
    let root = fixtureRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let a = try RunFixture(root, index: 0), b = try RunFixture(root, index: 1)
    let lease = try acquired(a.request(["File.swift"]))
    let child = Process()
    child.executableURL = URL(fileURLWithPath: "/bin/sleep")
    child.arguments = ["30"]
    try child.run()
    defer { if child.isRunning { child.terminate(); child.waitUntilExit() } }
    try a.store.renewRun(lease, childPID: child.processIdentifier)
    try mutateFixtureDB(root, statement: "UPDATE channel_claims SET expires=0 WHERE run='\(a.id.uuidString)'")
    #expect(try waiting(b.request(["File.swift"])) != nil)
    #expect(throws: ChannelStore.StoreError.self) { try a.store.finishRun(lease, in: a.channel, result: nil) }
    try mutateFixtureDB(root, statement: "UPDATE channel_claims SET host_start='old process birth' WHERE run='\(a.id.uuidString)'")
    #expect(try waiting(b.request(["File.swift"])) != nil)
    #expect(throws: ChannelStore.StoreError.self) { try a.store.renewRun(lease) }
    child.terminate()
    child.waitUntilExit()
    let next = try acquired(b.request(["File.swift"]))
    #expect(try a.store.runHistory(in: a.channel).runs.first?.state == .interrupted)
    try b.store.finishRun(next, in: b.channel, result: nil)
}

@Test func approvedDiffReacquiresItsPathsBeforeAnyFileWrite() throws {
    let root = fixtureRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let a = try RunFixture(root, index: 0), b = try RunFixture(root, index: 1)
    let path = "Sources/A.swift"
    let lease = try acquired(a.request([path]))
    let result = try #require(ManagedChannelResult.decodeCodexEvents(Data("""
        {"type":"item.completed","item":{"type":"agent_message","text":"Reviewed."}}
        {"type":"turn.completed","usage":{"input_tokens":3,"output_tokens":1}}
        """.utf8)))
    try a.store.finishRun(lease, in: a.channel, result: result, edit: .init(path: path, state: .proposed))
    let other = try acquired(b.request(["Sources"]))
    var wrote = false
    #expect(throws: ChannelStore.StoreError.self) {
        try a.store.applyEdit(a.id, ticket: a.ticket, worktree: a.worktree, in: a.channel, paths: [path]) { wrote = true }
    }
    #expect(!wrote)
    try b.store.finishRun(other, in: b.channel, result: nil)
    try a.store.applyEdit(a.id, ticket: a.ticket, worktree: a.worktree, in: a.channel, paths: [path]) { wrote = true }
    #expect(wrote)
}

private func waitForMarker(_ url: URL, timeout: TimeInterval = 12) throws {
    let deadline = Date.now.addingTimeInterval(timeout)
    while !FileManager.default.fileExists(atPath: url.path) {
        guard Date.now < deadline else { throw CocoaError(.fileReadNoSuchFile) }
        Thread.sleep(forTimeInterval: 0.03)
    }
}

/// The worker is only active inside this test's isolated subprocess.
@Test func repositoryClaimsSubprocessWorker() throws {
    let env = ProcessInfo.processInfo.environment
    guard let folder = env["FORELOOP_CLAIM_FIXTURE"], let label = env["FORELOOP_CLAIM_WORKER"],
          let number = Int(env["FORELOOP_CLAIM_INDEX"] ?? "") else { return }
    let root = URL(fileURLWithPath: folder, isDirectory: true)
    let job = try RunFixture(root, index: number, create: false)
    let end = Date.now.addingTimeInterval(16)
    let requested = number == 0 ? "Sources" : "sources/Feature.swift"
    var lease: ChannelStore.RunLease?
    while lease == nil {
        guard Date.now < end else { throw CocoaError(.fileReadNoSuchFile) }
        switch try job.request([requested]) {
        case .waiting(let reason):
            try reason.write(to: root.appendingPathComponent(label+"-waiting"), atomically: true, encoding: .utf8)
            Thread.sleep(forTimeInterval: 0.04)
        case .acquired(let token): lease = token
        }
    }
    let token = try #require(lease)
    let child = Process()
    child.executableURL = URL(fileURLWithPath: "/bin/sleep")
    child.arguments = ["20"]
    try child.run()
    defer { if child.isRunning { child.terminate(); child.waitUntilExit() } }
    try job.store.renewRun(token, childPID: child.processIdentifier)
    let branch = try ChannelGitIdentity(job.worktree.path).branch
    try Data("\(getpid()) \(child.processIdentifier) \(branch ?? "")".utf8)
        .write(to: root.appendingPathComponent(label+"-acquired"), options: .atomic)
    if number == 0 { try waitForMarker(root.appendingPathComponent("release-first")) }
    child.terminate()
    child.waitUntilExit()
    try job.store.finishRun(token, in: job.channel, result: nil)
}

@Test func repositoryClaimsContendAcrossProcessesAndRestartRequiresFreshApproval() throws {
    let root = fixtureRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let first = try RunFixture(root, index: 0), second = try RunFixture(root, index: 1)
    let helper = URL(fileURLWithPath: CommandLine.arguments[0])
    let bundle = try #require(CommandLine.arguments.first(where: { $0.contains(".xctest/Contents/MacOS/") }))
    var children: [Process] = []
    defer { for p in children where p.isRunning { p.terminate(); p.waitUntilExit() } }

    func start(_ index: Int, label: String) throws -> Process {
        let p = Process()
        p.executableURL = helper
        let filter = ["--filter", "repositoryClaimsSubprocessWorker"]
        if helper.lastPathComponent == "swiftpm-testing-helper" {
            p.arguments = ["--test-bundle-path", bundle] + filter + [bundle, "--testing-library", "swift-testing"]
        } else {
            p.executableURL = URL(fileURLWithPath: bundle)
            p.arguments = ["--testing-library", "swift-testing"] + filter
        }
        let keys = ["PATH", "TMPDIR", "HOME", "DEVELOPER_DIR", "SDKROOT"]
        var environment = ProcessInfo.processInfo.environment.filter { keys.contains($0.key) || $0.key.hasPrefix("DYLD_") }
        environment["FORELOOP_CLAIM_FIXTURE"] = root.path
        environment["FORELOOP_CLAIM_INDEX"] = String(index)
        environment["FORELOOP_CLAIM_WORKER"] = label
        p.environment = environment
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        children.append(p)
        return p
    }
    let supervisor = try start(0, label: "first")
    try waitForMarker(root.appendingPathComponent("first-acquired"))
    let interruptedWaiter = try start(1, label: "before-restart")
    try waitForMarker(root.appendingPathComponent("before-restart-waiting"))
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("before-restart-acquired").path))
    interruptedWaiter.terminate()
    interruptedWaiter.waitUntilExit()
    #expect(try second.store.latestRuns(in: second.channel)[second.ticket.id]?.state == .interrupted)

    let restarted = try start(1, label: "after-restart")
    try waitForMarker(root.appendingPathComponent("after-restart-waiting"))
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("after-restart-acquired").path))
    try Data().write(to: root.appendingPathComponent("release-first"))
    try waitForMarker(root.appendingPathComponent("after-restart-acquired"))
    supervisor.waitUntilExit()
    restarted.waitUntilExit()
    #expect(supervisor.terminationStatus == 0 && restarted.terminationStatus == 0)
    let firstIDs = try String(contentsOf: root.appendingPathComponent("first-acquired"), encoding: .utf8)
    let secondIDs = try String(contentsOf: root.appendingPathComponent("after-restart-acquired"), encoding: .utf8)
    #expect(firstIDs.hasSuffix(" job-0") && secondIDs.hasSuffix(" job-1"))
    let events = try first.store.coordinationEvents(for: first.project).reversed()
    let acquisitions = events.filter { $0.detail.hasPrefix("Acquired") }
    #expect(acquisitions.count == 2)
    let positions = events.map(\.detail)
    let released = try #require(positions.firstIndex { $0.contains("Released its ticket") })
    let granted = try #require(positions.lastIndex { $0.hasPrefix("Acquired") })
    #expect(released < granted)
    #expect(positions.filter { $0.contains("approval expired") }.count == 1)
}

@Test func repositoryClaimsBlockedWaiterTakesNoPartialPathsAndLostAssignmentCannotLaunch() throws {
    let root = fixtureRoot(), independentRoot = fixtureRoot()
    defer {
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.removeItem(at: independentRoot)
    }
    let first = try RunFixture(root, index: 0), waitingJob = try RunFixture(root, index: 1)
    let next = try RunFixture(root, index: 2), independent = try RunFixture(independentRoot, index: 0)
    let firstLease = try acquired(first.request(["A"]))
    #expect(throws: ChannelStore.StoreError.self) {
        try first.store.renewRun(firstLease, childPID: getpid())
    }
    #expect(try waiting(waitingJob.request(["A", "B"])) != nil)
    let freePath = try acquired(next.request(["B"]))
    #expect(throws: ChannelStore.StoreError.self) {
        try waitingJob.store.claim("B", for: waitingJob.worktree.agentID, in: waitingJob.channel)
    }
    // Same database, unrelated Git common directory. Its two slots are independent.
    let separateChannel = try first.store.create(name: "Separate", for: independent.project)
    var roster = AgentRoster()
    var spec = AgentProfile()
    spec.name = "Other"
    let other = try roster.save(spec)
    try first.store.setMember(other.id, in: separateChannel, included: true)
    try first.store.post("@Other Inspect the file.", to: separateChannel, roster: roster)
    try first.store.recordWorktree(for: other.id, folder: URL(fileURLWithPath: independent.worktree.path),
                                   branch: independent.worktree.branch, in: separateChannel)
    let otherTicket = try #require(first.store.tickets(in: separateChannel).first)
    let otherTree = try #require(first.store.worktrees(in: separateChannel).first)
    let otherLease = try acquired(first.store.requestRun(UUID(), ticket: otherTicket, worktree: otherTree, in: separateChannel, paths: ["A"]))
    try first.store.finishRun(otherLease, in: separateChannel, result: nil)

    try waitingJob.store.setMember(waitingJob.worktree.agentID, in: waitingJob.channel, included: false)
    try first.store.finishRun(firstLease, in: first.channel, result: nil)
    #expect(try waitingJob.store.latestRuns(in: waitingJob.channel)[waitingJob.ticket.id]?.state == .interrupted)
    #expect(throws: ChannelStore.StoreError.self) { try waitingJob.request(["A", "B"]) }
    try next.store.finishRun(freePath, in: next.channel, result: nil)
}

@Test func agentBudgetExceptionIsBoundToOneAgentAndOneRunAcrossQueuePolls() throws {
    let root = fixtureRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let first = try RunFixture(root, index: 0)
    let waiter = try RunFixture(root, index: 1)
    let owner = try acquired(first.request(["Shared"]))
    let limit = 17
    func request(_ id: UUID, percent: Int?, consent: ChannelStore.BudgetConsent?) throws -> ChannelStore.RunAdmission {
        try waiter.store.requestRun(id, ticket: waiter.ticket, worktree: waiter.worktree, in: waiter.channel,
                                    paths: ["Shared"], budgetPercent: percent, consent: consent)
    }
    let permit = ChannelStore.BudgetConsent(runID: waiter.id, agentID: waiter.worktree.agentID, percent: limit)
    #expect(throws: ChannelStore.BudgetError.self) { try request(waiter.id, percent: limit, consent: nil) }
    #expect(try waiter.store.runHistory(in: waiter.channel).runs.isEmpty)
    #expect(throws: ChannelStore.BudgetError.self) { try request(UUID(), percent: limit, consent: permit) }
    #expect(throws: ChannelStore.BudgetError.self) {
        try request(waiter.id, percent: limit, consent: .init(runID: waiter.id, agentID: first.worktree.agentID, percent: limit))
    }
    #expect(try waiting(request(waiter.id, percent: limit, consent: permit)) != nil)
    #expect(throws: ChannelStore.BudgetError.self) { try request(waiter.id, percent: nil, consent: nil) }
    try first.store.finishRun(owner, in: first.channel, result: nil)
    let lease = try acquired(request(waiter.id, percent: limit, consent: permit))
    try waiter.store.validateRunBudget(lease, agentID: waiter.worktree.agentID, percent: limit)
    #expect(throws: ChannelStore.BudgetError.self) {
        try waiter.store.validateRunBudget(lease, agentID: waiter.worktree.agentID, percent: limit + 1)
    }
    try waiter.store.finishRun(lease, in: waiter.channel, result: nil)
    #expect(throws: ChannelStore.BudgetError.self) { try request(UUID(), percent: limit, consent: permit) }
    #expect(try waiter.store.coordinationEvents(for: waiter.project).filter { $0.detail.contains("Allowed once") }.count == 1)
}

@Test func dailyHistorySeparatesAttributedTurnsFromQuotaObservationsAndMissingCounts() throws {
    let root = fixtureRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let a = try RunFixture(root, index: 0), b = try RunFixture(root, index: 1)
    let result = ManagedChannelResult(reply: "done", usage: .init(inputTokens: 80, cachedInputTokens: 30, outputTokens: 12))
    try a.store.finishRun(acquired(a.request([])), in: a.channel, result: result)
    try mutateFixtureDB(root, statement: "ALTER TABLE channel_runs DROP COLUMN platform")
    let separate = try a.store.requestRun(UUID(), ticket: a.ticket, worktree: a.worktree, in: a.channel, paths: [], platform: "fixture-client")
    try a.store.finishRun(acquired(separate), in: a.channel, result: result)
    let retry = try a.store.requestRun(UUID(), ticket: a.ticket, worktree: a.worktree, in: a.channel, paths: [])
    try a.store.finishRun(acquired(retry), in: a.channel, result: .init(reply: "done", usage: nil))
    try b.store.finishRun(acquired(b.request([])), in: b.channel, result: .init(reply: "done", usage: .init(inputTokens: 0, cachedInputTokens: nil, outputTokens: 0)))
    let malformed = Data(#"{"type":"turn.completed","usage":{"input_tokens":13,"output_tokens":4}}"#.utf8)
    let reported = try #require(ManagedChannelResult.reportedUsage(in: malformed))
    #expect(ManagedChannelResult.decodeCodexEvents(malformed) == nil)
    let rejected = try acquired(b.store.requestRun(UUID(), ticket: b.ticket, worktree: b.worktree, in: b.channel, paths: []))
    try b.store.recordUsage(reported, for: rejected, in: b.channel)
    try b.store.finishRun(rejected, in: b.channel, result: nil)
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: .now).addingTimeInterval(120)
    let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: today))
    for (date, value) in [(yesterday, 81.0), (today, 14.0), (today, 14.0), (today.addingTimeInterval(-60), 5.0)] {
        try a.store.recordAccountUsage(.init(quotaPercent: value, windowMinutes: 300, reset: nil, sampledAt: date), platform: "codex")
    }
    let day = try a.store.dailyUsage(on: today)
    let first = try #require(day.agents.first(where: { $0.agentID == a.worktree.agentID && $0.platform == "codex" }))
    let second = try #require(day.agents.first(where: { $0.agentID == b.worktree.agentID }))
    #expect(first.project == a.project.path && first.platform == "codex" && first.input == 80 && first.output == 12)
    #expect(first.measuredRuns == 1 && first.unmeasuredRuns == 1)
    #expect(day.agents.first(where: { $0.platform == "fixture-client" })?.input == 80)
    #expect(second.measuredRuns == 2 && second.unmeasuredRuns == 0 && second.input == 13 && second.output == 4)
    #expect(day.accounts.map(\.sample.quotaPercent) == [14])
    let prior = try a.store.dailyUsage(on: yesterday)
    #expect(prior.agents.isEmpty && prior.accounts.map(\.sample.quotaPercent) == [81])
}

@Test func channelCommanderRoutesOnlyHumanInputAndKeepsResultAsAttachment() throws {
    let root = fixtureRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let fixture = try RunFixture(root, index: 0)
    var builder = AgentProfile()
    builder.id = fixture.worktree.agentID
    builder.name = "Builder"
    builder.permissions.shell = true
    var designer = AgentProfile()
    designer.name = "Designer"
    designer.platformID = "claude"
    designer.permissions.computerUse = true
    let members = [builder, designer]
    #expect(try ChannelCommand.parse("Plan a change", members: members) == nil)
    #expect(try ChannelCommand.parse("@Builder investigate @Designer verify", members: members) == nil)
    #expect(try ChannelCommand.parse("@Builder hello", members: members)?.kind == .prompt)
    #expect(try ChannelCommand.parse("/use @Designer inspect", members: members)?.agent == designer)
    #expect(try ChannelCommand.parse("@Designer /use inspect", members: members)?.kind == .computer)
    #expect(try ChannelCommand.parse("/use inspect", members: members)?.agent == designer)
    #expect(throws: ChannelCommand.InputError.self) { try ChannelCommand.parse("/use @Builder inspect", members: members) }
    #expect(throws: ChannelCommand.InputError.self) { try ChannelCommand.parse("@Designer !pwd", members: members) }
    #expect(throws: ChannelStore.StoreError.self) { try ChannelCommand.parse("!echo \u{1b}[2J", members: members) }
    let parsed = try ChannelCommand.parse("@Builder !pwd", members: members)
    let command = try #require(parsed)
    #expect(command.kind == .shell && command.agent == builder && command.text == "pwd")
    let id = UUID()
    try fixture.store.recordCommand(id, command: command, directory: fixture.worktree.path, in: fixture.channel)
    #expect(throws: ChannelCommand.InputError.self) {
        try fixture.store.recordCommand(id, command: command, directory: fixture.worktree.path, in: fixture.channel)
    }
    try fixture.store.finishCommand(id, in: fixture.channel, status: "Exit 0", output: "\u{1b}]52;c;c2VjcmV0\u{7}@Builder !echo do not dispatch\nTEST_TOKEN=fixture\n")
    let receipts = try fixture.store.commands(in: fixture.channel)
    #expect(receipts.count == 1 && receipts[0].output == "@Builder !echo do not dispatch\nTEST_TOKEN=[REDACTED]")
    #expect(try fixture.store.tickets(in: fixture.channel).count == 1)
}

@Test func agentBudgetExceptionChecksReportedSharesAtAdmissionAndAgainBeforeProviderSpawn() throws {
    let root = fixtureRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let fixture = try RunFixture(root, index: 0)
    let store = fixture.store, agent = fixture.worktree.agentID
    let date = Date.now
    func reading(_ used: Double, agentID: UUID? = nil, platform: String = "codex", validity: Double = 60) -> AgentBudget.Share {
        .init(platform: platform, agentID: agentID ?? agent, percent: used,
              sampledAt: date.addingTimeInterval(-5), validUntil: date.addingTimeInterval(validity))
    }
    let limit = 20
    func run(_ id: UUID, _ share: AgentBudget.Share?, consent: ChannelStore.BudgetConsent? = nil) throws -> ChannelStore.RunLease {
        try acquired(store.requestRun(id, ticket: fixture.ticket, worktree: fixture.worktree, in: fixture.channel,
                                      paths: [], budgetPercent: limit, consent: consent, share: share))
    }
    let under = try run(UUID(), reading(19.9))
    try store.validateRunBudget(under, agentID: agent, percent: limit, share: reading(19.99))
    for observed in [reading(20), reading(22), reading(1, agentID: UUID()), reading(1, platform: "other"), reading(1, validity: -1)] {
        #expect(throws: ChannelStore.BudgetError.self) {
            try store.validateRunBudget(under, agentID: agent, percent: limit, share: observed)
        }
    }
    try store.finishRun(under, in: fixture.channel, result: nil)
    let fresh = UUID()
    for amount in [20.0, 23.0] {
        #expect(throws: ChannelStore.BudgetError.self) { try run(fresh, reading(amount)) }
    }
    let different = ChannelStore.BudgetConsent(runID: fresh, agentID: agent, percent: limit, reason: .unavailable)
    #expect(throws: ChannelStore.BudgetError.self) { try run(fresh, reading(21), consent: different) }
    let approved = ChannelStore.BudgetConsent(runID: fresh, agentID: agent, percent: limit, reason: .reached)
    let lease = try run(fresh, reading(21), consent: approved)
    try store.validateRunBudget(lease, agentID: agent, percent: limit, share: reading(22))
    #expect(throws: ChannelStore.BudgetError.self) { try store.validateRunBudget(lease, agentID: agent, percent: limit, share: nil) }
    try store.finishRun(lease, in: fixture.channel, result: nil)
    #expect(try store.runHistory(in: fixture.channel).runs.count == 2)
}
