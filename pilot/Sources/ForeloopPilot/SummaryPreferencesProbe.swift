import AppKit
import ForeloopCore
import GhosttyTerminal

@MainActor
private final class SummaryProbeMenu: NSObject {
    let mode: SessionSummaryMode

    init(_ mode: SessionSummaryMode) { self.mode = mode }

    @objc func tracking(_ notification: Notification) {
        guard let menu = notification.object as? NSMenu, menu.item(withTitle: mode.title) != nil else { return }
        perform(#selector(selectOption(_:)), with: menu, afterDelay: 0.05, inModes: [.eventTracking, .default])
    }

    @objc private func selectOption(_ menu: NSMenu) {
        menu.cancelTracking()
        if let item = menu.items.firstIndex(where: { $0.title == mode.title }) { menu.performActionForItem(at: item) }
    }
}

extension TerminalInteractionProbe {
    /// Exercise the actual close paths using disposable agent processes and no provider accounts.
    func checkSummaryPreferences(capture: (String) throws -> Void) async throws {
        guard let codex = model.spaces.first(where: { $0.id == "codex" }),
              let claude = model.spaces.first(where: { $0.id == "claude" }),
              let archive = model.summaryArchiveDirectory,
              archive.deletingLastPathComponent().path == directory.path else { throw Failure("Missing isolated summary state") }
        let project = directory.appendingPathComponent("Orchard")
        let outside = directory.appendingPathComponent("Outside")
        let calls = directory.appendingPathComponent("calls")
        for folder in [project, outside] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false) }
        // Never put a real provider on a probe's automatic path.
        for runtime in [codex, claude] {
            let cli = directory.appendingPathComponent("fixture-" + runtime.id)
            try """
                #!/bin/sh
                set -eu
                base=$(/usr/bin/dirname "$0")
                case "$*" in
                  "") printf '\\033[2J\\033[H'; printf '%s\\n' "$(basename "$PWD") ready" "All 12 tests passed. Share the test report." "TEST_TOKEN=fixture-value"
                      while IFS= read -r line; do [ "$line" != finish ] || exit 0; done ;;
                  "login status") echo 'Logged in using ChatGPT' >&2 ;;
                  "--restricted --safe-mode auth status --json")
                      if [ -f "$base/no-plan" ]; then echo '{"loggedIn":true,"authMethod":"api_key"}'
                      else echo '{"loggedIn":true,"authMethod":"claude.ai"}'; fi ;;
                  exec*|*"--print"*)
                      input=$(/bin/cat)
                      case "$input" in *fixture-value*) exit 22 ;; *"ready"*) ;; *) exit 23 ;; esac
                      case "$input" in *"Outside ready"*) from=Outside ;; *) from=Orchard ;; esac
                      echo "\(runtime.id) $from" >> "$base/calls"
                      if [ -f "$base/hold" ]; then /bin/sleep 2; fi
                      case "$*" in
                        exec*) printf '%s\\n' '{"type":"item.completed","item":{"type":"agent_message","text":"Codex fixture."}}' '{"type":"turn.completed"}' ;;
                        *"--no-session-persistence"*"--strict-mcp-config"*) echo '{"type":"result","subtype":"success","is_error":false,"result":"Claude fixture."}' ;;
                        *) exit 24 ;;
                      esac ;;
                  *) exit 25 ;;
                esac
                """.write(to: cli, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
            runtime.updateResolution(CLIResolution(binaryPath: cli.path))
        }
        let controls = ProbeControls(window: window)
        func launched(_ space: SpaceRuntime, at folder: URL) async throws -> UUID {
            model.selectSpace(id: space.id)
            guard space.resolution.binaryPath == directory.appendingPathComponent("fixture-" + space.id).path else {
                throw Failure("Fixture resolution changed")
            }
            model.launchPane(in: space, overrideArguments: [], directory: folder.path)
            guard let tab = space.activeTabID, let pane = space.activePane else { throw Failure("No fixture tab") }
            try await wait(for: "Fixture agent did not mount") {
                SessionSummaryOffer.excerpt(for: pane).contains(folder.lastPathComponent + " ready")
            }
            return tab
        }
        func confirm(_ allow: Bool = true) throws {
            guard let confirmation = model.confirmation else { throw Failure("Expected a confirmation") }
            model.answerConfirmation(confirmation.id, allow: allow)
        }
        func choose(_ mode: SessionSummaryMode) async throws {
            let observer = SummaryProbeMenu(mode)
            NotificationCenter.default.addObserver(observer, selector: #selector(SummaryProbeMenu.tracking(_:)),
                                                   name: NSMenu.didBeginTrackingNotification, object: nil)
            defer { NotificationCenter.default.removeObserver(observer) }
            try await controls.press(InterfaceLanguage.text("Session summaries"))
        }
        func snapshot(_ name: String) async throws {
            try await Task.sleep(for: .milliseconds(350))
            try capture(name)
        }
        func closed(_ runtime: SpaceRuntime, _ tab: UUID) throws {
            try require(!runtime.tabs.contains { $0.id == tab } && model.workspaceSheet == nil &&
                        model.sessionSummaries.current == nil, "Summary held up the close")
        }

        window.makeKeyAndOrderFront(nil)
        window.setContentSize(NSSize(width: 1440, height: 900))
        model.selectLayout(.severance)
        model.openProject(project, in: "shell")
        try require(model.sessionSummaryMode == .ask, "First launch must ask")
        let first = try await launched(codex, at: outside)
        let second = try await launched(codex, at: project)
        model.closeTab(first)
        try await wait(for: "Missing first offer") { model.workspaceSheet == .sessionSummary }
        await ProbeControls.exposeNativeHierarchy()
        try await controls.press(InterfaceLanguage.text("Keep Session"))
        try require(codex.tabs.count == 2 && model.workspaceSheet == nil, "Cancelled close affected a session")
        model.closeTab(first)
        try require(model.confirmation == nil, "Closing an agent asked twice")
        try await wait(for: "Missing initial offer") { model.workspaceSheet == .sessionSummary }
        await ProbeControls.exposeNativeHierarchy()
        try await snapshot("summary-ask")
        guard let offer = model.sessionSummaries.current, offer.project == nil, offer.excerpt.contains("Outside ready"),
              !offer.excerpt.contains("fixture-value") else { throw Failure("Captured the wrong tab or raw input") }
        try await choose(.off)
        try await snapshot("summary-off")
        try await choose(.agentPlan)
        try await snapshot("summary-opt-in")
        try await controls.press(InterfaceLanguage.text("Apply and Close"))
        try closed(codex, first)
        try require(codex.activeTabID == second && model.sessionSummaryMode == .agentPlan, "Lost the other tab or preference")
        model.closeActivePane()
        try confirm()
        try closed(codex, second)
        let third = try await launched(claude, at: project)
        guard let state = claude.activePane?.state, state.paste(text: "finish"), state.sendKey(.enter) else {
            throw Failure("Could not end the agent fixture")
        }
        // Agent PTYs keep their output visible after exit until the user dismisses the terminal.
        try await wait(for: "The fixture did not exit") { model.quitInventory().agents.isEmpty }
        if !claude.tabs.isEmpty {
            try await snapshot("summary-exited")
            try await sendShortcut("\r", keyCode: 36, modifiers: [])
        }
        try await wait(for: "Could not dismiss the finished tab") { claude.tabs.isEmpty }
        try closed(claude, third)
        try await wait(for: "Background generation did not finish") { !model.sessionSummaries.isGenerating }
        let expected = "codex Outside\ncodex Orchard\nclaude Orchard\n"
        guard try String(contentsOf: calls, encoding: .utf8) == expected,
              try ProjectMemory.notes(in: project).count == 2,
              try FileManager.default.contentsOfDirectory(atPath: archive.path).count == 1,
              !FileManager.default.fileExists(atPath: outside.appendingPathComponent("NOW.md").path) else {
            throw Failure("Incorrect destination, agent or number of summaries")
        }
        try Data().write(to: directory.appendingPathComponent("no-plan"))
        let failed = try await launched(claude, at: project)
        model.closeTab(failed)
        try confirm()
        try closed(claude, failed)
        try await wait(for: "An unsupported account did not stop") {
            !model.sessionSummaries.isGenerating && model.sessionSummaries.notice != nil
        }
        model.sessionSummaries.notice = nil
        window.setContentSize(WorkspaceView.minimumWindowSize)
        model.openSettings()
        try await snapshot("summary-settings")
        try require(model.sessionSummaryMode == .agentPlan, "Opening Settings lost the preference")
        try await choose(.off)
        try require(model.sessionSummaryMode == .off, "Off was not selected")
        try await choose(.agentPlan)
        try await snapshot("summary-consent")
        try confirm(false)
        try require(model.sessionSummaryMode == .off, "Cancelled consent changed the preference")
        model.closeFloatingWindow(.settings)
        let fourth = try await launched(codex, at: project)
        try require(model.summaryOffers(codex.panes, in: codex).isEmpty, "Off still captured the agent")
        model.closeTab(fourth)
        try confirm()
        try closed(codex, fourth)
        guard !model.sessionSummaries.isGenerating, try String(contentsOf: calls, encoding: .utf8) == expected,
              try ProjectMemory.notes(in: project).count == 2 else { throw Failure("Declining or disabling caused a write or plan turn") }
        try "Verified close cancellation, background tab, natural exit, plan consent, persistence, automatic Codex and Claude fixtures, local archive, rejected API login and Off.\n"
            .write(to: directory.appendingPathComponent("summary-preferences.txt"), atomically: true, encoding: .utf8)
        if ProcessInfo.processInfo.arguments.contains("--probe-on-device-summary") {
            model.openSettings()
            try await choose(.onDevice)
            try confirm()
            model.closeFloatingWindow(.settings)
            try require(model.sessionSummaryMode == .onDevice, "On-device approval was not saved")
            let local = try await launched(claude, at: project)
            model.removeSpace(id: claude.id)
            try confirm()
            try closed(claude, local)
            let end = ContinuousClock.now + .seconds(45)
            while model.sessionSummaries.isGenerating, ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(200)) }
            let notes = try ProjectMemory.notes(in: project)
            guard notes.count == 3, notes.contains(where: {
                let text = $0.markdown.lowercased()
                return text.contains("report") && text.contains("test") && (text.contains("12") || text.contains("twelve")) &&
                    !text.contains("report shared") && !text.contains("shared the test report")
            }),
                  try String(contentsOf: calls, encoding: .utf8) == expected else { throw Failure("Missing on-device Space summary") }
            try "Closed a Space. Apple Intelligence summarized the fixture on this Mac and no plan CLI ran.\n"
                .write(to: directory.appendingPathComponent("summary-automatic-local.txt"), atomically: true, encoding: .utf8)
        }
        if ProcessInfo.processInfo.arguments.contains("--probe-summary-quit") {
            try require(model.setSessionSummaryMode(.agentPlan), "Could not select fixture plan")
            _ = try await launched(codex, at: project)
            _ = try await launched(codex, at: outside)
            try Data().write(to: directory.appendingPathComponent("hold"))
            NSApp.terminate(nil)
            try await wait(for: "No normal quit confirmation") { model.confirmation != nil }
            try confirm()
            try await wait(for: "Quit did not wait for the pending summaries") { model.sessionSummaries.isFinishingQuit }
            try await snapshot("summary-quit")
            try await Task.sleep(for: .seconds(12))
            throw Failure("Quit did not resume")
        }
    }
}
