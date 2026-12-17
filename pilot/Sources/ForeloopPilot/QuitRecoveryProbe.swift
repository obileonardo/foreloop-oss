import AppKit
import ForeloopCore
import GhosttyTerminal

/// One launch in the quit / reopen regression. The external runner verifies actual exits and launches the next process.
@MainActor
struct QuitRecoveryProbe {
    let model: PilotModel
    let directory: URL
    let photograph: (NSWindow, String) throws -> Void
    private let fixtureSpaces = ["codex", "gemini"]

    func run() async throws {
        let arguments = ProcessInfo.processInfo.arguments
        guard let start = arguments.firstIndex(of: "--probe-quit-recovery"), arguments.count > start + 3,
              let layout = WorkspaceLayout(rawValue: arguments[start + 2]),
              let preset = LookPreset(rawValue: arguments[start + 3]),
              let window = model.spaces.first(where: { $0.id == "shell" })?.terminalState?.attachedPlatformView?.window else {
            throw Failure("Missing quit probe arguments or workspace window")
        }
        let phase = arguments[start + 1]
        let fixtureBin = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).deletingLastPathComponent().appendingPathComponent("bin")
        for id in fixtureSpaces {
            guard model.spaces.first(where: { $0.id == id })?.resolution.binaryPath == fixtureBin.appendingPathComponent(id).path else {
                throw Failure("The \(id) binary is not the isolated fixture")
            }
        }
        if !arguments.contains("--probe-background") { window.makeKeyAndOrderFront(nil) }
        window.setFrame(NSRect(origin: window.frame.origin, size: NSSize(width: 1440, height: 900)), display: true)
        if phase == "return" {
            try await checkConversations(window, bin: fixtureBin)
        } else if phase == "recover" {
            try await checkInterruption(window, restart: preset == .paperStudio)
        } else if phase == "clean" {
            guard model.pendingQuitRecovery == nil, model.confirmation == nil, model.previousShellOutput.isEmpty,
                  model.spaces.filter(\.isRunning).map(\.id) == ["shell"] else { throw Failure("Stale recovery state on clean launch") }
            guard let expected = ShellWorkspaceSnapshot.read(from: directory.appendingPathComponent("expected-shell.json")),
                  let shell = model.spaces.first(where: { $0.id == "shell" }), shell.tabs == expected.tabs else {
                throw Failure("The saved Shell split did not return with its folder")
            }
            model.setRestoreShellWorkspace(false)
            model.saveWorkspaceSnapshot()
            guard contents("ShellWorkspace.json") == nil else { throw Failure("Restoration opt-out was ignored") }
            try write("Clean launch verified.", at: "clean.txt")
            try quitKey(in: window)
        } else if phase == "reopen" {
            guard model.workspaceLayout == layout, model.look.preset == preset else { throw Failure("The saved layout or Look changed on reopen") }
            try await checkReopened(window, restart: preset == .paperStudio)
        } else {
            model.selectLook(preset)
            model.selectLayout(layout)
            guard let shell = model.spaces.first(where: { $0.id == "shell" }) else { throw Failure("Missing Shell") }
            try await wait("The initial idle Shell did not attach") { shell.terminalState?.surface != nil }
            switch phase {
            case "talk": try await prepareConversations(bin: fixtureBin)
            case "interrupt": try await prepareInterruption(shell, retain: preset == .paperStudio)
            case "active": try await checkQuit(shell, window: window)
            case "busy": try await checkBusyShell(shell, window: window)
            case "window-close", "ended", "system-quit": try await checkQuitEdge(phase, window: window)
            case "idle":
                guard shell.panes.count == 1, model.spaces.filter(\.isRunning).map(\.id) == ["shell"],
                      window.openModal == nil else { throw Failure("Idle launch contained another session or modal") }
                try write("Idle Shell ready for Command-Q.\n", at: "idle-requested.txt")
                try quitKey(in: window)
            default: throw Failure("Unknown quit probe phase")
            }
        }
        // A real quit exits the process before this point. The runner also independently bounds each launch.
        try await Task.sleep(for: .seconds(4))
        throw Failure("\(phase) remained open after Quit\(window.openModal == nil ? "" : " with a modal"). \(model.confirmation?.message ?? "No question")")
    }

    private func prepareInterruption(_ shell: SpaceRuntime, retain: Bool) async throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let sources = root.appendingPathComponent("Sources")
        guard model.terminalSettings.restoresWorkspace, !model.terminalSettings.retainsShellOutput,
              let agent = model.spaces.first(where: { $0.id == "codex" }) else { throw Failure("Unexpected recovery defaults") }
        model.setCommandOutputCapture(true)
        if retain { model.setRetainShellOutput(true) }
        model.launchPane(in: shell, directory: sources.path)
        try await wait("Shell tab did not mount") { shell.tabs.count == 2 && shell.terminalState?.surface != nil }
        model.splitPane(.right)
        guard let pane = shell.activePane, shell.panes.count == 3 else { throw Failure("Missing Shell split") }
        try await wait("Shell prompt missing") {
            guard let grid = pane.state.surfaceSize, grid.columns > 0, grid.rows > 0 else { return false }
            return pane.state.surface?.readCells(0...(Int(grid.rows) * Int(grid.columns) - 1),
                                                 columns: Int(grid.columns), viewport: true)?.text.contains("FIXTURE_READY>") == true
        }
        guard pane.state.paste(text: "/bin/cat check.txt"), pane.state.sendKey(.enter) else { throw Failure("Cannot run fixture") }
        try await wait("Missing command card") { model.commandCards[pane.id]?.last?.output.contains("Focus restored") == true }
        try write(pane.id.uuidString, at: "output-pane.txt")
        guard pane.state.paste(text: "unsent-draft") else { throw Failure("Missing draft") }
        model.startSpace(id: "codex", workingDirectory: root.appendingPathComponent("Agents").path)
        model.selectSpace(id: "codex")
        try await wait("Agent fixture did not mount") { agent.terminalState?.surface != nil }
        model.splitPane(.below)
        try await wait("Both fixture processes must be running") { model.quitInventory().agents.count == 2 && agent.tabs.count == 1 }
        model.selectSpace(id: "shell")
        let wanted = ShellWorkspaceSnapshot(runtime: shell, spaceID: "shell")
        try wanted.write(to: directory.appendingPathComponent("expected-shell.json"))
        try ShellWorkspaceSnapshot(runtime: agent, spaceID: "codex").write(to: directory.appendingPathComponent("expected-agent.json"))
        try await wait("Live checkpoint missing before interruption") {
            guard let record = try? QuitRecovery.read(from: directory.appendingPathComponent("QuitRecovery.json")),
                  let saved = ShellWorkspaceSnapshot.read(from: directory.appendingPathComponent("ShellWorkspace.json")) else { return false }
            return record.sessions.count == 2 && record.sessions.allSatisfy { $0.interrupted == true && !$0.mayContinue }
                && record.layouts?["codex"]?.tabs == agent.tabs && saved.tabs == wanted.tabs
                && (!retain || contents("ShellRecoveryOutput.json")?.contains("Focus restored") == true)
        }
        try write("Ready for the runner to interrupt this test process.", at: "ready.txt")
        try await Task.sleep(for: .seconds(30))
        throw Failure("Runner did not interrupt the app")
    }

    private func checkInterruption(_ window: NSWindow, restart: Bool) async throws {
        guard let expected = ShellWorkspaceSnapshot.read(from: directory.appendingPathComponent("expected-shell.json")),
              let original = ShellWorkspaceSnapshot.read(from: directory.appendingPathComponent("expected-agent.json")),
              let shell = model.spaces.first(where: { $0.id == "shell" }), let pane = shell.activePane,
              (restart ? shell.tabs == expected.tabs && shell.activeTabID == expected.selectedTabID
                       : shell.tabs == Array(expected.tabs.prefix(1))),
              let agent = model.spaces.first(where: { $0.id == "codex" }), !agent.isRunning else {
            throw Failure("Unexpected agent start or Shell layout after interruption")
        }
        try await wait("Missing interruption notice") {
            model.confirmation?.message.contains("closed unexpectedly") == true && window.openModal != nil
        }
        try await capture(window, name: "interrupted")
        window.setFrame(NSRect(origin: window.frame.origin, size: NSSize(width: 1024, height: 680)), display: true)
        try await Task.sleep(for: .milliseconds(300))
        try photograph(window, "interrupted-compact")
        guard !agent.isRunning, model.confirmation?.message.contains("Start fresh: Codex (2).") == true else { throw Failure("Unexpected agent continuation") }
        if restart {
            try await press("Restart Sessions", in: window)
            try await wait("Missing folder did not offer Retry") { model.confirmation?.confirmTitle == "Retry" && !agent.isRunning }
            try write("Folder needed.", at: "retry.txt")
            try await wait("Fixture folder not restored") { contents("available.txt") != nil }
            try await press("Retry", in: window)
            try await wait("Agent split not recovered") {
                agent.tabs == original.tabs && agent.activeTabID == original.selectedTabID && model.quitInventory().agents.count == 2
            }
        } else {
            try await press("Dismiss", in: window)
        }
        try await wait("Recovery notice still present") { model.confirmation == nil && window.openModal == nil }
        model.selectSpace(id: "shell")
        try await wait("Missing Shell after interruption") { pane.state.surface != nil }
        if restart {
            guard let owner = shell.panes.first(where: { $0.id.uuidString == contents("output-pane.txt") }),
                  model.previousShellOutput.count == 1,
                  let output = model.previousShellOutput[owner.id], output.contains("Focus restored"),
                  output.contains("[REDACTED]"), !output.contains("private-fixture"), !output.contains("unsent-draft") else {
                throw Failure("Wrong restored output")
            }
            model.focusPane(owner.id)
            guard shell.activePane?.id == owner.id else { throw Failure("Cannot inspect restored output in the original pane") }
            // This explicit selection supersedes the selection before the crash.
            try ShellWorkspaceSnapshot(runtime: shell, spaceID: "shell").write(to: directory.appendingPathComponent("expected-shell.json"))
        } else if !model.previousShellOutput.isEmpty || agent.isRunning { throw Failure("Dismiss or output privacy failed") }
        model.openCommandActivity()
        try await wait("Missing Command Activity") { window.openModal != nil }
        try await Task.sleep(for: .milliseconds(300))
        try photograph(window, "activity-compact")
        window.setFrame(NSRect(origin: window.frame.origin, size: NSSize(width: 1440, height: 900)), display: true)
        try await capture(window, name: "activity")
        model.workspaceSheet = nil
        try await wait("Could not close Command Activity") { window.openModal == nil }
        model.setRetainShellOutput(false)
        guard model.previousShellOutput.isEmpty, contents("ShellRecoveryOutput.json") == nil else { throw Failure("Retention opt-out failed") }
        for child in agent.panes {
            guard child.state.paste(text: "fixture-exit"), child.state.sendKey(.enter) else { throw Failure("Cannot end fixture") }
        }
        try await wait("Finished fixtures still appear in the checkpoint") {
            model.quitInventory().agents.isEmpty && contents("QuitRecovery.json") == nil
        }
        try write("Recovery verified.", at: "recovered.txt")
        try quitKey(in: window)
        if restart { try await skipSessionSummaries(2) }
    }

    private func checkBusyShell(_ shell: SpaceRuntime, window: NSWindow) async throws {
        guard let terminal = shell.terminalState, terminal.paste(text: "/bin/sleep 90"), terminal.sendKey(.enter) else {
            throw Failure("The Shell could not start the foreground job")
        }
        try await wait("The foreground Shell job was missing from the quit inventory") { model.quitInventory().jobs == 1 }
        try quitKey(in: window)
        try await wait("Command-Q did not name the running Shell job") {
            model.confirmation?.title == "Quit Foreloop?" && model.confirmation?.message.contains("one Shell job") == true && window.openModal != nil
        }
        guard window.performKeyEquivalent(with: try event("\u{1b}", code: 53, in: window)) else { throw Failure("Escape did not reach the quit question") }
        try await wait("Escape did not cancel while retaining the Shell job") { window.openModal == nil && model.quitInventory().jobs == 1 }
        guard terminal.sendKey(.c, modifiers: .ctrl) else { throw Failure("Could not interrupt the fixture job") }
        try await wait("The interrupted job still appeared in the quit inventory") { model.quitInventory().jobs == 0 }
        try write("The foreground Shell job was named. Escape preserved it. Control-C returned to an idle Shell.\n", at: "busy-verified.txt")
        try quitKey(in: window)
    }

    private func checkQuit(_ shell: SpaceRuntime, window: NSWindow) async throws {
        let workingFolder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Sources", isDirectory: true)
        model.setRestoreShellWorkspace(true)
        model.openProject(workingFolder, in: "shell")
        try await wait("The second Shell tab did not open") { shell.tabs.count == 2 && shell.terminalState?.surface != nil }
        model.splitPane(.right)
        try await wait("The Shell split did not attach") { shell.activeTab?.layout.paneIDs.count == 2 && shell.terminalState?.surface != nil }
        for id in fixtureSpaces {
            guard let runtime = model.spaces.first(where: { $0.id == id }), !runtime.isRunning else { throw Failure("Unexpected initial \(id) session") }
            model.selectSpace(id: id)
            let folder = id == "codex" ? workingFolder : workingFolder.deletingLastPathComponent()
            model.startSpace(id: id, workingDirectory: folder.path)
            try await wait("\(id) fixture did not reach its PTY") { runtime.terminalState?.surface != nil && self.contents("\(id).active.started") != nil }
            guard let paneID = runtime.activePane?.id else { throw Failure("Missing \(id) fixture pane") }
            try write(paneID.uuidString, at: "\(id).pane")
        }
        model.selectSpace(id: "shell")
        let before = ShellWorkspaceSnapshot(runtime: shell, spaceID: "shell")
        try before.write(to: directory.appendingPathComponent("expected-shell.json"))
        let inventory = model.quitInventory()
        try write("Live sessions: \(inventory.agents.map(\.spaceID).joined(separator: ", ")); Shell jobs: \(inventory.jobs)\n", at: "quit-census.txt")
        guard Set(inventory.agents.map(\.spaceID)) == Set(fixtureSpaces) else { throw Failure("The product quit inventory missed a fixture. See quit-census.txt") }
        try quitKey(in: window)
        try await wait("Command-Q did not open a confirmation") { model.confirmation != nil && window.openModal != nil }
        guard let question = model.confirmation, question.title == "Quit Foreloop?", question.confirmTitle == "Quit", question.returnCancels,
              ["Codex", "Gemini"].allSatisfy({ question.message.localizedCaseInsensitiveContains($0) }) else {
            throw Failure("The question did not name both running fixtures with Cancel as default")
        }
        try await capture(window, name: "quit")
        guard window.performKeyEquivalent(with: try event("\r", code: 36, in: window)) else { throw Failure("Return did not reach the confirmation") }
        try await wait("Return failed to cancel Quit") { model.confirmation == nil && window.openModal == nil }
        for id in fixtureSpaces {
            model.selectSpace(id: id)
            guard let terminal = model.activeSpace.terminalState, terminal.paste(text: "checkpoint"), terminal.sendKey(.enter) else {
                throw Failure("\(id) could not receive input after Cancel")
            }
            try await wait("The original \(id) process did not answer after Cancel") {
                guard let original = self.contents("\(id).active.started"), let reply = self.contents("\(id).active.alive") else { return false }
                return original == reply
            }
        }
        model.selectSpace(id: "shell")
        try quitKey(in: window)
        try await wait("The second Command-Q did not reopen the question") { model.confirmation != nil && window.openModal != nil }
        guard let confirmation = model.confirmation else { throw Failure("Missing quit confirmation") }
        try write("Command-Q asked. Return cancelled. Both original fixture processes answered. Quit selected.\n", at: "active-confirmed.txt")
        try await press(confirmation.confirmTitle, in: window)
        try await skipSessionSummaries(fixtureSpaces.count)
    }

    private func checkReopened(_ window: NSWindow, restart: Bool) async throws {
        guard let saved = ShellWorkspaceSnapshot.read(from: directory.appendingPathComponent("expected-shell.json")),
              let shell = model.spaces.first(where: { $0.id == "shell" }),
              shell.tabs.map(\.id) == saved.tabs.map(\.id), shell.activeTabID == saved.selectedTabID,
              shell.tabs.map(\.layout.paneIDs) == saved.tabs.map(\.layout.paneIDs),
              shell.panes.map(\.id) == saved.panes.map(\.id),
              model.spaces.filter({ $0.id != "shell" }).allSatisfy({ !$0.isRunning }) else {
            throw Failure("Shell tabs or split panes changed, or an agent restarted automatically")
        }
        try await wait("The reopened workspace did not present its notice") { model.confirmation?.title == "Previous sessions" && window.openModal != nil }
        guard let notice = model.confirmation, notice.message.contains("\(shell.panes.count) Shell panes reopened"),
              ["Codex", "Gemini"].allSatisfy({ notice.message.localizedCaseInsensitiveContains($0) }) else {
            throw Failure("The reopen notice did not report the restored Shell count and both ended fixture sessions")
        }
        try await capture(window, name: "reopen")
        if restart {
            try await press(notice.confirmTitle, in: window)
            try await wait("The explicit restart did not start the two fixture processes") {
                fixtureSpaces.allSatisfy { id in
                    guard let previous = contents("\(id).active.started"), let restarted = contents("\(id).reopen.started") else { return false }
                    return previous != restarted && model.spaces.first(where: { $0.id == id })?.activePane?.id.uuidString == contents("\(id).pane")
                }
            }
            model.setConfirmQuitWithSessions(false)
        } else {
            try await press("Dismiss", in: window)
        }
        try await wait("The reopen notice remained visible") { window.openModal == nil }
        model.selectSpace(id: "shell")
        guard let terminal = shell.terminalState else { throw Failure("No restored Shell") }
        try await wait("The restored Shell did not attach") { terminal.surface != nil }
        guard terminal.paste(text: "pwd -P > \"$FORELOOP_QUIT_PROOF/reopened-directory.txt\""), terminal.sendKey(.enter) else {
            throw Failure("The restored Shell could not run pwd")
        }
        guard let selected = shell.activePane?.id, let expected = saved.panes.first(where: { $0.id == selected })?.directory,
              URL(fileURLWithPath: expected).lastPathComponent == "Sources" else { throw Failure("Missing saved working directory") }
        try await wait("The new Shell process did not open in its saved working directory") {
            guard let actual = contents("reopened-directory.txt") else { return false }
            var savedInfo = stat(), actualInfo = stat()
            return stat(expected, &savedInfo) == 0 && stat(actual, &actualInfo) == 0 &&
                savedInfo.st_dev == actualInfo.st_dev && savedInfo.st_ino == actualInfo.st_ino
        }
        let action = restart ? "Explicitly restarted both fixture agents and turned off quit confirmation." : "Dismissed the notice and left both agents stopped."
        try write("Reopened with original tab and split IDs and a fresh Shell in the saved directory. " + action + "\n", at: "reopen-verified.txt")
        try quitKey(in: window)
        if restart { try await skipSessionSummaries(fixtureSpaces.count) }
    }

    func skipSessionSummaries(_ count: Int) async throws {
        var seen = Set<UUID>()
        for _ in 0..<count {
            try await wait("The closing session did not offer its summary") {
                guard let id = model.sessionSummaries.current?.id else { return false }
                return model.workspaceSheet == .sessionSummary && !seen.contains(id)
            }
            guard let offer = model.sessionSummaries.current else { throw Failure("Missing close summary") }
            seen.insert(offer.id)
            model.finishCurrentSummary()
        }
    }

    private func quitKey(in window: NSWindow) throws {
        // Run through AppKit's normal event dispatch so the menu, terminal and app delegate see a real Quit request.
        NSApp.postEvent(try event("q", code: 12, modifiers: .command, in: window), atStart: false)
    }

    private func event(_ text: String, code: UInt16, modifiers: NSEvent.ModifierFlags = [], in window: NSWindow) throws -> NSEvent {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                           context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) else {
            throw Failure("Could not construct native key event")
        }
        return event
    }

    func press(_ name: String, in window: NSWindow) async throws {
        await ProbeControls.exposeNativeHierarchy()
        func value(_ node: NSObject, _ key: String) -> Any? {
            node.responds(to: NSSelectorFromString(key)) ? node.value(forKey: key) : nil
        }
        func find(_ node: NSObject, depth: Int) -> NSObject? {
            guard depth < 80 else { return nil }
            if value(node, "accessibilityRole") as? String == "AXButton",
               ["accessibilityLabel", "accessibilityTitle"].contains(where: { (value(node, $0) as? String)?.caseInsensitiveCompare(name) == .orderedSame }) { return node }
            for child in value(node, "accessibilityChildren") as? [NSObject] ?? [] {
                if let found = find(child, depth: depth + 1) { return found }
            }
            return nil
        }
        guard let root = window.contentView, let button = find(root, depth: 0),
              button.responds(to: NSSelectorFromString("accessibilityPerformPress")) else { throw Failure("The visible \(name) button was missing") }
        _ = button.value(forKey: "accessibilityPerformPress")
    }

    func capture(_ window: NSWindow, name: String) async throws {
        try await Task.sleep(for: .milliseconds(250))
        guard window.frame.size == NSSize(width: 1440, height: 900) else { throw Failure("Unexpected full window frame") }
        // Stage Manager can scale a WindowServer capture into its sidebar. Capture the workspace's actual AppKit view.
        try photograph(window, name)
    }

    func write(_ text: String, at name: String) throws {
        try text.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    func contents(_ name: String) -> String? {
        guard let text = try? String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8), !text.isEmpty else { return nil }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func wait(_ message: String, until ready: () -> Bool) async throws {
        for _ in 0..<60 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw Failure(message)
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }
}
