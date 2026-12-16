import Darwin
@testable import ForeloopCore
import Foundation
import Testing

/// Starts a program the way a pane does: the terminal hands its command line to a shell that replaces itself.
@MainActor private func run(_ invocation: String, in tracker: QuitProcessTracker,
                            while live: (pid_t) throws -> Void = { _ in }) async throws -> Int32? {
    let pane = UUID()
    var ends = [Int32?]()
    tracker.watch(pane) { ends.append($0) }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = ["--noprofile", "--norc", "-c", "exec " + tracker.command(for: pane, invocation: invocation)]
    process.standardInput = FileHandle.nullDevice
    try process.run()
    defer { if process.isRunning { process.terminate() } }
    let deadline = ContinuousClock.now.advanced(by: .seconds(10))
    while tracker.pid(for: pane) == nil, .now < deadline { try await Task.sleep(for: .milliseconds(2)) }
    let pid = try #require(tracker.pid(for: pane))
    #expect(pid == process.processIdentifier)
    try live(pid)
    let exitDeadline = ContinuousClock.now.advanced(by: .seconds(10))
    while ends.isEmpty, .now < exitDeadline { try await Task.sleep(for: .milliseconds(2)) }
    try await Task.sleep(for: .milliseconds(30))
    #expect(ends.count == 1)
    #expect(!tracker.isLive(pid, paneID: pane))
    tracker.forget(pane)
    #expect(tracker.pid(for: pane) == nil)
    return try #require(ends.first)
}

@MainActor @Test func aProgramThatEndsReportsHow() async throws {
    let tracker = QuitProcessTracker()
    defer { tracker.finish() }
    #expect(try await run("/usr/bin/true", in: tracker) == 0)
    #expect(try await run("/bin/sh -c 'exit 3'", in: tracker) == 3)
    // Control-C reaches the program and the shell that waits for it.
    #expect(try await run("/bin/sh -c 'kill -INT $PPID; kill -INT $$'", in: tracker) == 130)
    // Killed before it could say anything.
    #expect(try await run("/bin/sleep 5", in: tracker) { kill($0, SIGKILL) } == nil)
}

@MainActor @Test func aRunningProgramStaysLiveUntilItEnds() async throws {
    let tracker = QuitProcessTracker()
    defer { tracker.finish() }
    let pane = UUID()
    var ended = false
    tracker.watch(pane) { _ in ended = true }
    let process = Process()
    let input = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = ["-c", "exec " + tracker.command(for: pane, invocation: "/bin/cat")]
    process.standardInput = input
    try process.run()
    defer { if process.isRunning { process.terminate() } }
    let deadline = ContinuousClock.now.advanced(by: .seconds(10))
    while tracker.pid(for: pane) == nil, .now < deadline { try await Task.sleep(for: .milliseconds(2)) }
    let pid = try #require(tracker.pid(for: pane))
    try await Task.sleep(for: .milliseconds(50))
    #expect(tracker.isLive(pid, paneID: pane) && !ended)
    // It ends when its input does, not on a timer that a busy Mac could overrun.
    try input.fileHandleForWriting.close()
    // Only now can cat exit. Scheduling delays before EOF must not spend its exit timeout.
    let exitDeadline = ContinuousClock.now.advanced(by: .seconds(10))
    while !ended, .now < exitDeadline { try await Task.sleep(for: .milliseconds(5)) }
    #expect(ended && !tracker.isLive(pid, paneID: pane))
}

@Test func outcomesReadAsFinishedOrFailed() {
    #expect(PaneOutcome(status: 0) == .finished)
    #expect(PaneOutcome(status: 130) == .finished)
    #expect(PaneOutcome(status: 1) == .failed)
    #expect(PaneOutcome(status: nil) == .failed)
    // A remote shell whose last command failed is still a normal end. A refused connection is not.
    #expect(PaneOutcome(status: 1, ssh: true) == .finished)
    #expect(PaneOutcome(status: 255, ssh: true) == .failed)
    let state = SiloTileState.resolve(installed: true, installing: false, tabs: 1, open: true, waiting: nil, failure: nil, ended: .failed)
    #expect(state.word == "Failed" && !state.isRunning && !state.needsAttention)
}
