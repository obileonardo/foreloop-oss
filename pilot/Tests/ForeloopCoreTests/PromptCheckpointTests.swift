import Darwin
@testable import ForeloopCore
import Foundation
import os
import Testing

private struct RequestFixture {
    let base = URL.temporaryDirectory.appendingPathComponent("foreloop-request-\(UUID())", isDirectory: true)
    let root: URL
    let project: RegisteredProject
    let versions: ProjectVersions

    init() throws {
        root = base.appendingPathComponent("work", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var registry = ProjectRegistry()
        let entry = registry.register(root)
        project = try #require(entry)
        versions = ProjectVersions(storage: base.appendingPathComponent("archive", isDirectory: true))
        try write("first")
    }

    func write(_ text: String, to name: String = "source") throws {
        try Data(text.utf8).write(to: root.appendingPathComponent(name))
    }

    /// What going back to a checkpoint would change.
    func changes(since checkpoint: ProjectVersions.Checkpoint) throws -> [String] {
        try versions.review(project: project, id: checkpoint.id).changes.map { $0.path + " " + $0.excerpt }
    }

    static func now() -> Int {
        var time = timespec()
        clock_gettime(CLOCK_REALTIME, &time)
        return PromptCheckpoint.nanoseconds(time)
    }
}

/// Runs `step` at each point where a capture asks whether the request has been sent.
private final class Sent: Sendable {
    private let calls = OSAllocatedUnfairLock(initialState: 0)
    private let time = OSAllocatedUnfairLock<Int?>(initialState: nil)
    private let step: @Sendable (Int) -> Void
    init(_ step: @escaping @Sendable (Int) -> Void) { self.step = step }
    func send() { time.withLock { $0 = RequestFixture.now() } }
    func callAsFunction() -> Int? {
        step(calls.withLock { $0 += 1; return $0 })
        return time.withLock { $0 }
    }
}

@Test func fastRequestKeepsItsRestorePoint() async throws {
    let f = try RequestFixture()
    defer { try? FileManager.default.removeItem(at: f.base) }
    for index in 0..<300 { try f.write("file \(index)", to: "source-\(index)") }
    // Pasted and sent before the capture could possibly finish.
    let point = PromptCheckpoint(project: f.project, versions: f.versions)
    point.send()
    let saved = try await point.checkpoint()
    #expect(saved.count == 301)
    try f.write("agent")
    #expect(try f.changes(since: saved) == ["source - agent\n+ first"])
}

@Test func agentEditDuringCaptureLeavesTheEarlierContents() throws {
    let f = try RequestFixture()
    defer { try? FileManager.default.removeItem(at: f.base) }
    let box = OSAllocatedUnfairLock<Sent?>(initialState: nil)
    let sent = Sent { call in
        if call == 1 { box.withLock { $0 }?.send() }
        // Everything is read. The request went out earlier, so this can only be the agent.
        if call == 2 { try? f.write("agent") }
    }
    box.withLock { $0 = sent }
    let saved = try f.versions.capture(project: f.project, reason: .prompt) { sent() }
    #expect(try f.changes(since: saved) == ["source - agent\n+ first"])
}

@Test(arguments: ["edit", "add", "remove"])
func changeBeforeReadingIsNeverSavedAsTheStartingPoint(_ change: String) throws {
    let f = try RequestFixture()
    defer { try? FileManager.default.removeItem(at: f.base) }
    try f.write("second", to: "other")
    let time = RequestFixture.now()
    switch change {
    case "edit": try f.write("agent")
    case "add": try f.write("agent", to: "new")
    default: try FileManager.default.removeItem(at: f.root.appendingPathComponent("other"))
    }
    #expect(throws: PromptCheckpoint.TooLate.self) {
        try f.versions.capture(project: f.project, reason: .prompt) { time }
    }
    #expect(try f.versions.history(project: f.project).isEmpty)
}

