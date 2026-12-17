@testable import ForeloopCore
import Darwin
import Foundation
import Testing

/// Runs a Shell on a terminal of its own, as a tab does.
private func shell(_ arguments: [String], typing text: String = "", relay: String? = nil,
                   afterPrompt marker: URL? = nil, until ready: (QuitProcessCensus) -> Bool) async throws -> QuitProcessCensus {
    let process = Process()
    let input = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
    process.arguments = ["-q", "/dev/null"] + arguments
    process.environment = ProcessInfo.processInfo.environment.merging(["TERM": "xterm"]) { $1 }
    process.standardInput = input
    process.standardOutput = FileHandle.nullDevice
    try process.run()
    defer { process.terminate() }
    input.fileHandleForWriting.write(Data(text.utf8))
    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
    if let marker {
        while !FileManager.default.fileExists(atPath: marker.path), .now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(FileManager.default.fileExists(atPath: marker.path), "Bash did not return to its prompt")
    }
    var census = QuitProcessCensus(relay: relay)
    while !ready(census), .now < deadline {
        try await Task.sleep(for: .milliseconds(10))
        census = QuitProcessCensus(relay: relay)
    }
    return census
}

private extension QuitProcessCensus {
    var commands: [String] { busyShells(excluding: []).values.map(\.command) }
}

/// One at a time, so that an idle Shell one test sees is its own.
@Suite(.serialized, .timeLimit(.minutes(1))) struct BusyShellTests {
    @Test func aBusyShellNamesTheCommandItRuns() async throws {
        let wanted = "sleep 41"
        let census = try await shell(["/bin/sh", "-c", "/bin/sleep 41; :"]) { $0.commands.contains(wanted) }
        #expect(census.commands.contains(wanted))
    }

    /// `exec vim` replaces the Shell, so nothing runs under it, and it is still work a close would end.
    @Test func aProgramThatReplacedItsShellIsBusy() async throws {
        let census = try await shell(["/bin/sh", "-c", "exec /bin/sleep 42"]) { $0.commands.contains("sleep 42") }
        #expect(census.commands.contains("sleep 42"))
    }

    /// Perl stands in for a shell Foreloop does not know, such as pwsh, elvish or xonsh.
    @Test func aShellForeloopDoesNotKnowIsBusy() async throws {
        let census = try await shell(["/usr/bin/perl", "-e", #"system("/bin/sleep", "43"); 1"#]) { census in
            census.commands.contains { $0.contains("43") }
        }
        #expect(census.commands.contains { $0.contains("43") })
    }

    /// `top` runs as root, as a command after sudo does, and macOS tells other users less about it.
    @Test(arguments: ["/usr/bin/top; :", "exec /usr/bin/top"]) func aProgramThatRunsAsRootIsBusy(_ command: String) async throws {
        let census = try await shell(["/bin/sh", "-c", command]) { $0.commands.contains("top") }
        #expect(census.commands.contains("top"))
    }

    /// Each waits at its prompt. macOS's own bash has no prompt marks for the engine to read.
    @Test(arguments: [["/bin/bash", "--norc", "-i"], ["/bin/zsh", "-f", "-i"], ["/bin/sh", "-c", "exec -l /bin/bash --norc -i"]])
    func anIdleShellIsNotBusy(_ arguments: [String]) async throws {
        // The Shell of the case before this one can take a moment to end.
        while !QuitProcessCensus().idleShells.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        let census = try await shell(arguments) { !$0.idleShells.isEmpty }
        #expect(census.idleShells.count == 1 && census.idleWithoutPromptMarks == (arguments[0] == "/bin/zsh" ? 0 : 1))
    }

    /// A job at the prompt is work too, and the census says nothing is in front of the Shell.
    @Test func aJobBehindThePromptIsBusyButNotInFront() async throws {
        // Read only after Bash has launched the job and returned to its prompt. During fork/exec
        // a census can see the new command line alongside the previous process group.
        let marker = URL.temporaryDirectory.appendingPathComponent("foreloop-prompt-\(UUID())")
        defer { try? FileManager.default.removeItem(at: marker) }
        let quoted = "'" + marker.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let setup = "ready_file=\(quoted); PROMPT_COMMAND=': > \"$ready_file\"'; /bin/sleep 44 &\n"
        let census = try await shell(["/bin/bash", "--norc", "-i"], typing: setup, afterPrompt: marker) {
            $0.commands.contains("sleep 44")
        }
        #expect(census.busyShells(excluding: []).values.contains(.init(command: "sleep 44", inFront: false, shellOnly: false)))
    }

    /// Programs such as an agent or a multiplexer open terminals of their own. Those are not panes.
    @Test func aTerminalInsideAPaneIsNotAnotherPane() async throws {
        let census = try await shell(["/usr/bin/script", "-q", "/dev/null", "/bin/sleep", "45"]) { $0.commands.contains { $0.contains("45") } }
        #expect(census.commands.filter { $0.contains("45") } == ["script -q /dev/null /bin/sleep 45"])
    }

    /// Capturing command output puts Foreloop itself between the pane and its Shell. `script` stands in for it here: it
    /// holds the pane's terminal and runs the Shell on another.
    @Test func aShellWhoseOutputIsCapturedIsIdleAtItsPrompt() async throws {
        while !QuitProcessCensus().idleShells.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        let relay = "/usr/bin/script"
        let idle = try await shell([relay, "-q", "/dev/null", "/bin/zsh", "-f", "-i"], relay: relay) { !$0.idleShells.isEmpty }
        #expect(idle.idleShells.values.map { $0 } == ["zsh"] && idle.commands.isEmpty)
        let busy = try await shell([relay, "-q", "/dev/null", "/bin/sh", "-c", "/bin/sleep 46; :"], relay: relay) { $0.commands.contains("sleep 46") }
        #expect(busy.commands.filter { $0.contains("46") } == ["sleep 46"])
    }

    @Test func aLongCommandIsShortenedAndHidesKeys() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "read line", "deploy", "--token=" + "sk-ant-" + String(repeating: "a", count: 40), String(repeating: "b", count: 60)]
        process.standardInput = Pipe()
        try process.run()
        defer { process.terminate() }
        let line = try #require(QuitProcessCensus.commandLine(of: process.processIdentifier))
        #expect(line.hasPrefix("sh -c read line deploy") && line.count <= 48 && !line.contains("sk-ant-"))
    }
}
