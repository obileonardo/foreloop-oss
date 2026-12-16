import AppKit
import Carbon
import Foundation

extension QuitRecoveryProbe {
    /// A closed process can leave a visible terminal, and closing the last window can destroy one.
    /// Exercise both through the live PTY and the window's own close button.
    func checkQuitEdge(_ phase: String, window: NSWindow) async throws {
        guard let agent = model.spaces.first(where: { $0.id == "codex" }) else { throw EdgeError("Missing fixture Space") }
        model.startSpace(id: agent.id)
        model.selectSpace(id: agent.id)
        let started = directory.appendingPathComponent("codex.\(phase).started")
        try await edgeWait("Fixture process did not start") { FileManager.default.fileExists(atPath: started.path) }
        guard let pane = agent.activePane, model.quitInventory().agents.contains(where: { $0.id == pane.id }) else {
            throw EdgeError("The live fixture was missing from the quit question")
        }
        if phase == "system-quit" {
            try "Sent the test app a quit event carrying the restart reason.".write(
                to: directory.appendingPathComponent("edge-system-quit.txt"), atomically: true, encoding: .utf8)
            try quitForRestart()
            return
        }
        let report: String
        if phase == "ended" {
            guard pane.state.paste(text: "fixture-exit"), pane.state.sendKey(.enter) else { throw EdgeError("Could not exit the fixture") }
            try await edgeWait("Finished fixture still counted as running") { model.quitInventory().agents.isEmpty }
            guard pane.state.surface != nil, agent.activePane?.id == pane.id else { throw EdgeError("Expected held-open scrollback") }
            report = "The fixture process ended while its terminal stayed open. Quit offered its scrollback for an optional summary."
        } else {
            guard let button = window.standardWindowButton(.closeButton) else { throw EdgeError("No standard close button") }
            button.performClick(nil)
            try await edgeWait("Closing the window did not ask before ending the live terminal") {
                model.confirmation?.title == "Quit Foreloop?" && NSApp.windows.contains { $0.isVisible && $0.openModal != nil }
            }
            guard let question = model.confirmation else { throw EdgeError("Missing close-window question") }
            model.answerConfirmation(question.id, allow: false)
            guard pane.state.paste(text: "checkpoint"), pane.state.sendKey(.enter) else { throw EdgeError("Cancel lost its terminal") }
            let reply = directory.appendingPathComponent("codex.\(phase).alive")
            try await edgeWait("The same agent did not answer after cancelling the close button") {
                guard let original = try? Data(contentsOf: started), let active = try? Data(contentsOf: reply) else { return false }
                return original == active
            }
            model.setConfirmQuitWithSessions(false)
            report = "The red close button asked before quitting. Cancel kept the original agent PID and terminal input."
        }
        try report.write(to: directory.appendingPathComponent("edge-\(phase).txt"), atomically: true, encoding: .utf8)
        NSApp.terminate(nil)
        try await skipSessionSummaries(1)
    }

    /// Addresses only this disposable app. No event goes to loginwindow or to the system.
    func quitForRestart() throws {
        let quit = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEQuitApplication),
                                          targetDescriptor: NSAppleEventDescriptor(processIdentifier: getpid()),
                                          returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        quit.setParam(NSAppleEventDescriptor(enumCode: OSType(kAERestart)), forKeyword: AEKeyword(kAEQuitReason))
        _ = try quit.sendEvent(options: [.noReply, .neverInteract], timeout: 2)
    }

    private func edgeWait(_ failure: String, until ready: () -> Bool) async throws {
        for _ in 0..<75 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(80))
        }
        throw EdgeError(failure)
    }

    private struct EdgeError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
