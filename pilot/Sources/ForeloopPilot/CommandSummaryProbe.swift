import AppKit
import ForeloopCore
import GhosttyTerminal

extension TerminalInteractionProbe {
    func checkCommandSummaries(capture: (String) throws -> Void) async throws {
        let controls = ProbeControls(window: window)
        let planTrial = ProcessInfo.processInfo.arguments.contains("--probe-signed-in-summary")
        let observer = directory.appendingPathComponent("plan-observer")
        let excerpt = "Orchard ran 12 parser tests. All 12 passed. The test report still needs review."
        if planTrial {
            guard FileManager.default.isExecutableFile(atPath: observer.path) else {
                throw Failure("Copy pilot/scripts/probe-summary-plan.py to plan-observer in the probe directory before running the signed-in trial")
            }
            try (SessionSummaryGenerator.instructions + "\n\nTerminal excerpt follows.\n" + excerpt)
                .write(to: directory.appendingPathComponent("expected-request.txt"), atomically: true, encoding: .utf8)
        }
        let project = directory.appendingPathComponent("Command Summary Fixture")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let cli = project.appendingPathComponent("fixture-agent")
        try """
            #!/bin/sh
            case "$1" in
            login) printf '%s\\n' 'Logged in using ChatGPT' >&2 ;;
            exec)
                /bin/cat >/dev/null
                printf '%s\\n' '{"type":"item.completed","item":{"type":"agent_message","text":"The fixture completed the terminal review."}}' '{"type":"turn.completed"}'
                ;;
            *) printf 'Summary fixture agent ready.\\n'
               while IFS= read -r line; do printf '%s\\n' "$line" >> fixture-agent-input.txt; done ;;
            esac
            """.write(to: cli, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
        // This probe runs with the review bundle's isolated settings and a local provider fixture.
        model.openProject(project, in: "shell")
        guard let shellSpace = model.spaces.first(where: { $0.id == "shell" }),
              let codex = model.spaces.first(where: { $0.id == "codex" }) else { throw Failure("Fixture Spaces are missing") }
        let priorResolution = codex.resolution
        codex.updateResolution(CLIResolution(binaryPath: cli.path))
        defer { codex.updateResolution(priorResolution) }
        model.setCommandOutputCapture(true)
        var profile = ShellProfile()
        profile.name = "Command fixture"
        profile.workingDirectory = project.path
        profile.environment = ["ZDOTDIR": project.path]
        try "PROMPT='FIXTURE_READY> '\n".write(to: project.appendingPathComponent(".zshrc"), atomically: true, encoding: .utf8)
        model.launchPane(in: shellSpace, directory: project.path, profile: profile)
        guard let pane = shellSpace.activePane else { throw Failure("Missing capture-enabled shell") }
        func screen(_ state: TerminalViewState) -> String {
            guard let grid = state.surfaceSize, grid.columns > 0, grid.rows > 0 else { return "" }
            return state.surface?.readCells(0...(Int(grid.rows) * Int(grid.columns) - 1), columns: Int(grid.columns), viewport: true)?.text ?? ""
        }
        try await wait(for: "The capture-enabled prompt did not mount") { screen(pane.state).contains("FIXTURE_READY>") }
        try "Card fixture output\nFIXTURE_TOKEN=sensitive-fixture-only\n".write(to: project.appendingPathComponent("card-output.txt"),
                                                                               atomically: true, encoding: .utf8)
        let command = "test -t 0 && test -t 1 && /bin/cat card-output.txt; /bin/zsh -fc 'exit 7'"
        try require(pane.state.paste(text: command) && pane.state.sendKey(.enter), "Couldn’t run the fixture command")
        try await wait(for: "The real PTY did not return the command, output and exit code") {
            model.commandCards[pane.id]?.contains(where: { $0.command == command && $0.status == 7 && $0.output == "Card fixture output\nFIXTURE_TOKEN=[REDACTED]" }) == true
        }
        try require(pane.state.lastCommandExitCode == 7, "Ghostty lost its native completion reporting")
        model.selectLayout(.severance)
        window.setContentSize(NSSize(width: 1024, height: 680))
        model.openCommandActivity()
        try await wait(for: "The card dialog did not open") { model.workspaceSheet == .commandActivity && window.openModal != nil }
        try await Task.sleep(for: .milliseconds(250))
        try capture("command-output-cards")
        guard let card = model.commandCards[pane.id]?.last else { throw Failure("Missing completed card") }
        model.rerunCommandCard(card)
        guard let rerun = model.confirmation, rerun.message.contains(card.directory), rerun.message.contains(card.command) else {
            throw Failure("Rerun did not present its command and original working directory")
        }
        model.answerConfirmation(rerun.id, allow: true)
        try await wait(for: "The approved rerun did not produce output in a separate pane") {
            guard let other = shellSpace.activePane, other.id != pane.id else { return false }
            return screen(other.state).contains("Card fixture output")
        }
        model.workspaceSheet = nil

        model.selectSpace(id: "codex")
        model.launchPane(in: codex, overrideArguments: [], directory: project.path)
        guard let agent = codex.activePane else { throw Failure("Fixture agent did not start") }
        try await wait(for: "Fixture agent did not draw its output") { screen(agent.state).contains("Summary fixture agent ready.") }
        try await checkCardDelivery(card, sourcePane: pane, agent: codex, original: agent, project: project, capture: capture)
        model.closeActivePane()
        guard let close = model.confirmation else { throw Failure("Close confirmation missing") }
        model.answerConfirmation(close.id, allow: true)
        try await wait(for: "Summary offer did not open") { model.workspaceSheet == .sessionSummary }
        guard let offer = model.sessionSummaries.current, offer.excerpt.contains("Summary fixture agent ready.") else {
            throw Failure("The summary did not include the closing agent's own output")
        }
        try await Task.sleep(for: .milliseconds(250))
        try capture("session-summary-offer")
        if planTrial {
            try replaceSummaryEditor(try await controls.element("summary.excerpt"), with: excerpt)
            codex.updateResolution(CLIResolution(binaryPath: observer.path))
        }
        try await controls.press("Codex plan")
        _ = try await controls.element("Generating sends this excerpt to Codex and uses a turn on your ChatGPT plan.")
        if planTrial { try capture("signed-in-summary-excerpt") }
        try await controls.press("Generate")
        if planTrial {
            let receipt = directory.appendingPathComponent("provider-receipt.json")
            let deadline = ContinuousClock.now + .seconds(95)
            while !FileManager.default.fileExists(atPath: receipt.path), ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(250))
            }
        }
        _ = try await controls.element("Save and Close")
        try capture("session-summary-review")
        let field = try await controls.element("summary.draft")
        let value = field.responds(to: NSSelectorFromString("accessibilityValue")) ? field.value(forKey: "accessibilityValue") : nil
        let generated = (field as? NSTextView)?.string ?? (value as? String) ?? (value as? NSAttributedString)?.string
        guard let generated, planTrial ? (generated.contains("12") || generated.localizedCaseInsensitiveContains("twelve")) &&
                generated.localizedCaseInsensitiveContains("report") : generated.contains("The fixture completed the terminal review.") else {
            throw Failure("The editable summary did not contain the provider's draft")
        }
        let reviewed = generated + "\n\nReviewer edit: inspect the test report."
        try replaceSummaryEditor(field, with: reviewed)
        if planTrial { try capture("signed-in-summary-edited") }
        try await controls.press("Save and Close")
        try await wait(for: "Saving did not close the agent pane") { !codex.panes.contains(where: { $0.id == agent.id }) }
        let now = try String(contentsOf: project.appendingPathComponent("NOW.md"), encoding: .utf8)
        let saved = try ProjectMemory.notes(in: project)
        guard now.components(separatedBy: reviewed).count == 2, saved.count == 1,
              saved.first?.markdown.components(separatedBy: reviewed).count == 2 else {
            throw Failure("Reviewed memory and status did not match the fixture draft")
        }
        codex.updateResolution(CLIResolution(binaryPath: cli.path))
        model.selectSpace(id: "codex")
        model.launchPane(in: codex, overrideArguments: [], directory: project.path)
        guard let secondAgent = codex.activePane else { throw Failure("Missing second fixture agent") }
        try await wait(for: "Second fixture agent did not draw its prompt") { screen(secondAgent.state).contains("Summary fixture agent ready.") }
        if planTrial { codex.updateResolution(CLIResolution(binaryPath: observer.path)) }
        model.closeActivePane()
        guard let anotherClose = model.confirmation else { throw Failure("Missing second close action") }
        model.answerConfirmation(anotherClose.id, allow: true)
        try await controls.press("Keep Session")
        try require(codex.panes.contains { $0.id == secondAgent.id }, "Keep Session ended the current agent")
        model.closeActivePane()
        guard let lastClose = model.confirmation else { throw Failure("Missing final close action") }
        model.answerConfirmation(lastClose.id, allow: true)
        try await controls.press("Skip")
        try await wait(for: "Skip did not close the second agent") { !codex.panes.contains(where: { $0.id == secondAgent.id }) }
        let afterSkip = try ProjectMemory.notes(in: project)
        guard afterSkip.count == 1, afterSkip.first?.markdown == saved.first?.markdown,
              try String(contentsOf: project.appendingPathComponent("NOW.md"), encoding: .utf8) == now else {
            throw Failure("Skipping changed saved project memory or NOW.md")
        }
        if planTrial {
            let attempts = try String(contentsOf: directory.appendingPathComponent("exec-attempts.txt"), encoding: .utf8)
            guard attempts == "exec\n" else { throw Failure("More than one provider exec was attempted") }
            try ("The signed review app submitted only the synthetic Orchard excerpt to the Codex plan. The generated draft included the test count and pending report. One edit was saved exactly once to the memory note and NOW.md. Keep Session and Skip spent zero additional turns and preserved both files byte for byte.\n\nGenerated draft:\n\(generated)\n\nReviewed draft:\n\(reviewed)\n")
                .write(to: directory.appendingPathComponent("signed-in-summary-report.txt"), atomically: true, encoding: .utf8)
            return
        }
        try "Real zsh command, output, exit status and Ghostty completion passed. An approved rerun produced output in a separate pane. Command-card review showed the redacted multiline packet and exact live agent pane. Cancel and a stale target were inert. Approval staged a byte-for-byte draft at the reviewed pane, with no input delivered to the fixture. Generate used the closing agent’s own excerpt with a local Codex-compatible fixture. Editing the generated draft and saving wrote the reviewed text to memory and NOW.md. Keep Session retained the second session. Skip ended it without adding memory.\n"
            .write(to: directory.appendingPathComponent("command-summary-report.txt"), atomically: true, encoding: .utf8)
        if ProcessInfo.processInfo.arguments.contains("--probe-on-device-summary") {
            let source = "Orchard ran 12 parser tests. All 12 parser tests passed. The only remaining task is to share the test report."
            let response = try await SessionSummaryGenerator.generate(source, provider: .local, codex: nil)
            let lower = response.lowercased()
            guard (lower.contains("12") || lower.contains("twelve")), lower.contains("report"), lower.contains("test") else {
                throw Failure("On-device summary omitted fixture facts")
            }
            let report = "Apple Intelligence generated a summary of synthetic input on this Mac. The response preserved the test count and pending report.\n\n" + response + "\n"
            try report.write(to: directory.appendingPathComponent("on-device-summary-report.txt"), atomically: true, encoding: .utf8)
        }
    }

    private func replaceSummaryEditor(_ field: NSObject, with text: String) throws {
        if let editor = field as? NSTextView {
            window.makeFirstResponder(editor)
            editor.selectAll(nil)
            editor.insertText(text, replacementRange: editor.selectedRange())
        } else if field.responds(to: NSSelectorFromString("setAccessibilityValue:")) {
            field.setValue(text, forKey: "accessibilityValue")
        } else {
            throw Failure("The summary editor could not be edited")
        }
    }
}