@Test func earlierEditDuringCaptureIsNotMixedIn() throws {
    let f = try RequestFixture()
    defer { try? FileManager.default.removeItem(at: f.base) }
    let box = OSAllocatedUnfairLock<Sent?>(initialState: nil)
    let sent = Sent { call in
        // Saved by the person or another agent after it was read and before Return.
        if call == 2 {
            try? f.write("edited")
            box.withLock { $0 }?.send()
        }
    }
    box.withLock { $0 = sent }
    #expect(throws: ProjectVersions.Failure.stale) {
        try f.versions.capture(project: f.project, reason: .prompt) { sent() }
    }
    // The next try reads the edit, which predates the request.
    let saved = try f.versions.capture(project: f.project, reason: .prompt) { sent() }
    try f.write("agent")
    #expect(try f.changes(since: saved) == ["source - agent\n+ edited"])
}

@Test func requestWaitsForAnotherPanesCapture() async throws {
    let f = try RequestFixture()
    defer { try? FileManager.default.removeItem(at: f.base) }
    let (held, holding) = AsyncStream<Void>.makeStream()
    let other = Task.detached {
        try f.versions.withArchive(f.project) { _ in
            holding.finish()
            Thread.sleep(forTimeInterval: 0.3)
        }
    }
    for await _ in held {}
    let point = PromptCheckpoint(project: f.project, versions: f.versions)
    point.send()
    _ = try await point.checkpoint()
    try await other.value
}

@Test func failedDraftGetsOneMoreTryWhenSent() async throws {
    let f = try RequestFixture()
    defer { try? FileManager.default.removeItem(at: f.base) }
    let archive = f.versions.storage.path
    try FileManager.default.createDirectory(atPath: archive, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
    let unsent = PromptCheckpoint(project: f.project, versions: f.versions)
    let blocked = await #expect(throws: PromptCheckpoint.Missed.self) { try await unsent.checkpoint() }
    #expect(blocked?.passing == false)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: archive)
    unsent.send()
    #expect(try await unsent.checkpoint().count == 1)
}

@Test func cancelledDraftDoesNotRetryWhenSent() async throws {
    let f = try RequestFixture()
    defer { try? FileManager.default.removeItem(at: f.base) }
    // Keep capture from finishing before cancel, even if the caller is descheduled.
    let cancelled = try f.versions.withArchive(f.project) { _ in
        let draft = PromptCheckpoint(project: f.project, versions: f.versions)
        draft.cancel()
        return draft
    }
    cancelled.send()
    await #expect(throws: PromptCheckpoint.Missed.self) { try await cancelled.checkpoint() }
    #expect(try f.versions.history(project: f.project).isEmpty)
}

@Test func restorePointReachesEveryPartOfItsRequest() throws {
    let f = try RequestFixture()
    defer { try? FileManager.default.removeItem(at: f.base) }
    let store = ChannelStore(url: f.base.appendingPathComponent("Tasks.sqlite"))
    let turn = UUID(), other = UUID(), version = UUID()
    let request = "Check the first response. Review the files."
    try store.recordTasks([request], in: f.project, turn: turn, state: .working)
    try store.recordTasks(["Something else"], in: f.project, turn: other, state: .working)
    try store.splitTurn(turn, in: f.project, original: request, proposal: ["Check the first response.", "Review the files."])
    try store.link(version, toTurn: turn, in: f.project)
    try store.link(UUID(), toTurn: turn, in: f.project)
    let tasks = try store.projectTasks(in: f.project)
    #expect(tasks.filter { $0.turn == turn }.map(\.version) == [version, version])
    #expect(tasks.first { $0.turn == other }?.version == nil)
}

@Test func menuChoicesAreNotRequests() {
    #expect(ProjectPrompt.isChoice("1. Yes, and don't ask again"))
    #expect(ProjectPrompt.isChoice("2) No"))
    #expect(!ProjectPrompt.isChoice("2026 figures need a chart"))
    #expect(!ProjectPrompt.isChoice("Fix the launch time"))
}