extension TerminalInteractionProbe {
    private func checkCardDelivery(_ card: CommandOutputCard, sourcePane: TerminalPane, agent: SpaceRuntime,
                                   original: TerminalPane, project: URL, capture: (String) throws -> Void) async throws {
        let controls = ProbeControls(window: window)
        let recorded = project.appendingPathComponent("fixture-agent-input.txt")
        guard let target = model.commandCardTarget(in: agent), target.id == original.id, let originalTab = agent.activeTab,
              let shell = model.spaces.first(where: { $0.id == "shell" }),
              let sourceTab = shell.tabs.first(where: { $0.layout.paneIDs.contains(sourcePane.id) }) else {
            throw Failure("Missing live command-card destination")
        }
        model.selectSpace(id: "shell")
        model.selectTab(sourceTab.id)
        window.setContentSize(NSSize(width: 1440, height: 900))
        model.openCommandActivity()
        try await controls.press("CommandCard-" + card.id.uuidString)
        for action in ["Copy", "Share command card", "Rerun…", "Send to Agent"] { _ = try await controls.element(action) }
        try capture("command-output-card-expanded")

        try await controls.press("Send to Agent")
        _ = try await controls.element(target.label)
        _ = try await controls.element("Stage Draft")
        guard let pending = model.commandCardReview, pending.target == target, pending.card.text == card.text,
              pending.card.text.contains("FIXTURE_TOKEN=[REDACTED]"), !pending.card.text.contains("sensitive-fixture-only") else {
            throw Failure("Delivery review changed the destination or redacted packet")
        }
        try capture("command-card-destination-review")
        try await controls.press("Cancel")
        try require(model.workspaceSheet == .commandActivity && model.activeSpaceID == "shell",
                    "Cancel switched Spaces or left a delivery pending")
        model.reviewCommandCard(card, for: target)
        model.launchPane(in: agent, overrideArguments: [], directory: project.path)
        try await wait(for: "Second fixture pane did not start") { model.commandCardTarget(in: agent).map { $0.id != target.id } == true }
        guard let replacement = agent.activeTab else { throw Failure("Missing replacement tab") }
        try await controls.press("Stage Draft")
        _ = try await controls.element("This pane changed or its agent ended. Choose a running pane again.")
        try require(model.workspaceSheet == .commandCardDelivery && model.activeSpaceID == "shell", "A changed target was accepted")
        try await controls.press("Cancel")

        agent.selectTab(originalTab.id)
        model.reviewCommandCard(card, for: target)
        try await controls.press("Stage Draft")
        guard model.activeSpace === agent, let staged = model.activeCommandCardDraft, staged.staged,
              staged.target == target, staged.card.text == card.text else { throw Failure("The reviewed destination did not receive its draft") }
        try await controls.press("Review Draft")
        _ = try await controls.element("Copy Draft")
        let board = NSPasteboard(name: .init("ForeloopCardFixture-" + UUID().uuidString))
        defer { board.releaseGlobally() }
        try require(model.copyCommandCardDraft(to: board) && board.string(forType: .string) == card.text,
                    "The staged multiline draft did not copy exactly")
        try await controls.press("Close")
        try await controls.press("Dismiss command card draft")
        guard !FileManager.default.fileExists(atPath: recorded.path) else { throw Failure("Staging or copying unexpectedly submitted agent input") }
        // Prove the fixture really detects a submitted line after the no-input assertion.
        try require(original.state.paste(text: "delivery-detector-ready") && original.state.sendKey(.enter), "Input detector unavailable")
        try await wait(for: "The fixture did not observe the explicit verification line") {
            (try? String(contentsOf: recorded, encoding: .utf8)) == "delivery-detector-ready\n"
        }

        model.selectTab(replacement.id)
        model.closeActivePane()
        if let close = model.confirmation { model.answerConfirmation(close.id, allow: true) }
        try await controls.press("Skip")
        model.selectTab(originalTab.id)
        window.setContentSize(NSSize(width: 1024, height: 680))
    }
}
