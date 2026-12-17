import AppKit
import Carbon.HIToolbox
import ForeloopCore
import GhosttyTerminal
import QuickLookUI
import Vision

@MainActor
struct TerminalInteractionProbe {
    let model: PilotModel
    let shell: TerminalViewState
    let window: NSWindow
    let directory: URL

    func run() async throws {
        let workspace = directory.appendingPathComponent("terminal-check-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)

        try await sendShortcut("2", keyCode: kVK_ANSI_2)
        try require(model.activeSpaceID == "codex" && !shell.isSurfaceVisible, "Control-2 did not switch Spaces")
        try await sendShortcut("1", keyCode: kVK_ANSI_1)
        try await wait(for: "Control-1 did not restore the Shell and its keyboard focus") {
            model.activeSpaceID == "shell" && shell.isSurfaceVisible &&
                shell.attachedPlatformView.map { self.window.firstResponder === $0 } == true
        }
        try await sendShortcut("\\", keyCode: kVK_ANSI_Backslash, modifiers: .command)
        try await wait(for: "Command-Backslash did not hide the sidebar") { !model.showSidebar }
        try await sendShortcut("\\", keyCode: kVK_ANSI_Backslash, modifiers: .command)
        try await wait(for: "Command-Backslash did not restore the sidebar") { model.showSidebar }
        try await sendShortcut(",", keyCode: kVK_ANSI_Comma, modifiers: .command)
        try await wait(for: "Command-Comma did not open Settings") { model.showSettingsWindow }
        try await sendShortcut(",", keyCode: kVK_ANSI_Comma, modifiers: .command)
        try await wait(for: "Command-Comma did not close Settings") { !model.showSettingsWindow }
        try await sendShortcut(",", keyCode: kVK_ANSI_Comma, modifiers: [.shift, .command])
        try await wait(for: "Shift-Command-Comma did not open Looks") { model.showThemeInspector }
        try await sendShortcut(",", keyCode: kVK_ANSI_Comma, modifiers: [.shift, .command])
        try await wait(for: "Shift-Command-Comma did not close Looks") { !model.showThemeInspector }

        let vimFile = workspace.appendingPathComponent("vim-proof.txt")
        try runShell("/usr/bin/vim -Nu NONE -i NONE -n --noplugin -- \(quote(vimFile.path))")
        try await Task.sleep(for: .milliseconds(450))
        try require(shell.sendKey(.i), "Vim insert key was not accepted")
        try require(shell.paste(text: "FORELOOP_VIM_OK"), "Vim text was not accepted")
        try require(shell.sendKey(.escape), "Vim Escape was not accepted")
        for character in ":wq" {
            guard let press = TerminalKeyPress(typing: character) else { throw Failure("Unmapped Vim test key") }
            try require(shell.sendKey(press), "Vim command keys were not accepted")
        }
        try require(shell.sendKey(.enter), "Vim Enter was not accepted")
        try await wait(for: "Vim did not save the expected text") {
            (try? String(contentsOf: vimFile, encoding: .utf8)) == "FORELOOP_VIM_OK\n"
        }

        let interruptFile = workspace.appendingPathComponent("interrupt-proof.txt")
        try runShell("/bin/sleep 30")
        try await Task.sleep(for: .milliseconds(250))
        try require(shell.sendKey(.c, modifiers: .ctrl), "The terminal did not accept Control-C")
        try await Task.sleep(for: .milliseconds(150))
        try runShell("printf interrupted > \(quote(interruptFile.path))")
        try await wait(for: "Control-C did not return focus to the shell prompt") {
            (try? String(contentsOf: interruptFile, encoding: .utf8)) == "interrupted"
        }

        // D-050: zsh takes a paste as bracketed text, so several lines land on the command line without a question
        // and run only on Return.
        let bracketedOne = workspace.appendingPathComponent("bracketed-one.txt")
        let bracketedTwo = workspace.appendingPathComponent("bracketed-two.txt")
        try require(shell.pasteWithProtection(text: "printf one > \(quote(bracketedOne.path))\nprintf two > \(quote(bracketedTwo.path))"),
                    "The terminal rejected the bracketed multiline paste")
        try await Task.sleep(for: .milliseconds(400))
        try require(model.pendingPastePrompt == nil && model.confirmation == nil,
                    "A multiline paste at the zsh prompt asked although zsh takes it as a paste")
        try require(!FileManager.default.fileExists(atPath: bracketedOne.path) && !FileManager.default.fileExists(atPath: bracketedTwo.path),
                    "A bracketed multiline paste ran before Return")
        try require(shell.sendKey(.enter), "The terminal did not accept Return after the bracketed paste")
        try await wait(for: "Return did not run both pasted lines") {
            (try? String(contentsOf: bracketedOne, encoding: .utf8)) == "one"
                && (try? String(contentsOf: bracketedTwo, encoding: .utf8)) == "two"
        }

        // With bracketed paste off, a newline would run what came before it, so Confirm Paste asks.
        try await setBracketedPaste(false)
        let pasteFile = workspace.appendingPathComponent("cancelled-paste.txt")
        let clipboard = "printf pasted > \(quote(pasteFile.path))\n:"
        try require(shell.pasteWithProtection(text: clipboard), "The terminal rejected the protected paste check")
        try await wait(for: "A multiline paste reached the terminal without confirmation") {
            model.pendingPastePrompt?.reason == .wouldRun
        }
        try require(model.pendingPastePrompt?.message == "The first line of this paste would run as soon as it lands in Shell. Paste it?",
                    "Confirm Paste did not say the line would run: \(model.pendingPastePrompt?.message ?? "none")")
        guard let prompt = model.pendingPastePrompt else {
            throw Failure("The paste confirmation disappeared before cancellation")
        }
        model.respondToPaste(prompt, allow: false)
        try require(model.approvals.contains { approval in
            guard case .paste = approval.action else { return false }
            return approval.id == prompt.id && approval.state == .declined
        }, "The declined paste did not update its own approval")
        try require(shell.sendKey(.enter), "The terminal did not accept Enter after cancelling the paste")
        try await Task.sleep(for: .milliseconds(250))
        try require(!FileManager.default.fileExists(atPath: pasteFile.path), "Cancelled paste bytes reached the shell")

        let acceptedFile = workspace.appendingPathComponent("accepted-paste.txt")
        let acceptedClipboard = "printf pasted > \(quote(acceptedFile.path))\n:"
        try require(shell.pasteWithProtection(text: acceptedClipboard), "The terminal rejected the approved paste check")
        try await wait(for: "The second multiline paste did not trigger confirmation") {
            model.pendingPastePrompt?.reason == .wouldRun
        }
        guard let accepted = model.pendingPastePrompt else {
            throw Failure("The paste confirmation disappeared before approval")
        }
        try require(!FileManager.default.fileExists(atPath: acceptedFile.path), "Paste bytes arrived before approval")
        model.respondToPaste(accepted, allow: true)
        try require(shell.sendKey(.enter), "The terminal did not accept Enter after approving the paste")
        try await wait(for: "Approved paste bytes did not reach the shell") {
            (try? String(contentsOf: acceptedFile, encoding: .utf8)) == "pasted"
        }
        try await setBracketedPaste(true)

        try """
        Control-2 and Control-1 used the native keyboard route and restored Shell focus.
        Command-Backslash, Command-Comma and Shift-Command-Comma toggled the sidebar, Settings and Looks.
        Vim opened interactively, accepted Insert and Escape, and saved the expected fixture.
        Control-C interrupted a running local command.
        A multiline paste at the zsh prompt, which takes it as a bracketed paste, landed without a question and ran only on Return.
        With bracketed paste off, a multiline paste asked first, saying the line would run, and cancellation kept it from the shell.
        Confirming a second such paste delivered the expected text to the shell.
        """.write(to: directory.appendingPathComponent("terminal-interaction-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkRememberedPaste(capture: (String) throws -> Void) async throws {
        // Only a paste that would run asks (D-050), so the Shell turns bracketed paste off for this check.
        try await setBracketedPaste(false)
        let proof = directory.appendingPathComponent("remembered-paste-\(UUID()).txt")
        let text = "printf x >> \(quote(proof.path))\n:"
        try require(shell.pasteWithProtection(text: text), "The terminal rejected the first multiline paste")
        try await wait(for: "The first paste did not ask for approval") { model.pendingPastePrompt != nil }
        guard let prompt = model.pendingPastePrompt, let confirmation = model.confirmation,
              confirmation.id == prompt.id, confirmation.canRememberPaste, prompt.remember != nil else {
            throw Failure("Confirm Paste did not offer to remember this paste")
        }
        try await Task.sleep(for: .milliseconds(250))
        try capture("remember-this-paste")
        model.answerConfirmation(prompt.id, allow: true, rememberPaste: true)
        try require(shell.sendKey(.enter), "The terminal did not accept Enter after approval")
        try await wait(for: "The approved paste was not delivered") {
            (try? String(contentsOf: proof, encoding: .utf8)) == "x"
        }
        try require(shell.pasteWithProtection(text: text), "The terminal rejected the identical paste")
        try await Task.sleep(for: .milliseconds(200))
        try require(model.pendingPastePrompt == nil, "The identical paste asked twice")
        try require(shell.sendKey(.enter), "The terminal did not accept Enter after replay")
        try await wait(for: "The identical paste was not delivered with the remembered approval") {
            (try? String(contentsOf: proof, encoding: .utf8)) == "xx"
        }
        try require(shell.pasteWithProtection(text: text + " "), "The terminal rejected a changed paste")
        try await wait(for: "Changing the paste did not prompt again") { model.pendingPastePrompt != nil }
        guard let changed = model.pendingPastePrompt else { throw Failure("The second prompt disappeared") }
        model.answerConfirmation(changed.id, allow: false, rememberPaste: true)
        try require(shell.pasteWithProtection(text: text + " "), "The terminal rejected a declined paste")
        try await wait(for: "Cancelling incorrectly remembered a paste") { model.pendingPastePrompt != nil }
        if let declined = model.pendingPastePrompt { model.respondToPaste(declined, allow: false) }
        try require((try? String(contentsOf: proof, encoding: .utf8)) == "xx", "A cancelled paste reached the shell")
        try await setBracketedPaste(true)
        try "With bracketed paste off in the Shell, the exact approved multiline paste replayed once without a prompt. Changed text and cancelled requests still asked.\n"
            .write(to: directory.appendingPathComponent("remembered-paste-report.txt"), atomically: true, encoding: .utf8)
    }

    /// A paste that needs approval is never dropped while another approval waits (#75): it waits its turn. A paste
    /// that cannot run by itself, sudo or not, goes straight in whatever is waiting (D-050).
    func checkPasteQueue() async throws {
        guard let view = shell.attachedPlatformView as? ForeloopTerminalView else {
            throw Failure("The terminal did not create its protected native view")
        }
        let board = NSPasteboard.withUniqueName()
        let originalClipboard = view.clipboard
        view.clipboard = { board }
        defer {
            view.clipboard = originalClipboard
            board.releaseGlobally()
        }
        func proof(_ name: String) -> URL { directory.appendingPathComponent("paste-queue-\(name)-\(UUID()).txt") }
        func contents(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
        var notes: [String] = []
        model.selectSpace(id: "shell")
        // Only a paste that would run asks, so the Shell turns bracketed paste off for this check.
        try await setBracketedPaste(false)

        // A one-line paste that ends in a newline, with nothing else waiting: it would run, so it asks.
        let alone = proof("newline-alone")
        try require(shell.pasteWithProtection(text: "printf '%s' alone > \(quote(alone.path))\n"),
                    "The terminal rejected the newline paste")
        try await wait(for: "A line ending in a newline ran without asking in a shell without bracketed paste") {
            model.pendingPastePrompt?.reason == .wouldRun
        }
        if let prompt = model.pendingPastePrompt { model.respondToPaste(prompt, allow: false) }
        try await Task.sleep(for: .milliseconds(200))
        try require(model.pendingPastePrompt == nil && contents(alone) == nil, "The declined newline paste ran")
        notes.append("Without bracketed paste, a one-line paste ending in a newline asks first.")

        // Leave a paste approval waiting in another Space: cat has not turned on bracketed paste.
        var draft = CustomSpace()
        draft.name = "Paste Fixture"
        draft.executable = "/bin/cat"
        guard let fixture = try model.addCustomSpace(draft) else { throw Failure("The fixture Space was not saved") }
        try await wait(for: "The fixture Space was not selected") { model.activeSpaceID == fixture.spaceID }
        model.startActiveSpace()
        try await wait(for: "The fixture Space did not start") { model.activeSpace.terminalState?.surface != nil }
        guard let fixtureTerminal = model.activeSpace.terminalState else { throw Failure("The fixture has no terminal") }
        try await Task.sleep(for: .milliseconds(400))
        try require(fixtureTerminal.pasteWithProtection(text: "one\ntwo\n"), "The fixture rejected its paste")
        try await wait(for: "The fixture paste did not ask") { model.pendingPastePrompt?.spaceName == "Paste Fixture" }
        guard let waiting = model.pendingPastePrompt else { throw Failure("The fixture prompt disappeared") }
        try require(waiting.message == "These 2 lines would run as soon as they land in Paste Fixture. Paste them?",
                    "The fixture's question did not say the lines would run: \(waiting.message)")

        // In the Shell, while it waits: a sudo line pasted with Paste lands at once and runs only on Return; a line
        // ending in a newline waits; a plain line pastes at once.
        model.selectSpace(id: "shell")
        try await wait(for: "The Shell did not come back") { shell.isSurfaceVisible }
        let sudo = proof("sudo"), newline = proof("newline"), plain = proof("plain")
        board.clearContents()
        board.setString("printf '%s' sudo > \(quote(sudo.path))", forType: .string)
        view.paste(nil)
        try await Task.sleep(for: .milliseconds(300))
        try require(model.pasteApprovals.all.count == 1 && model.pendingPastePrompt?.id == waiting.id,
                    "A sudo line with no newline asked although it cannot run by itself")
        try require(contents(sudo) == nil, "The pasted sudo line ran before Return")
        try require(shell.sendKey(.enter), "The terminal did not accept Return after the sudo line")
        try await wait(for: "The pasted sudo line did not run on Return") { contents(sudo) == "sudo" }
        notes.append("A sudo line pasted with Paste landed at once, with no question, and ran only on Return.")
        try require(shell.pasteWithProtection(text: "printf '%s' queued > \(quote(newline.path))\n"),
                    "The terminal rejected the queued newline paste")
        try require(shell.pasteWithProtection(text: "printf '%s' plain > \(quote(plain.path))") && shell.sendKey(.enter),
                    "The terminal rejected the plain paste")
        try await wait(for: "A plain line did not paste while an approval waited") { contents(plain) == "plain" }
        notes.append("A plain line pasted at once while another Space's paste waited for approval.")
        try require(model.pendingPastePrompt?.id == waiting.id && model.confirmation?.id == waiting.id,
                    "The waiting prompt was replaced instead of answered first")

        // Answering the waiting prompt brings up the Shell's paste in turn, as a question on screen.
        model.respondToPaste(waiting, allow: false)
        try await wait(for: "The newline paste was dropped while another paste approval waited") {
            model.pendingPastePrompt.map { $0.reason == .wouldRun && $0.spaceName == "Shell" } == true
                && model.confirmation?.id == model.pendingPastePrompt?.id
        }
        guard let newlinePrompt = model.pendingPastePrompt else { throw Failure("The newline prompt disappeared") }
        try require(contents(newline) == nil, "The waiting newline paste ran before it was approved")
        model.answerConfirmation(newlinePrompt.id, allow: true)
        // Without bracketed paste the newline runs the line as it lands.
        try await wait(for: "The approved newline paste did not run") { contents(newline) == "queued" }
        try require(model.pendingPastePrompt == nil && model.confirmation == nil, "A prompt was left after the queue")
        notes.append("With another Space's paste waiting, a line ending in a newline waited, was asked about once that was answered, and ran as it landed.")

        // Another question open: the paste waits for it on screen, not only in Approvals.
        let question = WorkspaceConfirmation(title: "Fixture question", message: "Answered by the probe.",
                                             confirmTitle: "OK", confirm: {})
        try require(model.ask(question), "The fixture question could not be asked")
        let later = proof("later")
        try require(shell.pasteWithProtection(text: "printf '%s' later > \(quote(later.path))\n"),
                    "The terminal rejected the paste behind the question")
        try await Task.sleep(for: .milliseconds(300))
        try require(model.confirmation?.id == question.id, "The paste replaced the open question")
        model.answerConfirmation(question.id, allow: false)
        try await wait(for: "The paste behind another question was never asked about") {
            model.pendingPastePrompt?.spaceName == "Shell" && model.confirmation?.id == model.pendingPastePrompt?.id
        }
        guard let laterPrompt = model.pendingPastePrompt else { throw Failure("The later prompt disappeared") }
        model.answerConfirmation(laterPrompt.id, allow: true)
        try await wait(for: "The approved later paste did not run") { contents(later) == "later" }
        notes.append("A paste made while another question was open was asked about as soon as that question closed.")

        try await setBracketedPaste(true)
        model.removeSpace(id: fixture.spaceID)
        if let removal = model.confirmation { model.answerConfirmation(removal.id, allow: true) }
        if model.workspaceSheet == .sessionSummary { model.finishCurrentSummary() }
        model.selectSpace(id: "shell")
        try (notes.joined(separator: "\n") + "\n")
            .write(to: directory.appendingPathComponent("paste-queue-report.txt"), atomically: true, encoding: .utf8)
    }

    /// D-048: the Shell and the Quick Terminal announce xterm-256color and every lookup of it works, with or without
    /// the bundle's terminfo; an agent CLI Space keeps xterm-ghostty.
    func checkTerminalType() async throws {
        func contents(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
        func lines(_ url: URL, count: Int) async throws -> [String] {
            try await wait(for: "\(url.lastPathComponent) was not written") {
                (contents(url)?.split(separator: "\n").count ?? 0) >= count
            }
            return (contents(url) ?? "").split(separator: "\n").map(String.init)
        }
        var notes: [String] = []
        model.selectSpace(id: "shell")

        // What the Shell says, and whether the description is found with the bundle's TERMINFO, without it (as sudo
        // leaves it) and with an emptied environment that keeps only TERM.
        let shellFile = directory.appendingPathComponent("term-shell-\(UUID()).txt")
        let q = quote(shellFile.path)
        try runShell("{ printf '%s\\n' \"$TERM\" \"${TERMINFO:+bundle}\"; tput colors; env -u TERMINFO tput colors; "
                     + "env -u TERMINFO tput clear >/dev/null; echo \"clear=$?\"; "
                     + "env -i HOME=\"$HOME\" PATH=/usr/bin:/bin TERM=\"$TERM\" tput cols >/dev/null; echo \"emptied=$?\"; "
                     + "env -u TERMINFO infocmp -1 \"$TERM\" >/dev/null; echo \"infocmp=$?\"; } > \(q) 2>&1")
        let found = try await lines(shellFile, count: 6)
        let bundle = found.count == 7 && found[1] == "bundle"
        let checks = bundle ? Array(found.dropFirst(2)) : Array(found.dropFirst(1))
        try require(found.first == "xterm-256color" && checks == ["256", "256", "clear=0", "emptied=0", "infocmp=0"],
                    "The Shell's terminal type did not resolve everywhere: \(found)")
        notes.append("Shell: TERM=xterm-256color, TERMINFO \(bundle ? "still points into the bundle" : "is not set"); tput, infocmp and clear find the type with that TERMINFO, without it, and with only TERM kept.")

        // less runs full screen and quits cleanly.
        let lessFile = directory.appendingPathComponent("term-less-\(UUID()).txt")
        try runShell("printf 'one\\ntwo\\n' | env -u TERMINFO less; echo \"less=$?\" > \(quote(lessFile.path))")
        try await Task.sleep(for: .milliseconds(500))
        try require(self.shell.sendKey(.q), "less did not accept q")
        try await wait(for: "less did not run and quit in the Shell") { contents(lessFile) == "less=0\n" }
        notes.append("Shell: less without TERMINFO opened full screen and quit with q, exit 0.")

        // The Quick Terminal says the same.
        guard let commands = NSApp.mainMenu?.item(withTitle: "Terminal")?.submenu,
              let item = commands.items.firstIndex(where: { $0.title == "Quick Terminal" }) else {
            throw Failure("Quick Terminal menu entry unavailable")
        }
        commands.performActionForItem(at: item)
        try await wait(for: "Quick Terminal did not open") { model.quickPanel?.isVisible == true && model.quickShell?.surface != nil }
        guard let quick = model.quickShell else { throw Failure("Quick Terminal session unavailable") }
        try await Task.sleep(for: .milliseconds(400))
        let quickFile = directory.appendingPathComponent("term-quick-\(UUID()).txt")
        try runShell("printf '%s\\n' \"$TERM\" > \(quote(quickFile.path))", in: quick)
        let quickTerm = try await lines(quickFile, count: 1)
        try require(quickTerm == ["xterm-256color"], "The Quick Terminal said \(quickTerm)")
        model.quickPanel?.close()
        notes.append("Quick Terminal: TERM=xterm-256color.")

        // A CLI Space keeps Ghostty's own type.
        let cliFile = directory.appendingPathComponent("term-cli-\(UUID()).txt")
        var draft = CustomSpace()
        draft.name = "Term Fixture"
        draft.executable = "/bin/zsh"
        draft.arguments = ["-fc", "printf '%s\\n' \"$TERM\" > \"$1\"; read finished", "fixture", cliFile.path]
        guard let fixture = try model.addCustomSpace(draft) else { throw Failure("The fixture Space was not saved") }
        try await wait(for: "The fixture Space was not selected") { model.activeSpaceID == fixture.spaceID }
        model.startActiveSpace()
        let cliTerm = try await lines(cliFile, count: 1)
        try require(cliTerm == ["xterm-ghostty"], "A CLI Space said \(cliTerm)")
        notes.append("CLI Space: TERM=xterm-ghostty, unchanged.")
        model.removeSpace(id: fixture.spaceID)
        if let removal = model.confirmation { model.answerConfirmation(removal.id, allow: true) }
        if model.workspaceSheet == .sessionSummary { model.finishCurrentSummary() }
        model.selectSpace(id: "shell")
        try (notes.joined(separator: "\n") + "\n")
            .write(to: directory.appendingPathComponent("terminal-type-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkFind() async throws {
        let platformView = shell.attachedPlatformView
        let surface = shell.surface
        try runShell("for block in {1..3}; do printf '%s\\n' FIND-SCROLLBACK-'MARKER'; for n in {1..100}; do printf 'line %d\\n' \"$n\"; done; done")
        try await wait(for: "The fixture did not fill scrollback") { (shell.scrollbar?.offset ?? 0) > 240 }
        let bottom = shell.scrollbar?.offset ?? 0

        try await sendShortcut("f", keyCode: kVK_ANSI_F, modifiers: .command)
        guard let find = model.find else { throw Failure("Command-F did not open Terminal Find") }
        try await wait(for: "Terminal Find did not focus its text field") {
            (window.firstResponder as? NSTextView)?.isFieldEditor == true
        }
        (window.firstResponder as? NSTextView)?.insertText("FIND-SCROLLBACK-MARKER", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await wait(for: "Terminal Find did not count all three scrollback matches") { find.total == 3 }
        try await sendShortcut("g", keyCode: kVK_ANSI_G, modifiers: .command)
        try await wait(for: "Command-G did not reveal the first match above the viewport") {
            find.selected != nil && (shell.scrollbar?.offset ?? bottom) < bottom
        }
        let first = find.selected
        try await sendShortcut("g", keyCode: kVK_ANSI_G, modifiers: .command)
        try await wait(for: "Command-G did not navigate to the other match") { find.selected != nil && find.selected != first }
        try await sendShortcut("G", keyCode: kVK_ANSI_G, modifiers: [.command, .shift])
        try await wait(for: "Command-Shift-G did not navigate back") {
            find.selected == first
        }

        try await sendShortcut("\u{1B}", keyCode: kVK_Escape, modifiers: [])
        try await wait(for: "Escape did not close Find and restore the same terminal") {
            model.find == nil && window.firstResponder === platformView && shell.surface === surface
        }
        try await sendShortcut("f", keyCode: kVK_ANSI_F, modifiers: .command)
        guard model.find != nil else { throw Failure("Command-F did not reopen Terminal Find") }
        try await sendShortcut("2", keyCode: kVK_ANSI_2)
        try require(model.activeSpaceID == "codex" && model.find == nil, "Find leaked into a different Space")
        try await sendShortcut("1", keyCode: kVK_ANSI_1)
        try await sendShortcut("f", keyCode: kVK_ANSI_F, modifiers: .command)
        model.find?.query = "FIND-SCROLLBACK-MARKER"
        try await wait(for: "The original Space lost its scrollback") { model.find?.total == 3 }
        model.find?.navigate(.next)
        try await wait(for: "Find did not select its first match after reopening") { model.find?.selected != nil }

        try "Native Find located three offscreen matches, navigated both directions, restored terminal focus on Escape and kept searches scoped to one Space. The original surface retained its scrollback.\n"
            .write(to: directory.appendingPathComponent("terminal-find-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkInputSafety() async throws {
        guard let view = shell.attachedPlatformView as? ForeloopTerminalView else {
            throw Failure("The terminal did not create its protected native view")
        }
        let board = NSPasteboard.withUniqueName()
        let originalClipboard = view.clipboard
        view.clipboard = { board }
        defer {
            view.clipboard = originalClipboard
            model.secureKeyboardEntry = false
        }
        // D-050: a sudo line with no newline cannot run by itself, so Command-V pastes it with no question and it
        // runs only on Return.
        let result = directory.appendingPathComponent("protected-paste-\(UUID()).txt")
        board.setString("printf '%s' sudo > \(quote(result.path))", forType: .string)
        shell.requestFocus()
        try await wait(for: "The terminal did not become first responder") { window.firstResponder === view }
        // Command-V goes straight to the terminal's own key handling, as the window gives it once it is key, so the
        // check does not need Foreloop in front.
        guard let commandV = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                              timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, characters: "v",
                                              charactersIgnoringModifiers: "v", isARepeat: false,
                                              keyCode: UInt16(kVK_ANSI_V)) else {
            throw Failure("Could not create Command-V")
        }
        try require(view.performKeyEquivalent(with: commandV), "Command-V was not taken as a paste")
        try await Task.sleep(for: .milliseconds(300))
        try require(model.pendingPastePrompt == nil, "Command-V asked about a sudo line that cannot run by itself")
        try require(!FileManager.default.fileExists(atPath: result.path), "The pasted sudo line ran before Return")
        try require(shell.sendKey(.enter), "The terminal did not accept Return after the sudo line")
        try await wait(for: "The pasted sudo line did not run on Return") {
            (try? String(contentsOf: result, encoding: .utf8)) == "sudo"
        }

        // Lines that would run: with bracketed paste off, the AppKit Paste action asks, and cancelling keeps them out.
        try await setBracketedPaste(false)
        let lines = directory.appendingPathComponent("protected-lines-\(UUID()).txt")
        board.clearContents()
        board.setString("printf '%s' lines > \(quote(lines.path))\n:", forType: .string)
        view.paste(nil)
        try await wait(for: "The AppKit paste action did not ask about a line that would run") {
            model.pendingPastePrompt?.reason == .wouldRun
        }
        guard let prompt = model.pendingPastePrompt else { throw Failure("The paste question disappeared") }
        model.respondToPaste(prompt, allow: false)
        try require(shell.sendKey(.enter), "The terminal did not accept Return after cancellation")
        try await Task.sleep(for: .milliseconds(250))
        try require(!FileManager.default.fileExists(atPath: lines.path), "Cancelled lines reached the shell")
        try await setBracketedPaste(true)

        shell.requestFocus()
        model.secureKeyboardEntry = true
        try await wait(for: "The OS did not engage Secure Keyboard Entry with terminal focus") {
            model.hasSecureEventInput && IsSecureEventInputEnabled()
        }
        try await sendShortcut("f", keyCode: kVK_ANSI_F, modifiers: .command)
        try await wait(for: "Secure Keyboard Entry and Find focus differed (Find: \(model.find != nil), field: \((window.firstResponder as? NSTextView)?.isFieldEditor == true), secure: \(model.hasSecureEventInput))") {
            (window.firstResponder as? NSTextView)?.isFieldEditor == true && !model.hasSecureEventInput
        }
        try await sendShortcut("\u{1B}", keyCode: kVK_Escape, modifiers: [])
        try await wait(for: "Secure Keyboard Entry did not resume when terminal focus returned") {
            window.firstResponder === view && model.hasSecureEventInput
        }
        try await sendShortcut("2", keyCode: kVK_ANSI_2)
        try require(!model.hasSecureEventInput, "Secure Keyboard Entry stayed engaged in a Space with no terminal")
        try await sendShortcut("1", keyCode: kVK_ANSI_1)
        try await wait(for: "Secure Keyboard Entry did not resume in the running Shell") { model.hasSecureEventInput }
        model.secureKeyboardEntry = false
        try require(!model.hasSecureEventInput, "Disabling Secure Keyboard Entry did not release it")

        try "Command-V pasted a sudo line with no question, and it ran only on Return. With bracketed paste off, AppKit Paste asked about a line that would run, and cancelling kept it from the shell. The fixture never invoked sudo. Secure Keyboard Entry was active only with terminal focus and released when switched off.\n"
            .write(to: directory.appendingPathComponent("input-safety-report.txt"), atomically: true, encoding: .utf8)
    }

    private func checkTabCycle(first: UUID, second: UUID, selected: TerminalViewState) async throws {
        let space = model.activeSpace
        for _ in 0..<5 {
            try await runFromPalette("next tab", in: "the second tab")
            try require(space.activeTabID == first && space.terminalState === selected, "Palette missed the split tab")
            try await runFromPalette("previous tab", in: "the first tab")
            try require(space.activeTabID == second, "Palette did not wrap backwards")
        }
        guard let secondShell = space.terminalState else { throw Failure("Missing second shell") }
        let typed = directory.appendingPathComponent("palette-key-\(UUID()).txt")
        try require(secondShell.paste(text: "printf '%s' '"), "Could not start the typing check")
        try await sendShortcut("x", keyCode: kVK_ANSI_X, modifiers: [])
        try runShell("' > \(quote(typed.path))", in: secondShell)
        try await wait(for: "Typed key did not reach the selected tab after the palette closed") {
            (try? String(contentsOf: typed, encoding: .utf8)) == "x"
        }
        try await runFromPalette("go to pane tab 1 pane 3", in: "the second tab")
        try require(space.activeTabID == first && space.terminalState === selected, "Go to Pane missed the lower split")
        try await runFromPalette("go to pane tab 2 pane 1", in: "the split tab")
        try require(space.activeTabID == second && space.terminalState === secondShell, "Go to Pane lost the other Shell")
        try await sendShortcut("]", keyCode: kVK_ANSI_RightBracket, modifiers: [.command, .shift])
        try await wait(for: "Next Tab did not wrap to the selected split") {
            space.activeTabID == first && space.terminalState === selected &&
                selected.attachedPlatformView.map { window.firstResponder === $0 } == true
        }
        try await sendShortcut("[", keyCode: kVK_ANSI_LeftBracket, modifiers: [.command, .shift])
        try require(space.activeTabID == second, "Previous Tab did not wrap")
        let custom = TerminalShortcut(keyCode: UInt16(kVK_ANSI_J), key: "j", modifiers: [.option, .command])
        let reserved = TerminalShortcut(keyCode: UInt16(kVK_Tab), key: "\t", modifiers: [.control])
        try require(!model.setShortcut(reserved, for: .nextTab), "Control-Tab was taken from keyboard focus")
        let existing = [WorkspaceCommand.history.rawValue: WorkspaceCommand.nextTab.defaultShortcut]
        try require(!WorkspaceCommand.nextTab.resolvedShortcut(overrides: existing).isValid &&
                    WorkspaceCommand.history.resolvedShortcut(overrides: existing) == WorkspaceCommand.nextTab.defaultShortcut,
                    "The new shortcut displaced an existing binding")
        try require(model.setShortcut(custom, for: .nextTab), "Could not rebind Next Tab")
        defer { model.setShortcut(nil, for: .nextTab) }
        try await sendShortcut("j", keyCode: kVK_ANSI_J, modifiers: [.command, .option])
        try require(space.activeTabID == first, "Custom Next Tab key missed the first tab")
        try await sendShortcut("j", keyCode: kVK_ANSI_J, modifiers: [.command, .option])
        try require(space.activeTabID == second, "Custom Next Tab key missed the second tab")
    }

    func checkTabs(capture: () throws -> Void) async throws {
        let space = model.activeSpace
        guard let originalTab = space.activeTab, let originalSurface = shell.surface,
              let originalView = shell.attachedPlatformView else {
            throw Failure("The fixture could not find the original tab and surface")
        }
        try runShell("foreloop_tabs_pid=$$; printf 'Original terminal pane\\n'")

        try await sendShortcut("d", keyCode: kVK_ANSI_D, modifiers: .command)
        guard let right = space.terminalState, right !== shell else { throw Failure("Command-D did not split right") }
        try await wait(for: "The right split did not receive focus") {
            right.surface != nil && right.attachedPlatformView.map { window.firstResponder === $0 } == true
        }
        try require(shell.isSurfaceVisible && right.isSurfaceVisible && space.tabs.count == 1,
                    "Splitting hid the original pane or opened a tab")
        try require(frame(of: right).minX > frame(of: shell).minX, "The new right pane did not render on the right")
        try runShell("printf 'Right terminal pane\\n'", in: right)

        try await sendShortcut("D", keyCode: kVK_ANSI_D, modifiers: [.command, .shift])
        guard let below = space.terminalState, below !== right else { throw Failure("Command-Shift-D did not split below") }
        try await wait(for: "The lower split did not receive focus") {
            below.surface != nil && below.attachedPlatformView.map { window.firstResponder === $0 } == true
        }
        try await wait(for: "The new lower pane did not render below: \(frame(of: below)) and \(frame(of: right))") {
            frame(of: below).midY < frame(of: right).midY
        }
        try runShell("printf 'Lower terminal pane\\n'", in: below)

        try await sendShortcut("t", keyCode: kVK_ANSI_T, modifiers: .command)
        guard let secondTab = space.activeTab, secondTab.id != originalTab.id,
              let secondShell = space.terminalState else { throw Failure("Command-T did not create a new tab") }
        try await wait(for: "The new tab did not receive focus") {
            secondShell.surface != nil && secondShell.attachedPlatformView.map { window.firstResponder === $0 } == true
        }
        try require(![shell, right, below].contains(where: \.isSurfaceVisible), "The hidden tab left a pane rendering")
        try await checkTabCycle(first: originalTab.id, second: secondTab.id, selected: below)
        try require(space.moveTab(secondTab.id, to: originalTab.id) && space.tabs.first?.id == secondTab.id,
                    "Tab reordering lost the tab or placed it incorrectly")
        try await sendShortcut("]", keyCode: kVK_ANSI_RightBracket, modifiers: [.command, .shift])
        try await wait(for: "Returning to the split tab did not restore its selected pane") {
            below.attachedPlatformView.map { window.firstResponder === $0 } == true
                && [shell, right, below].allSatisfy(\.isSurfaceVisible)
        }
        guard let originalPane = space.panes.first(where: { $0.state === shell }),
              let lowerPane = space.panes.first(where: { $0.state === below }),
              let secondTabPane = space.panes.first(where: { $0.state === secondShell }) else {
            throw Failure("The pane reorder fixture could not identify its surfaces")
        }
        try require(!space.swapPanes(originalPane.id, secondTabPane.id) && space.swapPanes(originalPane.id, lowerPane.id),
                    "Split pane reorder did not preserve tab boundaries")
        try await wait(for: "Pane reorder did not move the original surfaces and preserve focus") {
            frame(of: below).minX < frame(of: shell).minX && space.terminalState === below && shell.surface === originalSurface
        }
        try await sendShortcut("2", keyCode: kVK_ANSI_2)
        try require(![shell, right, below, secondShell].contains(where: \.isSurfaceVisible),
                    "Switching Spaces left a terminal in the original Space rendering")
        try await sendShortcut("1", keyCode: kVK_ANSI_1)
        try await wait(for: "Returning to Shell did not restore its tab and pane") {
            model.activeSpace.activeTabID == originalTab.id && model.activeSpace.terminalState === below
                && below.attachedPlatformView.map { window.firstResponder === $0 } == true
        }
        try require(shell.surface === originalSurface && shell.attachedPlatformView === originalView,
                    "Adding or switching tabs and panes rebuilt the original surface")
        model.selectLayout(.roadster)
        try await Task.sleep(for: .milliseconds(350))
        try require(shell.surface === originalSurface && space.panes.count == 4,
                    "Switching layout rebuilt or removed a terminal")
        try capture()
        model.selectLayout(.workstation)

        for terminal in [below, right, secondShell] { try runShell("exit", in: terminal) }
        try await wait(for: "Exiting a pane did not collapse its split or empty tab") {
            space.panes.count == 1 && space.tabs.count == 1 && space.terminalState === shell
        }
        let result = directory.appendingPathComponent("tabs-shell-\(UUID()).txt")
        try runShell("[ \"$foreloop_tabs_pid\" = \"$$\" ] && printf retained > \(quote(result.path))")
        try await wait(for: "The original shell process was replaced") {
            (try? String(contentsOf: result, encoding: .utf8)) == "retained"
        }
        model.stepTab(forward: true)
        try require(space.tabs.count == 1 && space.activeTabID == originalTab.id && !model.canStepTab,
                    "Cycling a single tab changed its state")
        try "Five palette round trips, a typed key in the selected Shell and both pane destinations passed. Native shortcuts wrapped both ways in tab order and respected a custom binding. Native shortcuts opened both split directions and a second tab. The active pane and tab survived Space and layout changes. Reordering tabs and swapping split panes kept the original surfaces and focus. Cross-tab pane swaps were rejected. Exiting a shell collapsed its pane, and the original shell process survived. Physical drag was not simulated.\n"
            .write(to: directory.appendingPathComponent("terminal-tabs-report.txt"), atomically: true, encoding: .utf8)
    }

    private func frame(of terminal: TerminalViewState) -> CGRect {
        guard let view = terminal.attachedPlatformView else { return .zero }
        return view.convert(view.bounds, to: nil)
    }

    func checkProjects(capture: (String) throws -> Void) async throws {
        model.selectSpace(id: SpaceBar.permanentID)
        model.selectLook(.paperStudio)
        model.showThemeInspector = false
        let initialTabCount = model.activeSpace.tabs.count
        let files = FileManager.default
        let parent = directory.appendingPathComponent("project-check-\(UUID())", isDirectory: true)
        let alpha = parent.appendingPathComponent("Alpha Fixture", isDirectory: true)
        let beta = parent.appendingPathComponent("Beta Fixture", isDirectory: true)
        for child in [alpha, beta, parent.appendingPathComponent(".ssh")] {
            try files.createDirectory(at: child, withIntermediateDirectories: true)
        }
        try files.createDirectory(at: alpha.appendingPathComponent("docs"), withIntermediateDirectories: true)
        try files.createDirectory(at: alpha.appendingPathComponent(".foreloop"), withIntermediateDirectories: true)
        try "# Now\n\n## Status\n| Item | State |\n|---|---|\n| Fixture | built, not pushed |\n"
            .write(to: alpha.appendingPathComponent("docs/NOW.md"), atomically: true, encoding: .utf8)
        try #"{"ownerAgent":"Fixture agent"}"#
            .write(to: alpha.appendingPathComponent(".foreloop/project.json"), atomically: true, encoding: .utf8)
        let git = Process()
        git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        git.arguments = ["init", "--quiet", "--initial-branch=fixture-main", "--template=", alpha.path]
        git.standardError = FileHandle.nullDevice
        try git.run()
        git.waitUntilExit()
        try require(git.terminationStatus == 0, "Could not create the Git fixture")

        let candidates = try ProjectRegistry.discover(in: parent)
        try require(candidates.map(\.lastPathComponent) == ["Alpha Fixture", "Beta Fixture"],
                    "Folder import did not exclude the protected directory")
        try require(model.importProjects(candidates.filter { $0.lastPathComponent == "Alpha Fixture" }), "Project import failed")
        let alphaPath = alpha.resolvingSymlinksInPath().path
        let betaPath = beta.resolvingSymlinksInPath().path
        guard let project = model.projects.entry(at: alphaPath), model.projects.entry(at: betaPath) == nil else {
            throw Failure("Import added a folder the user did not select")
        }
        let details = await Task.detached { ProjectDetails.load(project) }.value
        try require(details.branch == "fixture-main" && details.gitStatus == "Changes"
                    && details.owner == "Fixture agent" && details.workMethod == "built, not pushed",
                    "Project metadata did not match the local Git, owner and Work Method fixtures")
        model.togglePinnedProject(project.id)
        try require(model.projects.entry(at: alphaPath)?.pinned == true, "Pinning did not update the registry")
        let original = model.activeSpace.terminalState
        try await sendShortcut("p", keyCode: kVK_ANSI_P, modifiers: .command)
        try await wait(for: "Command-P did not focus the project search") {
            model.showProjects && (window.firstResponder as? NSTextView)?.isFieldEditor == true
        }
        (window.firstResponder as? NSTextView)?.insertText("Alpha Fixture", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await Task.sleep(for: .milliseconds(300))
        try capture("projects-paper-studio")
        model.selectLook(.midnightGlass)
        try await Task.sleep(for: .milliseconds(250))
        try capture("projects-midnight-glass")
        try await sendShortcut("\r", keyCode: kVK_Return, modifiers: [])
        try await wait(for: "Selecting the matching project did not start a tab in its folder") {
            !model.showProjects && model.activeSpace.terminalState !== original && model.activeSpace.reportedDirectory == alphaPath
        }
        guard let opened = model.activeSpace.terminalState else { throw Failure("The project did not attach a terminal") }
        try require(model.activeSpace.retains(shell) && !shell.isSurfaceVisible, "Opening a project replaced the existing tab")
        model.openProject(alpha)
        try require(model.activeSpace.terminalState === opened && model.activeSpace.tabs.count == initialTabCount + 1,
                    "Opening the same project twice duplicated its tab")

        try await checkChildDirectory(alphaPath, in: opened, writingTo: parent.appendingPathComponent("shell-directory.txt"))
        try useFixtureAgentShell(for: ["codex"], in: parent)
        model.openProject(beta, in: "codex")
        try await wait(for: "Opening the other project in Codex did not attach the target terminal") {
            model.activeSpaceID == "codex" && model.activeSpace.sessionDirectory == betaPath
                && model.activeSpace.terminalState?.surface != nil
        }
        guard let target = model.activeSpace.terminalState else { throw Failure("The target Space had no terminal") }
        try await checkChildDirectory(betaPath, in: target, writingTo: parent.appendingPathComponent("codex-directory.txt"))
        model.selectSpace(id: "shell")
        try require(model.activeSpace.terminalState === opened && model.activeProjectPath == alphaPath,
                    "Returning to Shell did not restore its project tab")
        let saved = try ProjectRegistry.read(from: directory.appendingPathComponent("Projects.json"))
        try require(saved.entry(at: alphaPath)?.pinned == true && saved.mostRecent?.path == betaPath,
                    "Pinned projects and recents did not persist")
        try "Project discovery excluded a protected fixture and imported only the selected folder. Git, owner and Work Method details matched fixtures. Command-P opened one project in a new shell tab. The second project opened in the fixture Codex Space. Both child processes reported their selected folders. Tabs and persisted pins and recents were verified.\n"
            .write(to: directory.appendingPathComponent("projects-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkProfiles(capture: (NSWindow) throws -> Void) async throws {
        let path = directory.appendingPathComponent("profile fixture \(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        let startup = path.appendingPathComponent("startup.txt")
        let ready = path.appendingPathComponent("interactive-shell.txt")
        var profile = ShellProfile()
        profile.name = "Fixture Shell"
        profile.workingDirectory = path.path
        profile.environment = try ShellProfile.parseEnvironment("PROFILE_FIXTURE=value=with spaces")
        profile.startupCommand = "printf '%s\\n%s\\n' \"$PWD\" \"$PROFILE_FIXTURE\" >> \(quote(startup.path))"
        let original = model.activeSpace.terminalState
        let originalSurface = original?.surface
        let savedProfileSettings = try model.saveShellProfile(profile)
        try require(savedProfileSettings, "Saving the configured shell profile failed")
        model.setCopyOnSelect(true)
        let saved = try TerminalSettings.read(from: directory.appendingPathComponent("Terminal.json"))
        try require(saved.profiles.first?.name == "Fixture Shell" && saved.copyOnSelect,
                    "The shell profile and copy setting did not persist")

        guard let appMenu = NSApp.mainMenu?.items.first?.submenu,
              let index = appMenu.items.firstIndex(where: { $0.title == "Settings…" }) else {
            throw Failure("The application menu did not expose the Settings window")
        }
        appMenu.performActionForItem(at: index)
        try await wait(for: "The app menu did not open a separate Settings window") {
            NSApp.windows.contains { $0 !== window && $0.isVisible && $0.title.contains("Settings") }
        }
        if let settingsWindow = NSApp.windows.first(where: { $0 !== window && $0.isVisible && $0.title.contains("Settings") }) {
            try capture(settingsWindow)
            settingsWindow.close()
        }
        window.makeKeyAndOrderFront(nil)

        guard let savedProfile = saved.profiles.first else { throw Failure("The saved profile could not be loaded") }
        model.openShell(using: savedProfile)
        let canonical = path.resolvingSymlinksInPath().path
        let expected = "\(canonical)\nvalue=with spaces\n"
        try await wait(for: "The shell startup command did not see the selected directory and environment") {
            (try? String(contentsOf: startup, encoding: .utf8)) == expected
        }
        guard let terminal = model.activeSpace.terminalState, terminal !== original else {
            throw Failure("Opening the profile did not start a new shell")
        }
        try runShell("printf '%s\\n%s\\n' \"$PWD\" \"$PROFILE_FIXTURE\" > \(quote(ready.path))", in: terminal)
        try await wait(for: "The interactive profile shell lost its launch environment") {
            (try? String(contentsOf: ready, encoding: .utf8)) == expected
        }
        try require(original?.surface === originalSurface && original.map(model.activeSpace.retains) == true,
                    "The original shell did not survive opening a profile")
        model.setCopyOnSelect(false)
        try require(original?.surface === originalSurface, "Changing copy-on-select rebuilt a terminal")
        try "The native Settings menu opened its own window. The saved shell profile ran its startup command once in the chosen folder, and the interactive shell retained the profile environment. Copy-on-select persisted and could be toggled while the original terminal remained mounted.\n"
            .write(to: directory.appendingPathComponent("profiles-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkHistory(capture: (NSWindow) throws -> Void) async throws {
        let parent = directory.appendingPathComponent("history-check-\(UUID())", isDirectory: true)
        let alpha = parent.appendingPathComponent("History Alpha", isDirectory: true)
        let beta = parent.appendingPathComponent("History Beta", isDirectory: true)
        for folder in [alpha, beta] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        let marker = alpha.appendingPathComponent("history-insert-proof.txt")
        let command = "printf foreloop-history-alpha >> \(quote(marker.path))"

        model.setShellHistoryRecording(true)
        defer { model.setShellHistoryRecording(false) }
        model.openProject(alpha)
        try await wait(for: "The Alpha project did not start a zsh terminal") { model.activeSpace.terminalState?.surface != nil }
        guard let first = model.activeSpace.terminalState, first !== shell, let history = model.shellHistoryURL else {
            throw Failure("The history fixture could not open the Alpha terminal")
        }
        let hook = alpha.appendingPathComponent("history-hook-proof.txt")
        try runShell("printf '%s:%s' \"${+functions[_foreloop_record_history]}\" \"${+FORELOOP_HISTORY_SESSION}\" > \(quote(hook.path))", in: first)
        try await wait(for: "The Alpha shell did not finish launch") { FileManager.default.fileExists(atPath: hook.path) }
        let hookStatus = try String(contentsOf: hook, encoding: .utf8)
        try require(hookStatus == "1:1", "The history bootstrap and relay were not both present (\(hookStatus))")
        try runShell(command, in: first)
        try runShell(" : foreloop-history-private", in: first)
        try runShell(": EXAMPLE_TOKEN=fixture-value", in: first)
        try await wait(for: "The shell did not execute the harmless Alpha marker") {
            (try? String(contentsOf: marker, encoding: .utf8)) == "foreloop-history-alpha"
        }

        model.openProject(beta)
        try await wait(for: "The Beta project did not start a zsh terminal") { model.activeSpace.terminalState?.surface != nil }
        guard let second = model.activeSpace.terminalState, second !== first else { throw Failure("The Beta shell was not distinct") }
        try runShell(": foreloop-history-beta", in: second)
        var all: [ShellHistoryEntry] = []
        for _ in 0..<40 {
            all = try await ShellHistory.search(in: history, query: "frl hist")
            if all.contains(where: { $0.command == command }) && all.contains(where: { $0.command == ": foreloop-history-beta" }) { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        try require(all.contains(where: { $0.command == command }) && all.contains(where: { $0.command == ": foreloop-history-beta" }),
                    "The history receiver did not record both interactive zsh sessions")
        let stored = try await ShellHistory.search(in: history, query: "")
        try require(!stored.contains(where: { $0.command.contains("foreloop-history-private") || $0.command.contains("EXAMPLE_TOKEN") }),
                    "Private or credential-like shell text reached history storage")
        let onlyAlpha = try await ShellHistory.search(in: history, query: "frl hist", project: alpha.resolvingSymlinksInPath().path)
        try require(onlyAlpha.contains(where: { $0.command == command })
                    && !onlyAlpha.contains(where: { $0.command == ": foreloop-history-beta" }),
                    "Project filtering included another shell project")
        model.openProject(alpha)
        try await sendShortcut("M", keyCode: kVK_ANSI_M, modifiers: [.command, .shift])
        try await wait(for: "Command-Shift-M did not open the native History sheet") {
            model.showHistory && window.openModal != nil
        }
        try await Task.sleep(for: .milliseconds(350))
        if let sheet = window.openModal { try capture(sheet) }
        model.insertHistoryCommand(command)
        try await wait(for: "The History sheet did not restore the selected Shell") {
            !model.showHistory && window.openModal == nil && first.attachedPlatformView.map { window.firstResponder === $0 } == true
        }
        try require((try? String(contentsOf: marker, encoding: .utf8)) == "foreloop-history-alpha",
                    "Inserting a command executed it before Enter")
        try require(first.sendKey(.enter), "The Shell refused Enter after history insertion")
        try await wait(for: "The inserted command did not reach the Shell") {
            (try? String(contentsOf: marker, encoding: .utf8)) == "foreloop-history-alphaforeloop-history-alpha"
        }
        model.setShellHistoryRecording(false)
        try runShell(": foreloop-history-disabled", in: first)
        try await Task.sleep(for: .milliseconds(450))
        let disabled = try await ShellHistory.search(in: history, query: "foreloop-history-disabled")
        try require(disabled.isEmpty, "Disabling recording did not affect the already-running shell")

        try "Two real zsh project sessions recorded commands in the local history journal. Fuzzy and per-project search matched the expected commands. Private and credential-like input stayed out of the journal. Inserting history restored terminal focus and did not execute until Enter. Disabling recording stopped an already-running shell from adding entries.\n"
            .write(to: directory.appendingPathComponent("history-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkTerminalLinks() async throws {
        guard let terminal = model.activeSpace.terminalState,
              let view = terminal.attachedPlatformView as? ForeloopTerminalView else { throw Failure("No terminal view") }
        let oldHandler = model.openTerminalLink
        var opened: [TerminalLink] = []
        model.openTerminalLink = { opened.append($0) }
        defer {
            model.openTerminalLink = oldHandler
            try? runShell("printf '\\033[?1049l'", in: terminal)
        }
        let web = URL(string: "https://example.invalid/foreloop-link")!
        try runShell("PS1='' RPROMPT='' PROMPT_EOL_MARK=''; printf '\\033[?1049h\\033[H\\033]8;;\(web.absoluteString)\\aForeloop link\\033]8;;\\a'", in: terminal)
        try await Task.sleep(for: .milliseconds(450))
        let point = view.convert(NSPoint(x: 36, y: view.bounds.height - 25), to: nil)
        func mouse(_ type: NSEvent.EventType, flags: NSEvent.ModifierFlags = .command) throws -> NSEvent {
            guard let result = NSEvent.mouseEvent(with: type, location: point, modifierFlags: flags,
                                                   timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                   context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else {
                throw Failure("Could not form the native link click")
            }
            return result
        }
        view.mouseMoved(with: try mouse(.mouseMoved))
        view.mouseDown(with: try mouse(.leftMouseDown))
        view.mouseUp(with: try mouse(.leftMouseUp))
        try await wait(for: "Command-click did not route the terminal hyperlink") { opened == [.browser(web)] }

        let file = directory.appendingPathComponent("Foreloop Link Fixture.txt")
        try "Local path fixture\n".write(to: file, atomically: true, encoding: .utf8)
        try runShell("printf '\\033[2J\\033[H%s' \(quote(file.path + ":2:1"))", in: terminal)
        try await Task.sleep(for: .milliseconds(250))
        try require(terminal.performBindingAction("select_all"), "Could not select the local fixture path")
        let menu = view.menu(for: try mouse(.rightMouseDown, flags: []))
        guard let menu, let index = menu.items.firstIndex(where: { $0.title == "Reveal in Finder" }) else {
            throw Failure("The terminal selection did not offer to reveal the fixture path")
        }
        menu.performActionForItem(at: index)
        try require(opened == [.browser(web), .file(file.resolvingSymlinksInPath())], "The file action opened the wrong path")
        try "A native Command-click routed an OSC 8 hyperlink. The terminal selection context menu resolved a local file path with a line and column suffix. Both destinations were verified without opening a browser or Finder.\n"
            .write(to: directory.appendingPathComponent("terminal-links-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkCommandPaletteKeys(capture: (NSWindow) throws -> Void) async throws {
        let original = model.activeSpace.terminalState
        let originalID = model.activeSpaceID
        try await sendShortcut("k", keyCode: kVK_ANSI_K, modifiers: .command)
        try await wait(for: "Command-K did not open and focus the command palette") {
            model.workspaceSheet == .commandPalette && (window.openModal?.firstResponder as? NSTextView)?.isFieldEditor == true
        }
        guard let sheet = window.openModal, let editor = sheet.firstResponder as? NSTextView else {
            throw Failure("The command palette had no searchable field")
        }
        try capture(sheet)
        editor.insertText("Gemi", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await Task.sleep(for: .milliseconds(120))
        try await sendShortcut("\r", keyCode: kVK_Return, modifiers: [], targetWindow: sheet)
        try await wait(for: "Return did not select the matching Space (active: \(model.activeSpaceID), sheet: \(model.workspaceSheet != nil))") {
            model.activeSpaceID == "gemini" && model.workspaceSheet == nil && window.openModal == nil
        }
        try await sendShortcut("k", keyCode: kVK_ANSI_K, modifiers: .command)
        try await wait(for: "Command-K did not reopen the command palette") { window.openModal != nil }
        guard let secondSheet = window.openModal else { throw Failure("The palette was missing") }
        try await sendShortcut("\u{1B}", keyCode: kVK_Escape, modifiers: [], targetWindow: secondSheet)
        try await wait(for: "Escape did not dismiss the command palette") { window.openModal == nil && model.workspaceSheet == nil }
        try require(model.activeSpaceID == "gemini", "Dismissing the palette changed Spaces")
        model.selectSpace(id: originalID)
        try await wait(for: "The original Space did not resume its live terminal") {
            model.activeSpaceID == originalID && model.activeSpace.terminalState === original
                && original?.attachedPlatformView.map { window.firstResponder === $0 } == true
        }
        try "Command-K opened the command palette with its search focused, typing Gemi put the Gemini Space first and Return switched to it. Escape closed it without a choice. Returning to the original Space restored its live terminal.\n"
            .write(to: directory.appendingPathComponent("space-picker-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkShortcuts() async throws {
        let binding = TerminalShortcut(keyCode: UInt16(kVK_ANSI_K), key: "k", modifiers: [.option, .command])
        try require(!model.setShortcut(model.shortcut(.newTab), for: .commandPalette), "A duplicate shortcut was accepted")
        try require(model.setShortcut(binding, for: .commandPalette), "The custom command palette shortcut was rejected")
        let config = try TerminalSettings.read(from: directory.appendingPathComponent("Terminal.json"))
        try require(config.shortcuts?[WorkspaceCommand.commandPalette.rawValue] == binding, "The custom shortcut was not saved")
        // A binding saved before the palette (#66) is still found under the Space picker's old name.
        try require(WorkspaceCommand.commandPalette.rawValue == "spacePicker", "The palette's shortcut is saved under a new name")
        try await sendShortcut("k", keyCode: kVK_ANSI_K, modifiers: .command)
        try require(model.workspaceSheet == nil, "The previous shortcut was still active after rebinding")
        try await sendShortcut("k", keyCode: kVK_ANSI_K, modifiers: [.option, .command])
        try await wait(for: "The custom shortcut did not open the command palette") {
            model.workspaceSheet == .commandPalette && window.openModal != nil
        }
        model.workspaceSheet = nil
        try await wait(for: "The chooser did not close during shortcut reset") { window.openModal == nil }
        try require(model.setShortcut(nil, for: .commandPalette), "The original shortcut could not be restored")
        try await sendShortcut("k", keyCode: kVK_ANSI_K, modifiers: .command)
        try await wait(for: "The restored shortcut did not open the command palette") { model.workspaceSheet == .commandPalette }
        model.workspaceSheet = nil
        try await wait(for: "The chooser did not dismiss") { window.openModal == nil }
        let menuShortcuts = try checkMenuShortcuts()
        try ("Foreloop rejected a duplicate binding. The new binding was saved and opened the command palette, the old binding was released, and resetting restored the default.\n"
            + menuShortcuts.map { "With the terminal focused, \($0).\n" }.joined())
            .write(to: directory.appendingPathComponent("shortcuts-report.txt"), atomically: true, encoding: .utf8)
    }

    /// With the terminal focused, the menu bar's Quit, Hide, Hide Others, Minimize and Enter Full Screen shortcuts get
    /// past the terminal instead of being kept by its engine, which bound Command-Q and Control-Command-F to actions
    /// that never reached the app. The key goes the way AppKit sends it, the window first and then the menu bar. Quit
    /// and the two Hides go on to their menu items, each pointed at a recorder for that one press so nothing quits or
    /// hides. Minimize and Enter Full Screen stop once the window has let them through: AppKit's Window and View menus
    /// run their own items whatever the item points at, and a probe must not minimize or fill the screen.
    private func checkMenuShortcuts() throws -> [String] {
        guard let menu = NSApp.mainMenu, let view = shell.attachedPlatformView else {
            throw Failure("The menu bar or the Shell's terminal view was unavailable")
        }
        try require(window.makeFirstResponder(view), "The Shell's terminal did not take keyboard focus")
        final class Recorder: NSObject {
            var hits = 0
            @objc func hit(_ sender: Any?) { hits += 1 }
        }
        func items(in menu: NSMenu) -> [NSMenuItem] {
            menu.items.flatMap { item in [item] + (item.submenu.map(items(in:)) ?? []) }
        }
        let checked: [(action: Selector, name: String, toMenu: Bool)] = [
            (#selector(NSApplication.terminate(_:)), "Quit", true), (#selector(NSApplication.hide(_:)), "Hide", true),
            (#selector(NSApplication.hideOtherApplications(_:)), "Hide Others", true),
            (#selector(NSWindow.performMiniaturize(_:)), "Minimize", false),
            (#selector(NSWindow.toggleFullScreen(_:)), "Enter Full Screen", false),
        ]
        let keyCodes: [Character: Int] = ["q": kVK_ANSI_Q, "h": kVK_ANSI_H, "m": kVK_ANSI_M, "f": kVK_ANSI_F]
        var reached: [String] = []
        for (action, name, toMenu) in checked {
            guard let item = items(in: menu).first(where: { $0.action == action && !$0.keyEquivalent.isEmpty }) else {
                // macOS adds Enter Full Screen to the View menu only when a window can go full screen.
                try require(action == #selector(NSWindow.toggleFullScreen(_:)), "The menu bar has no \(name) shortcut")
                continue
            }
            let key = item.keyEquivalent.lowercased()
            let flags = item.keyEquivalentModifierMask
            guard let letter = key.first, let keyCode = keyCodes[letter], let scalar = letter.asciiValue else {
                throw Failure("\(name)'s shortcut \(key) is not one this check knows")
            }
            let typed = flags.contains(.control) ? String(UnicodeScalar(scalar & 0x1F)) : key
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                               timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil, characters: typed,
                                               charactersIgnoringModifiers: key, isARepeat: false,
                                               keyCode: UInt16(keyCode)) else {
                throw Failure("Could not create the \(name) key event")
            }
            let recorder = Recorder()
            let (target, original) = (item.target, item.action)
            item.target = recorder
            item.action = #selector(Recorder.hit(_:))
            defer { item.target = target; item.action = original }
            let keptByWindow = window.performKeyEquivalent(with: event)
            let shortcut = (flags.contains(.control) ? "Control-" : "") + (flags.contains(.option) ? "Option-" : "")
                + "Command-" + key.uppercased()
            try require(!keptByWindow, "\(shortcut) (\(name)) was kept by the focused terminal")
            try require(window.firstResponder === view, "\(shortcut) took keyboard focus from the terminal")
            guard toMenu else {
                reached.append("\(shortcut) (\(name)) got past the terminal to the menu bar")
                continue
            }
            try require(menu.performKeyEquivalent(with: event) && recorder.hits == 1,
                        "\(shortcut) did not reach the menu bar's \(name)")
            reached.append("\(shortcut) (\(name)) reached its menu item")
        }
        // macOS's full screen shortcut gets past the terminal even when no menu lists it.
        if !reached.contains(where: { $0.hasPrefix("Control-Command-F") }) {
            guard let fullScreen = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control, .command],
                                                    timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: window.windowNumber, context: nil, characters: "\u{06}",
                                                    charactersIgnoringModifiers: "f", isARepeat: false,
                                                    keyCode: UInt16(kVK_ANSI_F)) else {
                throw Failure("Could not create the Control-Command-F key event")
            }
            try require(!window.performKeyEquivalent(with: fullScreen),
                        "Control-Command-F (Enter Full Screen) was kept by the focused terminal")
            reached.append("Control-Command-F (Enter Full Screen) got past the terminal")
        }
        return reached
    }

    func checkLookResets(capture: (String) throws -> Void) async throws {
        let original = model.look
        let category = model.lookCategory
        defer {
            model.closeFloatingWindow(.looks)
            model.lookCategory = category
            model.look = original
        }
        model.selectSpace(id: "shell")
        let ui = ProbeControls(window: window)
        await ProbeControls.exposeNativeHierarchy()
        let fonts = LookFonts.families(including: "Monaco")
        guard fonts.first == WorkspaceLook.defaultFont, fonts.filter({ $0 == WorkspaceLook.defaultFont }).count == 1,
              NSFontManager.shared.font(withFamily: WorkspaceLook.defaultFont, traits: [], weight: 5, size: 13)?.familyName == WorkspaceLook.defaultFont,
              let surface = shell.surface else { throw Failure("Default typeface is missing or duplicated") }
        let url = directory.appendingPathComponent("look.json")
        let config = model.terminalSettings
        for layout in WorkspaceLayout.allCases {
            var baseline = WorkspaceLook(layout == .workstation ? .paperStudio : .monoGrid)
            baseline.layout = layout
            var custom = baseline
            custom.font = "Monaco"
            custom.fontSize = 14
            custom.interfaceFont = "Georgia"
            custom.padding = 11
            custom.spaceAccents = ["shell": "#2A44C0"]
            custom.icons = .line
            model.look = custom
            model.lookCategory = .typography
            model.openFloatingWindow(.looks)
            try await Task.sleep(for: .milliseconds(520))
            try capture(layout.rawValue + "-reset-type")
            for (id, allow) in [("type", false), ("type", true), ("all", false), ("all", true)] {
                let before = model.look
                try await ui.press("looks.reset." + id)
                try await Task.sleep(for: .milliseconds(350))
                guard let ask = model.confirmation, window.openModal != nil, model.look == before else {
                    throw Failure("Missing reset confirmation in " + layout.name)
                }
                if allow { try capture(layout.rawValue + "-confirm-" + id) }
                model.answerConfirmation(ask.id, allow: allow)
                try await Task.sleep(for: .milliseconds(380))
                let expected = allow ? (id == "type" ? custom.resetting(.typography) : baseline) : before
                guard model.look == expected, try WorkspaceLook.read(from: url) == expected,
                      shell.surface === surface, model.terminalSettings == config,
                      model.controller.lastConfigurationIssue == nil else {
                    throw Failure("Incorrect reset scope or persistence in " + layout.name)
                }
            }
            model.closeFloatingWindow(.looks)
            model.openFloatingWindow(.looks)
            try await Task.sleep(for: .milliseconds(400))
            try capture(layout.rawValue + "-reset-defaults")
            model.closeFloatingWindow(.looks)
        }
        try "JetBrains Mono resolved after Monaco. Both reset scopes were cancelled and confirmed in each layout. Saved Look, settings and Shell surface checked after every action.\n"
            .write(to: directory.appendingPathComponent("look-resets.txt"), atomically: true, encoding: .utf8)
    }

    func checkLookControls(capture: (String) throws -> Void) async throws {
        model.selectSpace(id: "shell")
        let original = model.look
        let appAppearance = NSApp.appearance
        defer {
            model.setFollowSystemAppearance(false)
            NSApp.appearance = appAppearance
            model.look = original
            model.showThemeInspector = false
        }
        guard let grid = shell.surfaceSize, let surface = shell.surface else { throw Failure("The terminal grid was unavailable") }
        model.look.lineSpacing = 4
        model.look.letterSpacing = 2
        model.look.ligatures = false
        try await wait(for: "The terminal grid did not apply the configured spacing") {
            (shell.surfaceSize?.cellHeightPixels ?? 0) > grid.cellHeightPixels
                && (shell.surfaceSize?.cellWidthPixels ?? 0) > grid.cellWidthPixels
        }
        var palette = NeutralThemePreset.defaultLight.ansiPalette
        palette[1] = "#5B82E8"
        model.look.ansiPalette = palette
        model.look.interfaceFont = "Georgia"
        model.look.spaceAccents = ["shell": "#2A44C0"]
        model.look.workspaceRadius = 14
        try require(model.controller.lastConfigurationIssue == nil && shell.surface === surface,
                    "Applying custom Looks settings recreated the terminal or produced a configuration error")
        try runShell("printf '\\033[2J\\033[H\\033[41m%24s\\033[0m\\n' ''")
        try await Task.sleep(for: .milliseconds(350))
        try capture("custom-ansi-terminal")
        model.showThemeInspector = true
        model.lookCategory = .palette
        try await Task.sleep(for: .milliseconds(350))
        try capture("custom-ansi-controls")
        let persisted = try WorkspaceLook.read(from: directory.appendingPathComponent("look.json"))
        try require(persisted == model.look, "Custom Looks settings did not round-trip")
        model.expandedLookColor = nil
        model.look.selectionForeground = model.look.selectionBackground
        try require(model.look.contrast >= 4.5 && model.look.selectionContrast == 1,
                    "An unreadable selection should warn independently of the terminal text")
        try await Task.sleep(for: .milliseconds(200))
        try capture("look-selection-contrast-warning")
        model.look.selectionForeground = persisted.selectionForeground
        model.selectSpace(id: "codex")
        try require(model.workspaceStyle.spaceAccent == nil, "The Shell accent leaked into Codex")
        model.selectSpace(id: "shell")
        try require(model.workspaceStyle.spaceAccent == "#2A44C0" && shell.surface === surface,
                    "Returning to Shell did not restore its accent and terminal")

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let bitmap = CGContext(data: nil, width: 24, height: 24, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw Failure("Could not create the background image fixture")
        }
        bitmap.setFillColor(red: 0.36, green: 0.51, blue: 0.91, alpha: 1)
        bitmap.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
        let imageURL = directory.appendingPathComponent("look-image-fixture.png")
        guard let image = bitmap.makeImage(), let imageData = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw Failure("Could not encode the background image fixture")
        }
        try imageData.write(to: imageURL)
        model.setWorkspaceImage(imageURL)
        try require(model.workspaceImage != nil && model.look.backgroundImagePath == imageURL.path,
                    "The selected background image did not load")
        model.setWorkspaceImage(nil)
        try require(model.workspaceImage == nil, "The background image could not be removed")

        model.selectLook(.midnightGlass)
        model.look.lineSpacing = 3
        NSApp.appearance = NSAppearance(named: .darkAqua)
        model.setFollowSystemAppearance(true)
        NSApp.appearance = NSAppearance(named: .aqua)
        try await wait(for: "The app's light appearance did not select Paper Studio") { model.look.preset == .paperStudio }
        model.look.cursorBlinks = false
        NSApp.appearance = NSAppearance(named: .darkAqua)
        try await wait(for: "The dark appearance did not restore its edited Look") {
            model.look.preset == .midnightGlass && model.look.lineSpacing == 3
        }
        NSApp.appearance = NSAppearance(named: .aqua)
        try await wait(for: "The light appearance did not restore its edited Look") {
            model.look.preset == .paperStudio && !model.look.cursorBlinks
        }
        try require(shell.surface === surface, "Switching between paired Looks recreated the terminal")
        try "Live typographic adjustments changed the terminal cell width and height. ANSI and accent edits persisted and the Shell accent stayed scoped to its Space. Image selection and removal worked. AppKit light and dark changes restored the paired, edited Looks. The render surface survived all changes.\n"
            .write(to: directory.appendingPathComponent("look-controls-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkProjectContinuity(capture: (String) throws -> Void) async throws {
        try require(model.saveGlobalRules("Keep the original notebook intact."), "Could not isolate test instructions")
        let controls = ProbeControls(window: window)
        let folder = directory.appendingPathComponent("Field Notes")
        let docs = folder.appendingPathComponent("docs")
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        let history = String(repeating: "Previous run completed.\n", count: 3_500)
        let text = """
        # Field Notes
        Restore the map filter after reopening a field notebook.
        ## Earlier runs
        \(history)
        ## Resume here
        Check keyboard focus on the saved filter after reopening the notebook.
        ## Waiting on you
        Should the filter apply to all notebooks or only the active one?
        ## Proof
        \(history)
        FIXTURE_TOKEN=hidden-test-value
        """
        try text.write(to: docs.appendingPathComponent("NOW.md"), atomically: true, encoding: .utf8)
        try "A local notebook for recording observations.".write(to: folder.appendingPathComponent("PROJECT.md"),
                                                                  atomically: true, encoding: .utf8)
        try SessionSummary(agent: "Codex").save(reviewed: "Mouse selection passed. Keyboard focus still lands on the map.",
                                                  to: folder)
        model.spaces = model.spaces.filter { ["shell", "codex"].contains($0.id) }
        try useFixtureAgentShell(for: ["codex"], in: directory)
        model.openProject(folder, in: "codex")
        try await wait(for: "The Codex test terminal did not attach") { model.activeSpace.terminalState?.surface != nil }
        guard let original = model.activeSpace.terminalState, let tabID = model.activeSpace.activeTabID else {
            throw Failure("Missing original tab")
        }
        let draft = directory.appendingPathComponent("draft.txt")
        try runShell(" PS1='%# '; clear; bindkey -e; check_buffer() { printf '%s' \"$BUFFER\" > \(quote(draft.path)); BUFFER=''; }; zle -N check_buffer; bindkey '^X^B' check_buffer", in: original)
        try await Task.sleep(for: .milliseconds(260))
        try require(original.paste(text: "unsent draft"), "Could not stage source draft")
        let scenes: [(WorkspaceLayout, LookPreset, NSSize)] = [
            (.workstation, .paperStudio, NSSize(width: 1440, height: 900)),
            (.workstation, .midnightGlass, NSSize(width: 1440, height: 900)),
            (.severance, .midnightGlass, NSSize(width: 1024, height: 680)),
            (.roadster, .midnightGlass, NSSize(width: 1440, height: 900)),
            (.silo, .midnightGlass, NSSize(width: 1024, height: 680))
        ]
        for (layout, preset, size) in scenes {
            model.workspaceSheet = nil
            model.selectLayout(layout)
            model.selectLook(preset)
            window.setContentSize(size)
            model.showProjectHandoff()
            try await wait(for: "Move Project did not present its preview") {
                model.workspaceSheet == .handoff && window.openModal != nil
            }
            await ProbeControls.exposeNativeHierarchy()
            try await Task.sleep(for: .milliseconds(180))
            try capture("before-\(layout.rawValue)-\(preset.rawValue)")
            try await controls.press("handoff.preview")
            _ = try await controls.element("Open New Tab", enabledOnly: true)
            try await Task.sleep(for: .milliseconds(200))
            try capture("move-\(layout.rawValue)-\(preset.rawValue)")
        }
        try await controls.press("Open New Tab")
        try await wait(for: "A new destination tab did not receive the handoff") {
            model.activeHandoff != nil && model.activeSpace.terminalState !== original
                && model.activeSpace.terminalState?.surface != nil
        }
        guard let staged = model.activeHandoff else { throw Failure("Missing staged handoff") }
        let packet = try String(contentsOf: staged.file, encoding: .utf8)
        try require(packet.contains("Restore the map filter") && packet.contains("Check keyboard focus")
                    && packet.contains("all notebooks") && packet.contains("Mouse selection passed")
                    && !packet.contains("hidden-test-value") && !packet.contains("unsent draft"),
                    "Handoff lost critical context or included private text")
        try packet.write(to: directory.appendingPathComponent("packet.md"), atomically: true, encoding: .utf8)
        let destination = model.activeSpace.activeTabID
        model.selectTab(tabID)
        try require(model.activeSpace.terminalState === original && model.activeHandoff == nil,
                    "New tab replaced the original terminal or moved its draft")
        try require(original.sendKey(.x, modifiers: .ctrl) && original.sendKey(.b, modifiers: .ctrl),
                    "Unable to inspect original buffer")
        try await wait(for: "The original unsent line changed") {
            (try? String(contentsOf: draft, encoding: .utf8)) == "unsent draft"
        }
        if let destination { model.selectTab(destination) }
        try require(model.activeHandoff?.file == staged.file, "Staged packet lost on tab switch")
        guard let project = model.projects.entry(at: folder.resolvingSymlinksInPath().path) else {
            throw Failure("Could not find the receiving project")
        }
        try SessionSummary(agent: "Codex").save(reviewed: "Focus now lands on the saved filter. Verify Tab order after reopening.",
                                                  to: folder)
        let followUp = try await ProjectHandoff.preview(project: project, from: "Codex", to: "Codex",
            paths: ProjectHandoff.defaultContext, notes: "Update from owner: only the active notebook. The earlier scope question is resolved.",
            rules: model.globalRules, includePullRequest: false)
        try require(followUp.markdown.contains("Verify Tab order") && !followUp.markdown.contains("Mouse selection passed"),
                    "Returning handoff kept a superseded session instead of the latest summary")
        try followUp.markdown.write(to: directory.appendingPathComponent("follow-up.md"), atomically: true, encoding: .utf8)
        if let flag = CommandLine.arguments.firstIndex(of: "--probe-preview-port") {
            guard flag + 1 < CommandLine.arguments.count, let port = UInt16(CommandLine.arguments[flag + 1]) else {
                throw Failure("The preview check requires a local port")
            }
            model.selectTab(tabID)
            try runShell(" clear; head -n 2 docs/NOW.md; tail -n 5 docs/NOW.md | grep -v '^<!--'", in: original)
            try await checkLivePreview(port: port, controls: controls)
        }
        try "Five layout and Look checks passed. The new Codex tab received the status excerpt, pending decision and reviewed session. The source retained its terminal and unsent draft. Both panes used disposable zsh fixtures.\n"
            .write(to: directory.appendingPathComponent("continuity-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkHandoff(capture: (NSWindow) throws -> Void) async throws {
        let projectURL = directory.appendingPathComponent("handoff-check-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: projectURL.appendingPathComponent("docs"), withIntermediateDirectories: true)
        try "# Now\nCurrent task: verify a portable project.\n".write(to: projectURL.appendingPathComponent("docs/NOW.md"), atomically: true, encoding: .utf8)
        try "# Project\nA local handoff fixture.\n".write(to: projectURL.appendingPathComponent("PROJECT.md"), atomically: true, encoding: .utf8)
        try "# Rules\nUse the existing fixtures.\n".write(to: projectURL.appendingPathComponent("AGENTS.md"), atomically: true, encoding: .utf8)
        try "FIXTURE_TOKEN=handoff-credential-fixture\n".write(to: projectURL.appendingPathComponent(".env"), atomically: true, encoding: .utf8)
        try useFixtureAgentShell(for: ["claude", "codex"], in: directory)
        let root = projectURL.resolvingSymlinksInPath().path
        model.openProject(projectURL, in: "claude")
        try await wait(for: "The fixture Claude terminal did not attach") {
            model.activeSpaceID == "claude" && model.activeSpace.terminalState?.surface != nil
        }
        guard let original = model.activeSpace.terminalState, let project = model.projects.entry(at: root) else {
            throw Failure("The local source project did not open")
        }
        let originalSurface = original.surface
        guard let workspace = NSApp.mainMenu?.item(withTitle: "Workspace")?.submenu?.item(withTitle: "Project")?.submenu,
              let item = workspace.items.firstIndex(where: { $0.title == "Move Project…" }) else {
            throw Failure("Workspace did not expose Move Project")
        }
        workspace.performActionForItem(at: item)
        try await wait(for: "Move Project did not open a native handoff preview") {
            model.workspaceSheet == .handoff && model.handoffProject == project && window.openModal != nil
        }
        if let sheet = window.openModal { try capture(sheet) }

        let paths = ProjectHandoff.defaultContext + [".env"]
        let packet = try ProjectHandoff.prepare(project: project, from: "Claude", to: "Codex", paths: paths,
                                                branch: "fixture-main", workingTree: "Changes", notes: "Continue with the local proof.")
        try require(packet.sources.map(\.relativePath) == ["docs/NOW.md", "PROJECT.md", "AGENTS.md"]
                    && packet.markdown.contains("verify a portable project") && !packet.markdown.contains("handoff-credential-fixture"),
                    "The handoff packet omitted required context or included fixture credentials")
        try require(model.openHandoff(packet, targetID: "codex", contextPaths: paths), "Opening the target handoff failed")
        try await wait(for: "The target project was not open in Codex") {
            model.activeSpaceID == "codex" && model.activeSpace.terminalState?.surface != nil && window.openModal == nil
        }
        guard let target = model.activeSpace.terminalState, target !== original, let staged = model.activeHandoff else {
            throw Failure("The prepared packet was not attached to the target pane")
        }
        let receivedPacket = try String(contentsOf: staged.file, encoding: .utf8)
        try require(receivedPacket == packet.markdown && model.activeSpace.sessionDirectory == root,
                    "The target did not receive the same packet and folder")
        let typed = directory.appendingPathComponent("handoff-edit-buffer-\(UUID()).txt")
        try runShell("bindkey -e; foreloop_handoff_probe() { printf '%s' \"$BUFFER\" > \(quote(typed.path)); BUFFER=''; }; zle -N foreloop_handoff_probe; bindkey '^X^B' foreloop_handoff_probe", in: target)
        try await Task.sleep(for: .milliseconds(200))
        model.insertHandoff()
        try require(target.sendKey(.x, modifiers: .ctrl) && target.sendKey(.b, modifiers: .ctrl),
                    "The fixture could not read the pending input without executing it")
        try await wait(for: "The handoff packet path was not inserted into the target prompt") {
            (try? String(contentsOf: typed, encoding: .utf8))?.contains(staged.file.path) == true
        }
        let pending = try String(contentsOf: typed, encoding: .utf8)
        try require(!pending.contains(where: \.isNewline) && !pending.contains("Current task:"),
                    "Handoff prefill did not stay on one input line")

        let returning = try ProjectHandoff.prepare(project: project, from: "Codex", to: "Claude", paths: paths,
                                                   branch: "fixture-main", workingTree: "Changes", notes: "Verified the return path.")
        try require(model.openHandoff(returning, targetID: "claude", contextPaths: paths), "Returning to the original Space failed")
        try require(model.activeSpace.terminalState === original && original.surface === originalSurface && model.activeHandoff?.from == "Codex",
                    "The round-trip replaced the original Claude terminal")
        try "A project moved from a shell-backed Claude Space to a shell-backed Codex Space and back. The context packet preserved selected project documents, skipped a credential fixture, and staged only a single editable line. The original terminal surface remained mounted. No agent process or model prompt was used.\n"
            .write(to: directory.appendingPathComponent("project-handoff-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkProjectContext(capture: (NSWindow) throws -> Void) async throws {
        let folder = directory.appendingPathComponent("context-check-\(UUID())").appendingPathComponent("Context Project", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let rules = "# Fixture rules\nKeep the existing Gemini instructions.\n"
        let custom = "# Gemini project instructions\nRead rules before editing.\n"
        try rules.write(to: folder.appendingPathComponent("AGENTS.md"), atomically: true, encoding: .utf8)
        try custom.write(to: folder.appendingPathComponent("GEMINI.md"), atomically: true, encoding: .utf8)
        model.openProject(folder, in: "shell")
        try await wait(for: "Project shell was unavailable") {
            model.activeSpaceID == "shell" && model.activeSpace.terminalState?.surface != nil
        }
        guard let terminal = model.activeSpace.terminalState,
              let project = model.projects.entry(at: folder.resolvingSymlinksInPath().path),
              let workspace = NSApp.mainMenu?.item(withTitle: "Workspace")?.submenu?.item(withTitle: "Project")?.submenu,
              let item = workspace.items.firstIndex(where: { $0.title == "Project Context…" }) else {
            throw Failure("Workspace did not expose Project Context")
        }
        workspace.performActionForItem(at: item)
        try await wait(for: "Project Context did not open in the native window") {
            model.workspaceSheet == .projectContext && model.inspectedProject == project && window.openModal != nil
        }
        let plan = try AgentContextSync.preview(in: folder)
        try require(plan.sourceAvailable && plan.entries.map(\.status) == [.missing, .present],
                    "The project context preview did not distinguish missing and existing files")
        if let sheet = window.openModal { try capture(sheet) }
        let paths = ["AGENTS.md", "PROJECT.md", "docs/NOW.md"]
        try require(model.saveProjectContextPaths(paths, for: project)
                    && model.projects.entry(at: project.path)?.contextFiles == paths,
                    "The saved handoff list did not retain its order")
        let created = try AgentContextSync.create(.claude, in: folder)
        let skipped = try !AgentContextSync.create(.gemini, in: folder)
        let claude = try String(contentsOf: folder.appendingPathComponent("CLAUDE.md"), encoding: .utf8)
        let gemini = try String(contentsOf: folder.appendingPathComponent("GEMINI.md"), encoding: .utf8)
        try require(created && skipped && claude.contains("\n@AGENTS.md\n") && gemini == custom,
                    "Context sync did not create the import while preserving the existing file")
        model.workspaceSheet = nil
        try await wait(for: "Closing Project Context replaced the terminal") {
            window.openModal == nil && model.activeSpace.terminalState === terminal
        }
        try "Project Context opened from the native Workspace menu. The ordered set was saved, the missing Claude import was created, and handwritten Gemini instructions were preserved. The shell remained attached. No model request was sent.\n"
            .write(to: directory.appendingPathComponent("project-context-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkProjectMemory(capture: (NSWindow) throws -> Void) async throws {
        let folder = directory.appendingPathComponent("memory-check-\(UUID())").appendingPathComponent("Memory Project", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try require(tryGit(["-C", folder.path, "init", "--quiet", "--template="]), "The memory Git fixture did not initialize")
        let note = try ProjectMemory.add(title: "Keep project notes local", body: "Save decisions as project Markdown.", to: folder)
        let reloaded = try ProjectMemory.notes(in: folder)
        try require(reloaded.first?.id == note.id && reloaded.first?.markdown == note.markdown, "Project memory did not reload the saved Markdown")
        try require(tryGit(["-C", folder.path, "check-ignore", "--quiet", "--", note.relativePath]),
                    "Git did not ignore the saved project memory fixture")
        model.openProject(folder, in: "shell")
        try await wait(for: "The memory project did not attach") {
            model.activeSpaceID == "shell" && model.activeSpace.terminalState?.surface != nil
        }
        guard let terminal = model.activeSpace.terminalState,
              let project = model.projects.entry(at: folder.resolvingSymlinksInPath().path),
              let workspace = NSApp.mainMenu?.item(withTitle: "Workspace")?.submenu?.item(withTitle: "Project")?.submenu,
              let item = workspace.items.firstIndex(where: { $0.title == "Project Memory…" }) else {
            throw Failure("Workspace did not expose Project Memory")
        }
        workspace.performActionForItem(at: item)
        try await wait(for: "Project Memory did not open in the native window") {
            model.workspaceSheet == .projectMemory && model.inspectedProject == project && window.openModal != nil
        }
        try await Task.sleep(for: .milliseconds(300))
        guard let sheet = window.openModal, let modal = ModalRegistry.frame(in: sheet) else {
            throw Failure("Memory sheet unavailable")
        }
        try capture(sheet)
        try click(NSPoint(x: modal.maxX - 80, y: modal.minY + 22), in: sheet)
        try await wait(for: "The selected note did not join the context set") {
            model.projects.entry(at: project.path)?.contextFiles?.contains(note.relativePath) == true
        }
        let paths = model.projects.entry(at: project.path)?.contextFiles ?? []
        let packet = try ProjectHandoff.prepare(project: project, from: "Shell", to: "Codex", paths: paths,
                                                branch: nil, workingTree: nil, notes: "")
        try require(packet.sources.first?.contents == note.markdown, "The handoff did not include the selected memory note")
        model.workspaceSheet = nil
        try await wait(for: "Closing Project Memory replaced the terminal") {
            window.openModal == nil && model.activeSpace.terminalState === terminal
        }
        try "Project Memory opened from the native Workspace menu. A Markdown note reloaded from disk, Git ignored it, and the native Include in Handoff button added it to the reviewable packet. The shell remained attached.\n"
            .write(to: directory.appendingPathComponent("project-memory-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkProjectFiles(capture: (NSWindow, String) throws -> Void) async throws {
        let folder = directory.appendingPathComponent("files-check-\(UUID())").appendingPathComponent("Files Project", isDirectory: true)
        let docs = folder.appendingPathComponent("docs")
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        let fixture = folder.appendingPathComponent("Read Me.md")
        try "# Foreloop preview fixture\n\nLocal Markdown for Quick Look.\n".write(to: fixture, atomically: true, encoding: .utf8)
        try "Folder fixture.\n".write(to: docs.appendingPathComponent("notes.md"), atomically: true, encoding: .utf8)
        try require(tryGit(["-C", folder.path, "init", "--quiet", "--template="]), "The file browser Git fixture did not initialize")
        model.openProject(folder, in: "shell")
        try await wait(for: "The files project did not attach") {
            model.activeSpaceID == "shell" && model.activeSpace.terminalState?.surface != nil
        }
        guard let terminal = model.activeSpace.terminalState,
              let project = model.projects.entry(at: folder.resolvingSymlinksInPath().path),
              let workspace = NSApp.mainMenu?.item(withTitle: "Workspace")?.submenu?.item(withTitle: "Project")?.submenu,
              let item = workspace.items.firstIndex(where: { $0.title == "Project Files" }),
              window.contentView != nil else { throw Failure("Workspace did not expose Project Files") }
        let store = try ProjectFiles(project: project)
        guard let file = store.entry(at: "Read Me.md") else { throw Failure("The file browser did not resolve the Markdown fixture") }
        let changes = ProjectGitChanges.load(project)
        try require(changes?.files["Read Me.md"] == "??", "The untracked file was absent from Git status")
        workspace.performActionForItem(at: item)
        try await wait(for: "Project Files did not open in the native workspace") { model.fileBrowserProject == project }
        try await Task.sleep(for: .milliseconds(350))
        try capture(window, "project-files")

        let bufferURL = directory.appendingPathComponent("file-path-\(UUID()).txt")
        try runShell("bindkey -e; foreloop_file_probe() { printf '%s' \"$BUFFER\" > \(quote(bufferURL.path)); BUFFER=''; }; zle -N foreloop_file_probe; bindkey '^X^B' foreloop_file_probe", in: terminal)
        try await Task.sleep(for: .milliseconds(180))
        model.insertProjectFile(file, from: project)
        try require(terminal.sendKey(.x, modifiers: .ctrl) && terminal.sendKey(.b, modifiers: .ctrl),
                    "The fixture could not inspect the path without executing it")
        try await wait(for: "The selected path was not inserted as editable text") {
            (try? String(contentsOf: bufferURL, encoding: .utf8)) == quote(file.url.path)
        }
        try require(model.previewProjectFile(file, from: project), "The selected file was rejected for Quick Look")
        try await wait(for: "Quick Look did not open in the workspace") {
            model.workspaceSheet == .filePreview && model.projectFilePreview == file && window.openModal != nil
        }
        func previews(_ view: NSView) -> [QLPreviewView] {
            if let preview = view as? QLPreviewView { return [preview] }
            return view.subviews.flatMap(previews)
        }
        func quickLook() -> QLPreviewView? {
            NSApp.windows.filter(\.isVisible).compactMap(\.contentView).flatMap(previews).first {
                $0.previewItem?.previewItemURL == file.url
            }
        }
        try await wait(for: "Quick Look did not receive the selected Markdown file") { quickLook() != nil }
        try await Task.sleep(for: .milliseconds(800))
        if let preview = quickLook()?.window { try capture(preview, "project-quick-look") }
        model.workspaceSheet = nil
        try await wait(for: "The file preview did not close") { window.openModal == nil }
        model.closeProjectFiles()
        try require(model.activeSpace.terminalState === terminal, "Closing Project Files replaced the terminal")
        try "Project Files opened alongside the retained terminal. The Git change reader identified the untracked Markdown, and Insert Path wrote its safely quoted path into the shell’s editable prompt. Quick Look received the selected file. No command ran for the inserted path.\n"
            .write(to: directory.appendingPathComponent("project-files-report.txt"), atomically: true, encoding: .utf8)
    }

    private func checkSkillRelay(project: URL) async throws -> Int {
        guard let store = model.skillActivity else { throw Failure("No probe skill activity store") }
        let existing = model.liveSkillSessions
        let meters = model.useClaudeContext
        model.useClaudeContext = false
        defer { model.useClaudeContext = meters }
        let pane = TerminalPane(state: shell, directory: project.path, runsAgent: true)
        let arguments = model.claudeArguments(for: pane, in: project.path)
        guard let session = model.liveSkillSessions.subtracting(existing).first,
              let settings = arguments.last,
              let object = try JSONSerialization.jsonObject(with: Data(settings.utf8)) as? [String: Any],
              let hooks = object["hooks"] as? [String: [[String: Any]]] else { throw Failure("Claude launch did not register skills") }
        defer { try? store.closeSession(session) }
        let before = try store.reading(skillNames: ["batch-runs"], liveSessions: model.liveSkillSessions)
        for event in ["PreToolUse", "PreToolUse", "PostToolUse"] {
            guard let group = hooks[event]?.first(where: { $0["matcher"] as? String == "Skill" }),
                  let command = (group["hooks"] as? [[String: Any]])?.first?["command"] as? String else {
                throw Failure("Claude settings omitted the skill hook")
            }
            let json = """
                {"session_id":"probe","hook_event_name":"\(event)","tool_name":"Skill","tool_use_id":"fixture",
                 "tool_input":{"skill":"batch-runs","args":"ignored"}}
                """
            try await ForeloopPilotApp.sendContextFixture(json, to: command)
            let current = try store.reading(skillNames: ["batch-runs"], liveSessions: model.liveSkillSessions)
            try require(current.count == before.count + 1 && current.active == (event == "PreToolUse" ? 1 : 0),
                        "The live skill lifecycle did not match the provider hook")
        }
        return before.count + 1
    }

    func checkSkills(capture: (NSWindow) throws -> Void) async throws {
        let home = directory.appendingPathComponent("skills-check-\(UUID())", isDirectory: true)
        let canonical = home.appendingPathComponent(".agents/skills/batch-runs", isDirectory: true)
        let adapter = home.appendingPathComponent(".claude/skills", isDirectory: true)
        let another = home.appendingPathComponent(".agents/skills/file-review", isDirectory: true)
        for folder in [canonical, adapter, another] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try "---\nname: batch-runs\ndescription: Process local fixtures in batches.\n---\n# Batch Runs\n\nReview inputs before running.\n"
            .write(to: canonical.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
        try "---\nname: archive-review\n---\n# File review\n".write(to: another.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: adapter.appendingPathComponent("batch-runs"), withDestinationURL: canonical)
        let projectURL = home.appendingPathComponent("Skills Project", isDirectory: true)
        try FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)
        model.openProject(projectURL, in: "shell")
        try await wait(for: "The Skills Project shell did not attach") { model.activeSpace.terminalState?.surface != nil }
        let original = model.activeSpace.terminalState
        let homeBefore = model.skillHome
        model.skillHome = home
        defer { model.skillHome = homeBefore }
        guard let workspace = NSApp.mainMenu?.item(withTitle: "Workspace")?.submenu?.item(withTitle: "Set Up Foreloop")?.submenu,
              let item = workspace.items.firstIndex(where: { $0.title == "Skills Library…" }) else {
            throw Failure("Workspace did not expose Skills Library")
        }
        workspace.performActionForItem(at: item)
        try await wait(for: "The Skills Library did not open and focus the search field") {
            model.workspaceSheet == .skillLibrary && (window.openModal?.firstResponder as? NSTextView)?.isFieldEditor == true
        }
        let invocationCount = try await checkSkillRelay(project: projectURL)
        let roots = SkillLibrary.localRoots(home: home, projects: [])
        let scan = try SkillLibrary.scan(roots)
        try require(scan.map(\.name) == ["archive-review", "batch-runs"]
                    && scan.last?.locations.map(\.label) == ["Shared", "Claude Code"],
                    "The catalog did not deduplicate the canonical skill")
        guard let registered = model.projects.entry(at: projectURL.resolvingSymlinksInPath().path),
              let skill = scan.last else { throw Failure("The skill project was unavailable") }
        try SkillLinks.link(skill, target: .gemini, project: registered)
        let linked = try SkillLinks.status(skill, target: .gemini, project: registered)
        try require(linked == .managed, "Project skill linkage was not recognized")
        guard let sheet = window.openModal else { throw Failure("Skills sheet unavailable") }
        try await waitForVisible(["archive-review", "File review"], in: sheet)
        (sheet.firstResponder as? NSTextView)?.insertText("batch", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await waitForVisible(["batch-runs", "Process local fixtures"], in: sheet)
        try await sendShortcut("\r", keyCode: kVK_Return, modifiers: [], targetWindow: sheet)
        let noun = invocationCount == 1 ? "invocation" : "invocations"
        // Read the exact digit from the rendered control. OCR can confuse a single invocation with a letter.
        do {
            await ProbeControls.exposeNativeHierarchy()
            let activity = try await ProbeControls(window: sheet).element("skill-activity")
            try await wait(for: "Skills activity did not expose the invocation count and state") {
                let value = activity.value(forKey: "accessibilityValue")
                let headline = value as? String ?? (value as? NSAttributedString)?.string ?? ""
                return headline.contains("Claude Code") && headline.contains("\(invocationCount) \(noun)") && headline.contains("Idle")
            }
            try await waitForVisible(["Claude Code", "invocation", "Idle", "Not tracked"], in: sheet)
        } catch {
            try capture(sheet)
            throw error
        }
        try capture(sheet)
        try SkillLinks.unlink(skill, target: .gemini, project: registered)
        let cleared = try SkillLinks.status(skill, target: .gemini, project: registered)
        try require(cleared == .unlinked, "The app-managed link did not clear")
        model.workspaceSheet = nil
        try await wait(for: "Closing Skills Library replaced the terminal") {
            window.openModal == nil && model.activeSpace.terminalState === original
        }
        try "Skills Library opened from the native Workspace menu. The fixture indexed two skills and displayed the canonical source after a keyboard search. The normal Claude launch settings dispatched start, duplicate start, and completion to the app receiver. The count increased once, activity cleared, and the project link was recognized and removed.\n"
            .write(to: directory.appendingPathComponent("skills-library-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkCustomSpace(capture: (NSWindow, String) throws -> Void) async throws {
        let original = model.activeSpace.terminalState
        let count = model.spaces.count
        guard let menu = NSApp.mainMenu?.item(withTitle: "Spaces")?.submenu,
              let item = menu.items.firstIndex(where: { $0.title == "Add Custom Space…" }) else {
            throw Failure("The Spaces menu did not expose the adapter editor")
        }
        menu.performActionForItem(at: item)
        try await wait(for: "The custom Space editor did not open") {
            model.workspaceSheet == .customSpace && window.openModal != nil
        }
        if let sheet = window.openModal { try capture(sheet, "custom-space-editor") }
        let proof = directory.appendingPathComponent("custom-space-\(UUID()).txt")
        var draft = CustomSpace()
        draft.name = "Local CLI \(UUID().uuidString.prefix(4))"
        draft.executable = "/bin/zsh"
        let expected = "two words & 'quote' $literal"
        draft.arguments = ["-fc", "printf '%s' \"$1\" > \"$2\"; read finished", "fixture", expected, proof.path]
        guard let saved = try model.addCustomSpace(draft), model.spaces.count == count + 1 else {
            throw Failure("The custom Space was not saved")
        }
        model.workspaceSheet = nil
        try await wait(for: "The custom Space did not appear idle before explicit Start") {
            model.activeSpaceID == saved.spaceID && model.activeSpace.terminalState == nil && window.openModal == nil
        }
        model.startActiveSpace()
        try await wait(for: "The custom CLI did not receive the exact arguments") {
            (try? String(contentsOf: proof, encoding: .utf8)) == expected && model.activeSpace.terminalState?.surface != nil
        }
        let customTerminal = model.activeSpace.terminalState
        model.reloadTerminalSettings()
        try require(model.activeSpace.terminalState === customTerminal && model.terminalSettings.customSpaces?.contains(saved) == true,
                    "Reloading the saved adapter replaced its terminal")
        try capture(window, "custom-space")
        model.selectSpace(id: "shell")
        try require(model.activeSpace.terminalState === original, "Adding the CLI replaced the original Shell")
        try "The native Spaces menu opened the adapter editor. The custom Space saved without launching, then started a local CLI with the exact argument boundaries. Reloading preserved the custom PTY, and returning preserved the original Shell.\n"
            .write(to: directory.appendingPathComponent("custom-space-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkWorkspaceModes(capture: (String) throws -> Void) async throws {
        model.selectSpace(id: "shell")
        let runtime = model.activeSpace
        guard let original = runtime.terminalState else { throw Failure("Workspace modes had no live terminal") }
        model.splitPane(.right)
        try await wait(for: "The Workspace modes test did not attach the split") {
            runtime.terminalState !== original && runtime.terminalState?.surface != nil && original.isSurfaceVisible
        }
        guard let split = runtime.terminalState,
              let layout = NSApp.mainMenu?.item(withTitle: "Layout")?.submenu else {
            throw Failure("The Layout menu was unavailable")
        }
        let originalSurface = original.surface
        let splitSurface = split.surface
        func choose(_ mode: WorkspaceMode) throws {
            let supported = layout.items.compactMap(\.submenu).first { $0.item(withTitle: mode.name) != nil } ?? layout
            guard let index = supported.items.firstIndex(where: { $0.title == mode.name }) else {
                throw Failure("The Layout menu did not expose \(mode.name)")
            }
            supported.performActionForItem(at: index)
        }
        try choose(.classic)
        try await wait(for: "Classic did not preserve both split surfaces") {
            model.workspaceMode == .classic && original.isSurfaceVisible && split.isSurfaceVisible
        }
        try await Task.sleep(for: .milliseconds(200))
        try capture("workspace-classic")
        try choose(.focus)
        try await wait(for: "Focus did not render only the selected pane") {
            model.workspaceMode == .focus && !original.isSurfaceVisible && split.isSurfaceVisible
        }
        try await Task.sleep(for: .milliseconds(200))
        try capture("workspace-focus")
        model.reloadTerminalSettings()
        try require(model.workspaceMode == .focus && runtime.terminalState === split, "The Workspace mode did not persist")
        try choose(.studio)
        try await wait(for: "Studio did not restore the original split") {
            model.workspaceMode == .studio && original.isSurfaceVisible && split.isSurfaceVisible
                && original.surface === originalSurface && split.surface === splitSurface
        }
        try capture("workspace-studio")
        try "The native Layout menu switched through Classic, Focus and Studio. Focus suspended the other split surface. Returning to Studio revealed both original terminal surfaces, and reloading settings retained the selected mode.\n"
            .write(to: directory.appendingPathComponent("workspace-modes-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkCommandActivity(capture: (NSWindow) throws -> Void) async throws {
        model.selectSpace(id: "shell")
        guard let terminal = model.activeSpace.terminalState else { throw Failure("Shell unavailable for command activity") }
        try runShell("/usr/bin/seq 1 120; /bin/sleep 0.22; /bin/zsh -fc 'exit 7'", in: terminal)
        try await wait(for: "The Shell did not report its real exit status and duration") {
            terminal.lastCommandExitCode == 7 && (terminal.lastCommandDurationNanos ?? 0) >= 160_000_000
        }
        guard let menu = NSApp.mainMenu?.item(withTitle: "Terminal")?.submenu,
              let open = menu.items.firstIndex(where: { $0.title == "Command Activity…" }),
              let previous = menu.items.firstIndex(where: { $0.title == "Previous Shell Prompt" }),
              let next = menu.items.firstIndex(where: { $0.title == "Next Shell Prompt" }),
              let bottom = terminal.scrollbar?.offset else { throw Failure("Command activity controls or scroll state unavailable") }
        menu.performActionForItem(at: open)
        try await wait(for: "The Command Activity sheet did not open") {
            model.workspaceSheet == .commandActivity && window.openModal != nil
        }
        if let sheet = window.openModal { try capture(sheet) }
        model.workspaceSheet = nil
        try await wait(for: "Closing Command Activity replaced the terminal") {
            window.openModal == nil && model.activeSpace.terminalState === terminal
        }
        menu.performActionForItem(at: previous)
        try await wait(for: "The previous prompt did not move the terminal viewport") {
            terminal.scrollbar.map { $0.offset < bottom } == true
        }
        let older = terminal.scrollbar?.offset ?? 0
        menu.performActionForItem(at: next)
        try await wait(for: "The next prompt did not return toward the latest prompt") {
            terminal.scrollbar.map { $0.offset > older } == true
        }
        try "Foreloop displayed exit status 7 and measured duration from a real shell completion. Both prompt navigation commands moved the native viewport in the expected direction, and the shell remained attached.\n"
            .write(to: directory.appendingPathComponent("command-activity-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkProjectOverview(capture: (NSWindow) throws -> Void) async throws {
        let root = directory.appendingPathComponent("overview-\(UUID())", isDirectory: true)
        let projectURL = root.appendingPathComponent("Overview Project", isDirectory: true)
        let extra = root.appendingPathComponent("Parallel worktree", isDirectory: true)
        let docs = projectURL.appendingPathComponent("docs", isDirectory: true)
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        try require(tryGit(["-C", projectURL.path, "init", "--quiet", "--template=", "--initial-branch=main"]),
                    "The Overview Git fixture did not initialize")
        try require(tryGit(["-C", projectURL.path, "worktree", "add", "--quiet", "--orphan", "-b", "parallel", extra.path]),
                    "The local worktree fixture could not be added")
        try "# Overview fixture\n".write(to: projectURL.appendingPathComponent("PROJECT.md"), atomically: true, encoding: .utf8)
        try "# Questions\nReview the local test.\n".write(to: docs.appendingPathComponent("questions.md"), atomically: true, encoding: .utf8)
        model.openProject(projectURL, in: "shell")
        try await wait(for: "The Overview project did not attach") { model.activeSpace.terminalState?.surface != nil }
        guard let terminal = model.activeSpace.terminalState,
              let project = model.projects.entry(at: projectURL.resolvingSymlinksInPath().path),
              let workspace = NSApp.mainMenu?.item(withTitle: "Workspace")?.submenu?.item(withTitle: "Project")?.submenu,
              let item = workspace.items.firstIndex(where: { $0.title == "Project Overview…" }) else {
            throw Failure("Workspace did not expose Project Overview")
        }
        let worktrees = ProjectGitChanges.worktrees(project)
        try require(worktrees?.map(\.branch) == ["main", "parallel"]
                    && ProjectGitChanges.load(project)?.files["PROJECT.md"] == "??",
                    "Overview did not read the native worktree and status metadata")
        try require(tryGit(["-C", projectURL.path, "remote", "add", "origin", "git@github.com:foreloop-fixture/overview.git"]),
                    "Could not configure the scratch GitHub origin")
        let fixtureCLI = root.appendingPathComponent("fixture-gh")
        try """
        #!/bin/sh
        [ "$1 $2 $3 $4" = "pr list --repo foreloop-fixture/overview" ] || exit 1
        printf '%s\\n' '[{"number":42,"title":"Fixture pull request","url":"https://github.com/foreloop-fixture/overview/pull/42","headRefName":"parallel","isDraft":false}]'
        """.write(to: fixtureCLI, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fixtureCLI.path)
        let requests = ProjectGitChanges.pullRequests(project, binary: fixtureCLI.path)
        try require(requests?.first?.number == 42 && requests?.first?.headRefName == "parallel",
                    "Overview did not read the local GitHub CLI fixture")
        workspace.performActionForItem(at: item)
        try await wait(for: "Project Overview did not attach to the native window") {
            model.workspaceSheet == .projectOverview && model.inspectedProject == project && window.openModal != nil
        }
        try await Task.sleep(for: .milliseconds(400))
        if let sheet = window.openModal { try capture(sheet) }
        model.workspaceSheet = nil
        try await wait(for: "Closing Project Overview replaced the terminal") {
            window.openModal == nil && model.activeSpace.terminalState === terminal
        }
        try "Project Overview opened on the native workspace. Real Git metadata showed the two worktrees and changes. A fixture GitHub CLI returned a pull request through the documented output fields, with no network call. The shell stayed attached.\n"
            .write(to: directory.appendingPathComponent("project-overview-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkTranscripts(capture: (NSWindow) throws -> Void) async throws {
        let root = directory.appendingPathComponent("transcripts-\(UUID())", isDirectory: true)
        let projectURL = root.appendingPathComponent("Transcript Project", isDirectory: true)
        try FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)
        try require(tryGit(["-C", projectURL.path, "init", "--quiet", "--template="]), "Could not initialize the transcript fixture")
        let source = root.appendingPathComponent("Gemini Design Review.md")
        try "# Design Review\n\nThe fixture compares workspace layouts.\nFIXTURE_TOKEN=transcript-private-value\n"
            .write(to: source, atomically: true, encoding: .utf8)
        let transcript = try ProjectTranscripts.preview(file: source, platform: "Gemini")
        try require(!transcript.text.contains("transcript-private-value"),
                    "The transcript preview kept a fixture credential")
        try ProjectTranscripts.save(transcript, in: projectURL)
        let path = ".foreloop/transcripts/" + transcript.id.uuidString + ".json"
        try require(tryGit(["-C", projectURL.path, "check-ignore", "--quiet", "--", path]), "Git did not ignore the transcript")
        model.openProject(projectURL, in: "shell")
        try await wait(for: "The transcript project did not attach") { model.activeSpace.terminalState?.surface != nil }
        guard let terminal = model.activeSpace.terminalState,
              let workspace = NSApp.mainMenu?.item(withTitle: "Workspace")?.submenu?.item(withTitle: "Project")?.submenu,
              let item = workspace.items.firstIndex(where: { $0.title == "Project Transcripts…" }) else {
            throw Failure("Workspace did not expose Project Transcripts")
        }
        workspace.performActionForItem(at: item)
        try await wait(for: "Project Transcripts did not open and focus the search field") {
            model.workspaceSheet == .projectTranscripts && (window.openModal?.firstResponder as? NSTextView)?.isFieldEditor == true
        }
        guard let sheet = window.openModal else { throw Failure("Transcript sheet unavailable") }
        (sheet.firstResponder as? NSTextView)?.insertText("compares workspace layouts", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await sendShortcut("\r", keyCode: kVK_Return, modifiers: [], targetWindow: sheet)
        try await Task.sleep(for: .milliseconds(300))
        try capture(sheet)
        model.workspaceSheet = nil
        try await wait(for: "Closing Project Transcripts replaced the terminal") {
            window.openModal == nil && model.activeSpace.terminalState === terminal
        }
        try "The Gemini Markdown fixture was previewed and saved to the local project. The saved transcript excluded the fixture credential and Git ignored it. Searching by conversation text opened it in the native Workspace sheet while the shell remained attached.\n"
            .write(to: directory.appendingPathComponent("project-transcripts-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkNewProject(capture: (NSWindow) throws -> Void) async throws {
        model.selectSpace(id: "shell")
        let root = directory.appendingPathComponent("new-project-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let templates = model.skillHome.appendingPathComponent(".agents/skills/work-method", isDirectory: true)
        var draft = WorkMethodProject.Draft()
        draft.name = "Template Project"
        draft.what = "Verify the installed Work Method templates."
        draft.outcome = "A new local project with its own shell."
        draft.size = .large
        let plan = try WorkMethodProject.prepare(draft, templates: templates)
        try require(plan.documents.contains(where: { $0.path == "docs/canon.md" })
                    && plan.documents.contains(where: { $0.path == "docs/NOW.md" })
                    && !plan.documents.contains(where: { $0.path == "docs/safety-register.md" }),
                    "The installed Work Method manifest did not select the Large files")
        guard let workspace = NSApp.mainMenu?.item(withTitle: "Workspace")?.submenu?.item(withTitle: "Project")?.submenu,
              let item = workspace.items.firstIndex(where: { $0.title == "New Work Method Project…" }) else {
            throw Failure("Workspace did not expose the Work Method project editor")
        }
        let original = model.activeSpace.terminalState
        workspace.performActionForItem(at: item)
        try await wait(for: "The Work Method project editor did not open") {
            model.workspaceSheet == .newProject && window.openModal != nil
        }
        if let sheet = window.openModal { try capture(sheet) }
        let generated = try WorkMethodProject.create(plan, in: root)
        let projectText = try String(contentsOf: generated.appendingPathComponent("PROJECT.md"), encoding: .utf8)
        try require(projectText.contains(draft.what) && projectText.contains(draft.outcome),
                    "The generated Work Method brief lost its inputs")
        model.workspaceSheet = nil
        model.openProject(generated, in: "shell")
        try await wait(for: "The generated project did not open in a new Shell tab") {
            model.activeSpace.terminalState !== original && model.activeSpace.terminalState?.surface != nil
                && model.activeSpace.sessionDirectory == generated.path
        }
        if let original { try require(model.activeSpace.retains(original), "The original shell was lost after opening the project") }
        try "The native Workspace menu opened New Work Method Project. The installed size manifest supplied the Large templates, the new folder contained the filled brief, and opening it started a separate Shell tab. Existing files were left alone.\n"
            .write(to: directory.appendingPathComponent("new-work-method-project-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkGlobalRules(capture: (NSWindow) throws -> Void) async throws {
        let home = directory.appendingPathComponent("rules-home-\(UUID())", isDirectory: true)
        let profile = home.appendingPathComponent(".agents/skills/work-method/profile", isDirectory: true)
        try FileManager.default.createDirectory(at: profile, withIntermediateDirectories: true)
        let source = profile.appendingPathComponent("always.md")
        let originalText = "# Work Method rules\nKeep fixture changes local.\n"
        try originalText.write(to: source, atomically: true, encoding: .utf8)
        let oldHome = model.skillHome
        model.skillHome = home
        defer { model.skillHome = oldHome }
        try require(model.saveGlobalRules(nil) && model.globalRules == originalText, "The installed rules were not loaded")
        guard let workspace = NSApp.mainMenu?.item(withTitle: "Workspace")?.submenu?.item(withTitle: "Set Up Foreloop")?.submenu,
              let item = workspace.items.firstIndex(where: { $0.title == "Global Rules…" }) else {
            throw Failure("Workspace did not expose the rules editor")
        }
        workspace.performActionForItem(at: item)
        try await wait(for: "The Global Rules editor did not open") {
            model.workspaceSheet == .globalRules && window.openModal != nil
        }
        if let sheet = window.openModal { try capture(sheet) }
        let rules = "Review every fixture before applying changes."
        try require(model.saveGlobalRules(rules), "The Foreloop rules could not be saved")
        model.reloadTerminalSettings()
        try require(model.globalRules == rules, "The saved rules did not survive settings reload")
        for name in ["Alpha", "Beta"] {
            let projectURL = home.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)
            var registry = ProjectRegistry()
            guard let entry = registry.register(projectURL) else { throw Failure("Global rules project fixture unavailable") }
            let packet = try ProjectHandoff.prepare(project: entry, from: "Claude", to: "Codex", paths: [],
                                                    branch: nil, workingTree: nil, notes: "", globalRules: model.globalRules)
            try require(packet.markdown.contains(rules), "The saved rules did not enter a project handoff")
        }
        let unchanged = try String(contentsOf: source, encoding: .utf8)
        try require(unchanged == originalText && model.saveGlobalRules(nil) && model.globalRules == originalText,
                    "Reset did not restore the preserved Work Method rules")
        model.workspaceSheet = nil
        try await wait(for: "Closing Global Rules did not restore the workspace") { window.openModal == nil }
        try "Foreloop loaded the installed rule file, persisted an editable Foreloop copy, and included the copy in both project packets. Reset restored the original Work Method file.\n"
            .write(to: directory.appendingPathComponent("global-rules-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkPlatformAccounts(capture: (NSWindow) throws -> Void) async throws {
        let fixtures = directory.appendingPathComponent("accounts-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: fixtures, withIntermediateDirectories: true)
        let claudeBinary = fixtures.appendingPathComponent("claude")
        let codexBinary = fixtures.appendingPathComponent("codex")
        let login = fixtures.appendingPathComponent("login.txt")
        let claudeScript = """
        #!/bin/sh
        case "$1 $2" in
          "--version ") printf '%s\\n' '2.1.300 (Claude Code)' ;;
          "auth status") printf '%s\\n' '{"loggedIn":false,"authMethod":"none"}'; exit 1 ;;
          "auth login") printf '%s' "$1 $2" > \(quote(login.path)); read done ;;
        esac
        """
        let codexScript = """
        #!/bin/sh
        case "$1 $2" in
          "--version ") printf '%s\\n' 'codex-cli 0.160.1' ;;
          "login status") printf '%s\\n' 'Logged in using ChatGPT' >&2 ;;
        esac
        """
        for (url, contents) in [(claudeBinary, claudeScript), (codexBinary, codexScript)] {
            try contents.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        }
        guard let claudeIndex = model.spaces.firstIndex(where: { $0.id == "claude" }),
              let codexIndex = model.spaces.firstIndex(where: { $0.id == "codex" }),
              let spaces = NSApp.mainMenu?.item(withTitle: "Spaces")?.submenu,
              let item = spaces.items.firstIndex(where: { $0.title == "Platform Accounts…" }) else {
            throw Failure("Platform Accounts controls unavailable")
        }
        let claudeDefinition = model.spaces[claudeIndex].definition
        let codexDefinition = model.spaces[codexIndex].definition
        for index in model.spaces.indices where model.spaces[index].id != "shell" {
            let definition = model.spaces[index].definition
            let path = definition.id == "claude" ? claudeBinary.path : (definition.id == "codex" ? codexBinary.path : nil)
            model.spaces[index] = SpaceRuntime(definition: definition, resolution: CLIResolution(binaryPath: path))
        }
        let accounts = await Task.detached {
            (PlatformAccount.read(definition: claudeDefinition, binary: claudeBinary.path),
             PlatformAccount.read(definition: codexDefinition, binary: codexBinary.path))
        }.value
        try require(accounts.0.status == .signedOut && accounts.0.version == "2.1.300"
                    && accounts.1.status == .signedIn && accounts.1.version == "0.160.1",
                    "The CLI account reports were not decoded correctly")
        model.selectSpace(id: "shell")
        let original = model.activeSpace.terminalState
        let previous = model.usage(for: "codex")
        defer { model.setAccountProbeUsage(previous) }
        model.setAccountProbeUsage(UsageSample(quotaPercent: 32, windowMinutes: 300, reset: nil,
                                               sampledAt: .now.addingTimeInterval(-7_200),
                                               secondary: .init(quotaPercent: 64, windowMinutes: 10_080, reset: nil)))
        spaces.performActionForItem(at: item)
        try await wait(for: "Platform Accounts did not open in the native workspace") {
            model.workspaceSheet == .platformAccounts && window.openModal != nil
        }
        try await Task.sleep(for: .milliseconds(400))
        if let sheet = window.openModal {
            try await waitForVisible(["Stale", "Weekly", "64%", "32%"], in: sheet)
            try capture(sheet)
        }
        model.openPlatformAccount(accounts.0, signIn: true)
        try await wait(for: "Sign-in did not use the CLI’s own auth command") {
            model.activeSpaceID == "claude" && (try? String(contentsOf: login, encoding: .utf8)) == "auth login"
        }
        model.selectSpace(id: "shell")
        try require(model.activeSpace.terminalState === original, "Opening an account flow replaced the Shell")
        try "Platform Accounts obtained version and sign-in states from local CLI fixtures. The Claude flow invoked only the fixture’s auth login command. Opening it preserved the original Shell. No credentials, provider logins or model prompts were involved.\n"
            .write(to: directory.appendingPathComponent("platform-accounts-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkMCPInventory(capture: (NSWindow) throws -> Void) async throws {
        let home = directory.appendingPathComponent("mcp-home-\(UUID())", isDirectory: true)
        let codex = home.appendingPathComponent(".codex")
        let gemini = home.appendingPathComponent(".gemini")
        for folder in [codex, gemini] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        try #"""
        {"mcpServers":{"design-docs":{"type":"http","url":"https://docs.example.test/mcp"}}}
        """#.write(to: home.appendingPathComponent(".claude.json"), atomically: true, encoding: .utf8)
        try """
        [mcp_servers.design-docs]
        url = "https://docs.example.test/mcp"
        enabled_tools = ["read_documents"]
        """.write(to: codex.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8)
        try #"""
        {"mcpServers":{"design-docs":{"httpUrl":"https://docs.example.test/mcp","enabled":false}}}
        """#.write(to: gemini.appendingPathComponent("settings.json"), atomically: true, encoding: .utf8)
        let oldHome = model.skillHome
        model.skillHome = home
        defer { model.skillHome = oldHome }
        let result = MCPInventory.read(home: home, project: nil)
        try require(result.count == 3 && Set(result.map(\.name)) == ["design-docs"] && result.contains(where: \.disabled),
                    "The MCP inventory did not group all three local registrations")
        guard let workspace = NSApp.mainMenu?.item(withTitle: "Workspace")?.submenu?.item(withTitle: "Set Up Foreloop")?.submenu,
              let item = workspace.items.firstIndex(where: { $0.title == "MCP Servers…" }) else {
            throw Failure("Workspace did not expose MCP Servers")
        }
        let original = model.activeSpace.terminalState
        workspace.performActionForItem(at: item)
        try await wait(for: "The MCP inventory sheet did not open") {
            model.workspaceSheet == .mcpInventory && window.openModal != nil
        }
        guard let sheet = window.openModal, let runtime = model.spaces.first(where: { $0.id == "claude" }) else {
            throw Failure("The MCP fixture has no sheet or Claude adapter")
        }
        // The directory is now the initial view of All servers.
        try await waitForVisible(["Partly disabled", "design-docs", "All servers"], in: sheet)
        try capture(sheet)
        try await pressVisible("design-docs", in: sheet)
        let fixture = home.appendingPathComponent("offline-provider")
        let originalResolution = runtime.resolution
        let script = """
        #!/bin/sh
        test "$1" = mcp && test "$2" = get && test "$3" = design-docs || exit 9
        echo called > "$0.ran"
        echo '  Status: ✓ Connected'
        echo '  Authorization: synthetic-private-value'
        """
        try script.write(to: fixture, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fixture.path)
        runtime.updateResolution(CLIResolution(binaryPath: fixture.path))
        defer { runtime.updateResolution(originalResolution) }
        let marker = URL(fileURLWithPath: fixture.path + ".ran")
        guard let registration = result.first(where: { $0.platform == .claude }) else {
            throw Failure("Missing Claude fixture registration")
        }
        await ProbeControls.exposeNativeHierarchy()
        try await ProbeControls(window: sheet).press("mcp.check." + registration.id)
        try await waitForVisible(["Check design-docs", "claude mcp get design-docs"], in: sheet)
        try require(!FileManager.default.fileExists(atPath: marker.path), "The provider ran before confirmation")
        try await pressVisible("Check Health", in: sheet)
        try await waitForVisible(["Connected", "Copy Redacted Log"], in: sheet)
        try require(FileManager.default.fileExists(atPath: marker.path), "The approved provider did not run")
        model.workspaceSheet = nil
        try await wait(for: "Closing the MCP inventory replaced the terminal") {
            window.openModal == nil && model.activeSpace.terminalState === original
        }
        try "MCP Servers grouped three local provider registrations. The native Check Health button requested explicit confirmation before invoking a fixture provider with the selected server name. The sheet then offered the redacted diagnostic log. No external endpoint or account was used.\n"
            .write(to: directory.appendingPathComponent("mcp-inventory-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkCommandNotifications() async throws {
        model.selectSpace(id: "shell")
        guard let terminal = model.activeSpace.terminalState else { throw Failure("Shell unavailable for notification probe") }
        model.requestCommandNotificationAccess = { true }
        var published: [CommandCompletion] = []
        model.deliverCommandNotification = { published.append($0) }
        await model.setLongCommandNotifications(true)
        model.setLongCommandSeconds(5)
        model.reloadTerminalSettings()
        try require(model.terminalSettings.notifyOnLongCommands == true && model.longCommandSeconds == 5,
                    "The notification preference did not persist")
        try runShell("/bin/zsh -fc 'exit 4'", in: terminal)
        try await wait(for: "The short fixture command did not finish") { terminal.lastCommandExitCode == 4 }
        try require(published.isEmpty, "A short command produced a notification")
        try runShell("/bin/sleep 5.1; /bin/zsh -fc 'exit 6'", in: terminal)
        model.selectSpace(id: "codex")
        try await Task.sleep(for: .seconds(5.3))
        try await wait(for: "The long background command did not reach the notification sink") { published.count == 1 }
        await model.setLongCommandNotifications(false)
        model.selectSpace(id: "shell")
        try require(published[0].exitCode == 6 && published[0].space == "Shell" && published[0].seconds >= 5
                    && model.activeSpace.terminalState === terminal,
                    "The command completion notification or retained shell was incorrect")
        try "The opt-in notification setting persisted. A short command stayed quiet and a long command finishing in a hidden Shell reached the notification sink with its real exit status. macOS presentation was not requested during the probe.\n"
            .write(to: directory.appendingPathComponent("command-notifications-report.txt"), atomically: true, encoding: .utf8)
    }

    func seedShellWorkspace() async throws {
        let folder = directory.appendingPathComponent("restore-\(UUID())", isDirectory: true)
        let nested = folder.appendingPathComponent("Nested Directory", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        model.openProject(folder, in: "shell")
        try await wait(for: "The restoration fixture project did not attach") {
            model.activeSpace.sessionDirectory == folder.path && model.activeSpace.terminalState?.surface != nil
        }
        model.splitPane(.right)
        try await wait(for: "The restoration fixture split did not attach") {
            model.activeSpace.activeTab?.layout.paneIDs.count == 2 && model.activeSpace.terminalState?.surface != nil
        }
        guard let terminal = model.activeSpace.terminalState else { throw Failure("Restoration fixture shell unavailable") }
        try runShell("cd -- \(quote(nested.path))", in: terminal)
        try await wait(for: "The Shell did not report its current folder for restoration") {
            terminal.workingDirectory.map { URL(fileURLWithPath: $0).lastPathComponent == nested.lastPathComponent } == true
        }
        model.setRestoreShellWorkspace(true)
        model.selectSpace(id: "codex")
        model.saveWorkspaceSnapshot()
        let recorded = model.shellWorkspaceURL.flatMap { ShellWorkspaceSnapshot.read(from: $0) }
        try require(recorded?.spaceID == "codex" && recorded?.panes.contains {
            URL(fileURLWithPath: $0.directory).lastPathComponent == nested.lastPathComponent
        } == true, "The Shell workspace snapshot did not save its working directory")
    }

    func checkLookFile(capture: (NSWindow, String) throws -> Void) async throws {
        model.selectSpace(id: "shell")
        guard let terminal = model.activeSpace.terminalState else { throw Failure("The Look file fixture had no shell") }
        let original = terminal.surface
        let layout = model.workspaceLayout
        guard let layoutMenu = NSApp.mainMenu?.item(withTitle: "Layout")?.submenu,
              let item = layoutMenu.items.firstIndex(where: { $0.title == "Import or Export Look…" }) else {
            throw Failure("The Layout menu did not expose Look files")
        }
        layoutMenu.performActionForItem(at: item)
        try await wait(for: "The Look file editor did not open") {
            model.workspaceSheet == .lookFile && window.openModal != nil
        }
        if let sheet = window.openModal { try capture(sheet, "look-file-editor") }
        let imported = try LookFile.decode(Data("background = #141517\nforeground = #F5F7FA\npalette = 4=#2447BD\n".utf8),
                                          format: .ghostty, current: model.look)
        model.look = imported.look
        model.workspaceSheet = nil
        try await wait(for: "The imported palette did not reach the active terminal") {
            window.openModal == nil && model.look.background == "#141517"
                && model.look.ansiPalette?[4] == "#2447BD" && terminal.surface === original
        }
        try require(model.workspaceLayout == layout, "Look import replaced the selected workspace layout")
        try capture(window, "imported-terminal-look")
        let export = directory.appendingPathComponent("look-export-\(UUID()).json")
        try LookFile.export(model.look, to: export)
        let reopened = try LookFile.read(export, format: .foreloop, current: model.look)
        try require(reopened.look == model.look, "The exported Look did not round-trip")
        try "The native Layout menu exposed Look import and export. A Ghostty palette applied to the same live terminal, preserved the workspace layout, and round-tripped through Foreloop’s JSON export.\n"
            .write(to: directory.appendingPathComponent("look-file-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkWorkspaceExport(capture: (NSWindow) throws -> Void) async throws {
        let parent = directory.appendingPathComponent("exports-\(UUID())", isDirectory: true)
        let project = parent.appendingPathComponent("Export Project", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let note = try ProjectMemory.add(title: "Export fixture", body: "Keep the original memory file.", to: project)
        model.openProject(project, in: "shell")
        try await wait(for: "The export project did not attach") { model.activeSpace.terminalState?.surface != nil }
        guard let original = model.activeSpace.terminalState,
              let workspace = NSApp.mainMenu?.item(withTitle: "Workspace")?.submenu?.item(withTitle: "Set Up Foreloop")?.submenu,
              let item = workspace.items.firstIndex(where: { $0.title == "Export Workspace…" }) else {
            throw Failure("Workspace did not expose Export Workspace")
        }
        workspace.performActionForItem(at: item)
        try await wait(for: "Export Workspace did not open in the native app") {
            model.workspaceSheet == .workspaceExport && window.openModal != nil
        }
        if let sheet = window.openModal { try capture(sheet) }
        let snapshot = WorkspaceExport(projects: model.projects, settings: model.terminalSettings, look: model.look)
        let export = try snapshot.write(in: parent, includeMemory: true)
        let exported = try ProjectRegistry.read(from: export.appendingPathComponent("Projects.json"))
        let originals = try String(contentsOf: project.appendingPathComponent(note.relativePath), encoding: .utf8)
        let memory = export.appendingPathComponent("Memory")
        let metadata = try Data(contentsOf: memory.appendingPathComponent("Project Paths.json"))
        let paths = try JSONDecoder().decode([String: String].self, from: metadata)
        guard let key = paths.first(where: { $0.value == project.resolvingSymlinksInPath().path })?.key else {
            throw Failure("The export did not map the memory back to the originating project")
        }
        let text = try String(contentsOf: memory.appendingPathComponent(key).appendingPathComponent(note.filename), encoding: .utf8)
        try require(exported == model.projects && text == note.markdown && text == originals && model.activeSpace.terminalState === original,
                    "The workspace export did not preserve project metadata, memory, or the Shell")
        model.workspaceSheet = nil
        try await wait(for: "The export sheet did not close") { window.openModal == nil }
        try "Workspace Export opened in the Mac app. The local snapshot round-tripped the registry and copied the selected project’s Markdown note into a new export folder. The source note and running Shell remained intact.\n"
            .write(to: directory.appendingPathComponent("workspace-export-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkDiagnostics(capture: (NSWindow) throws -> Void) async throws {
        let original = model.activeSpace.terminalState
        var logger = WorkspaceDiagnostics()
        logger.append(category: "Fixture", message: "FIXTURE_TOKEN=private-diagnostic-value\nA local test.")
        let sample = logger.report(version: "0.1", systemVersion: "macOS", layout: "Workstation", mode: "Studio",
                                   memory: 142, spaces: [("Shell", true, 1)])
        try require(!sample.contains("private-diagnostic-value") && sample.contains("[REDACTED]"), "Diagnostics did not redact the fixture")
        guard let help = NSApp.mainMenu?.item(withTitle: "Help")?.submenu,
              let item = help.items.firstIndex(where: { $0.title == "Foreloop Diagnostics…" }) else {
            throw Failure("Help did not expose Foreloop Diagnostics")
        }
        help.performActionForItem(at: item)
        try await wait(for: "Diagnostics did not open in the native app") {
            model.workspaceSheet == .diagnostics && window.openModal != nil
        }
        if let sheet = window.openModal { try capture(sheet) }
        let report = model.diagnosticReport()
        try require(report.contains("macOS") && report.contains("App memory") && report.contains("Shell"),
                    "The live report omitted its application diagnostics")
        let file = directory.appendingPathComponent("workspace-diagnostics.txt")
        try report.write(to: file, atomically: true, encoding: .utf8)
        model.workspaceSheet = nil
        try await wait(for: "Closing Diagnostics replaced the running terminal") {
            window.openModal == nil && model.activeSpace.terminalState === original
        }
    }

    func checkAgentRoster(capture: (NSWindow) throws -> Void) async throws {
        let original = model.activeSpace.terminalState
        var draft = AgentProfile()
        draft.name = "Project Reviewer \(UUID().uuidString.prefix(4))"
        draft.platformID = "claude"
        draft.role = "Review local changes"
        draft.model = "Review Medium"
        draft.avatar = .review
        draft.instructions = "Read the brief and report the Open questions."
        draft.contextFiles = ["PROJECT.md"]
        draft.budgetPercent = 12
        guard let agent = try model.saveAgent(draft), let copy = try model.duplicateAgent(agent.id),
              let workspace = NSApp.mainMenu?.item(withTitle: "Workspace")?.submenu,
              let item = workspace.items.firstIndex(where: { $0.title == "Agents…" }),
              let url = model.agentRosterURL else { throw Failure("Agent roster controls unavailable") }
        model.setAgentArchived(copy.id, archived: true)
        var writer = AgentProfile()
        writer.platformID = "claude"
        writer.model = "Draft Compact"
        writer.name = "Writer"
        _ = try model.saveAgent(writer)
        let reread = try AgentRoster.read(from: url)
        try require(reread.profiles.contains(agent) && reread.profiles.first(where: { $0.id == copy.id })?.archivedAt != nil
                    && !agent.permissions.network && !agent.permissions.push, "The agent roster did not retain the profiles and archive state")
        workspace.performActionForItem(at: item)
        try await wait(for: "Agents did not open as a workspace page") {
            model.workspaceSheet == .agents && window.openModal == nil
        }
        do {
            let sheet = window
            await ProbeControls.exposeNativeHierarchy()
            let controls = ProbeControls(window: sheet)
            try await Task.sleep(for: .milliseconds(300))
            try await controls.press("agent.models")
            try await Task.sleep(for: .milliseconds(400))
            try capture(sheet)
            try await waitForVisible(["Review Medium", "Draft Compact"], in: sheet)
            try await controls.press("Draft Compact")
            try await Task.sleep(for: .milliseconds(300))
            try await waitForVisible(["Draft Compact"], in: sheet)
            try require(model.agentRoster.profiles.contains(agent), "Picking a model wrote the profile before Save")
        }
        model.workspaceSheet = nil
        try await wait(for: "Closing Agents replaced the original terminal") {
            window.openModal == nil && model.activeSpace.terminalState === original
        }
        try "The native Agent roster opened with a saved reviewer profile. Picking another model changed the draft only. Duplicating and archiving produced independently persisted records with restricted permissions by default. No agent started.\n"
            .write(to: directory.appendingPathComponent("agent-roster-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkChannels(capture: (NSWindow) throws -> Void) async throws {
        let folder = directory.appendingPathComponent("channel-\(UUID())").appendingPathComponent("Channel Project", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        model.openProject(folder, in: "shell")
        try await wait(for: "The Channel Project did not attach") { model.activeSpace.terminalState?.surface != nil }
        guard let original = model.activeSpace.terminalState,
              let project = model.projects.entry(at: folder.resolvingSymlinksInPath().path),
              let store = model.channelStore,
              let workspace = NSApp.mainMenu?.item(withTitle: "Workspace")?.submenu,
              let item = workspace.items.firstIndex(where: { $0.title == "Channels…" }) else {
            throw Failure("Channels controls unavailable")
        }
        var draft = AgentProfile()
        draft.name = "Reviewer-" + String(UUID().uuidString.prefix(4))
        draft.role = "Review local changes"
        guard let reviewer = try model.saveAgent(draft) else { throw Failure("The fixture Agent did not save") }
        let channel = try store.create(name: "Workstation", for: project)
        try store.setMember(reviewer.id, in: channel, included: true)
        try store.post("Review the fixture. @\(ChannelStore.handle(reviewer)) Check the alignment.", to: channel, roster: model.agentRoster)
        let tickets = try store.tickets(in: channel)
        guard let assigned = tickets.first(where: { $0.agentID == reviewer.id }) else {
            throw Failure("The mention did not assign its part to the fixture member")
        }
        try store.setState(.built, for: assigned, in: channel)
        let updated = try store.tickets(in: channel)
        try require(updated.count == 2 && updated.first(where: { $0.id == assigned.id })?.state == .built,
                    "The Channel did not keep the unassigned and assigned tasks")
        workspace.performActionForItem(at: item)
        try await wait(for: "The Project Channels board did not open") {
            model.workspaceSheet == .channels && window.openModal == nil
        }
        try await Task.sleep(for: .milliseconds(300))
        _ = try await ProbeControls(window: window).element("channel.composer")
        try capture(window)
        model.workspaceSheet = nil
        try await wait(for: "Closing Channels replaced the project terminal") {
            window.openModal == nil && model.activeSpace.terminalState === original
        }
        try "The native Channel opened with separate unassigned and agent lanes. The @mention assigned its part to the fixture member, and the Work Method state persisted in SQLite. No agent or model prompt started.\n"
            .write(to: directory.appendingPathComponent("project-channels-report.txt"), atomically: true, encoding: .utf8)
    }

    /// Approvals are now drawn in the workspace. Exercise the visible Decline action
    /// before each fixture tests the corresponding approved path.
    private func reviewAndDecline(target: String, capture: (NSWindow) throws -> Void) async throws {
        try await wait(for: "The pending approval did not open with its exact target") {
            model.openWindows.last == .approvals && model.workspaceSheet == nil && window.openModal == nil
                && model.approvals.first?.target == target && model.approvals.first?.state == .pending
        }
        guard let request = model.approvals.first else { throw Failure("The pending approval was lost") }
        let controls = ProbeControls(window: window)
        await ProbeControls.exposeNativeHierarchy()
        _ = try await controls.element(InterfaceLanguage.text("Approve"), enabledOnly: true)
        try capture(window)
        try await controls.press(InterfaceLanguage.text("Decline"))
        try require(model.approvals.first?.id == request.id && model.approvals.first?.state == .declined,
                    "Decline did not reject the selected approval")
    }

    func checkApprovals(capture: (NSWindow) throws -> Void) async throws {
        let parent = directory.appendingPathComponent("approval-\(UUID())").appendingPathComponent("Approval Project", isDirectory: true)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let fixture = parent.appendingPathComponent("Selected File.md")
        try "Original approval fixture.\n".write(to: fixture, atomically: true, encoding: .utf8)
        model.openProject(parent, in: "shell")
        try await wait(for: "The approvals project did not attach") { model.activeSpace.terminalState?.surface != nil }
        guard let original = model.activeSpace.terminalState,
              let project = model.projects.entry(at: parent.resolvingSymlinksInPath().path),
              let file = try ProjectFiles(project: project).entry(at: "Selected File.md") else {
            throw Failure("The file selected for approval was unavailable")
        }
        var trashRequests: [URL] = []
        let originalTrash = model.moveFileToTrash
        model.moveFileToTrash = { trashRequests.append($0) }
        defer { model.moveFileToTrash = originalTrash }
        model.queueTrashApproval(file, project: project)
        try await reviewAndDecline(target: file.url.path, capture: capture)
        try require(trashRequests.isEmpty, "Declining delivered a file action")

        model.queueTrashApproval(file, project: project)
        guard let stale = model.approvals.first else { throw Failure("The stale-file approval was lost") }
        try "Replacement fixture.\n".write(to: fixture, atomically: true, encoding: .utf8)
        model.resolveApproval(stale.id, allow: true)
        try require(trashRequests.isEmpty && model.approvals.first?.state == .failed, "Approval touched a subsequently replaced file")

        guard let fresh = try ProjectFiles(project: project).entry(at: "Selected File.md") else { throw Failure("Replacement fixture unavailable") }
        model.queueTrashApproval(fresh, project: project)
        guard let approved = model.approvals.first else { throw Failure("The replacement approval was lost") }
        model.resolveApproval(approved.id, allow: true)
        model.resolveApproval(approved.id, allow: true)
        try require(trashRequests == [fresh.url] && model.approvals.first?.state == .approved,
                    "Approval did not dispatch the exact selected file once")
        model.closeFloatingWindow(.approvals)
        try await wait(for: "Closing Approvals replaced the project terminal") {
            !model.openWindows.contains(.approvals) && window.openModal == nil && model.activeSpace.terminalState === original
        }
        try "Approvals kept the paste decision and displayed the exact selected file. Declining and approving a stale file dispatched nothing. The valid approval reached the injected Trash receiver exactly once. No file was moved to Trash during the probe.\n"
            .write(to: directory.appendingPathComponent("approvals-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkAgentWorktrees(capture: (NSWindow) throws -> Void,
                             captureManaged: (approval: (NSWindow) throws -> Void, history: (NSWindow) throws -> Void, usage: (NSWindow) throws -> Void)? = nil,
                             captureEdit: (approval: (NSWindow) throws -> Void, history: (NSWindow) throws -> Void)? = nil,
                             captureCoordination: ((NSWindow, String) throws -> Void)? = nil) async throws {
        let root = directory.appendingPathComponent("agent-worktrees-\(UUID())", isDirectory: true)
        let projectURL = root.appendingPathComponent("Git Project", isDirectory: true)
        try FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)
        let file = projectURL.appendingPathComponent("Fixture.md")
        let baseline = "Fixture base contents.\n"
        try baseline.write(to: file, atomically: true, encoding: .utf8)
        let sources = projectURL.appendingPathComponent("Sources", isDirectory: true)
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: false)
        try baseline.write(to: sources.appendingPathComponent("Edit.txt"), atomically: true, encoding: .utf8)
        try baseline.write(to: sources.appendingPathComponent("Second.txt"), atomically: true, encoding: .utf8)
        try require(tryGit(["-C", projectURL.path, "init", "--quiet", "--template=", "--initial-branch=main"])
                    && tryGit(["-C", projectURL.path, "add", "--", "Fixture.md", "Sources/Edit.txt", "Sources/Second.txt"]),
                    "Couldn’t create the worktree fixture repository")
        guard let tree = ProjectGitChanges.git(["write-tree"], at: projectURL.path).flatMap(utf8Line),
              let commit = ProjectGitChanges.git(["-c", "user.name=Foreloop Fixture", "-c", "user.email=fixture@example.test",
                                                 "commit-tree", tree, "-m", "Local worktree fixture"], at: projectURL.path).flatMap(utf8Line),
              tryGit(["-C", projectURL.path, "update-ref", "refs/heads/main", commit]) else {
            throw Failure("Couldn’t record the disposable fixture base tree")
        }
        model.openProject(projectURL, in: "shell")
        try await wait(for: "The Git Project did not attach") { model.activeSpace.terminalState?.surface != nil }
        guard let original = model.activeSpace.terminalState, let store = model.channelStore,
              let project = model.projects.entry(at: projectURL.resolvingSymlinksInPath().path) else {
            throw Failure("Worktree fixture Project or Channel store unavailable")
        }
        let channel = try store.create(name: "Isolation", for: project)
        var plans: [AgentWorktree] = []
        for role in ["Builder", "Reviewer"] {
            var draft = AgentProfile()
            draft.name = role + "-" + UUID().uuidString.prefix(5)
            draft.contextFiles = ["Fixture.md"]
            guard let agent = try model.saveAgent(draft) else { throw Failure("Couldn’t save the worktree agent fixture") }
            try store.setMember(agent.id, in: channel, included: true)
            plans.append(try AgentWorktree.prepare(project: project, agent: agent, channel: channel, parent: root))
        }
        let controls = ProbeControls(window: window)
        for plan in plans {
            model.inspectProject(.channels, for: project)
            model.queueWorktreeApproval(plan, channel: channel)
            try await wait(for: "The exact worktree command did not appear for approval") {
                model.openWindows.last == .approvals && model.workspaceSheet == nil && model.approvals.first?.target == plan.command
            }
            await ProbeControls.exposeNativeHierarchy()
            _ = try await controls.element("Approve")
            try capture(window)
            guard let request = model.approvals.first else { throw Failure("The worktree approval was lost") }
            try require(!FileManager.default.fileExists(atPath: plan.destination.path), "A worktree appeared before approval")
            try await controls.press("Approve")
            try await wait(for: "The approved worktree did not finish") {
                model.approvals.first(where: { $0.id == request.id })?.state == .approved
            }
        }
        let versions = try store.worktrees(in: channel)
        try require(versions.count == 2 && Set(versions.map(\.branch)).count == 2 && Set(versions.map(\.path)).count == 2,
                    "Both isolated worktrees were not linked to the Channel")
        try "Changed in Builder only.\n".write(to: plans[0].destination.appendingPathComponent("Fixture.md"), atomically: true, encoding: .utf8)
        let unchanged = try String(contentsOf: plans[1].destination.appendingPathComponent("Fixture.md"), encoding: .utf8)
        let source = try String(contentsOf: file, encoding: .utf8)
        try require(unchanged == baseline && source == baseline && model.activeSpace.terminalState === original,
                    "A worktree edit escaped into the original project or the other agent’s checkout")
        model.closeFloatingWindow(.approvals)
        try await wait(for: "The worktree approval window did not close") { !model.openWindows.contains(.approvals) }
        guard let agent = model.agentRoster.profiles.first(where: { $0.id == plans[0].agentID }),
              let checkout = versions.first(where: { $0.agentID == plans[0].agentID }) else {
            throw Failure("The worktree agent was unavailable for Channel handoff")
        }
        try store.post("@\(ChannelStore.handle(agent)) Continue the local worktree test.", to: channel, roster: model.agentRoster)
        guard let ticket = try store.tickets(in: channel).first,
              let index = model.spaces.firstIndex(where: { $0.id == agent.platformID }) else {
            throw Failure("The assigned handoff task was unavailable")
        }
        model.spaces[index] = SpaceRuntime(definition: model.spaces[index].definition, resolution: CLIResolution(binaryPath: "/bin/zsh"))
        model.inspectProject(.channels, for: project)
        let opened = await model.showChannelHandoff(ticket, channel: channel, project: project, worktree: checkout)
        try require(opened && model.handoffDraft?.target == agent.platformID
                    && model.handoffDraft?.notes.contains("Continue the local worktree test.") == true
                    && model.handoffProject?.path == plans[0].destination.resolvingSymlinksInPath().path,
                    "The Channel handoff did not stage the assigned task and approved worktree")
        model.workspaceSheet = nil
        try "Two approved local worktree commands created separate Git branches and folders for Channel members. Editing a fixture in one checkout left the other and the original intact. A separate Channel task staged a reviewable handoff for the designated worktree. No agent or model prompt was started.\n"
            .write(to: directory.appendingPathComponent("agent-worktree-report.txt"), atomically: true, encoding: .utf8)
        if let captureManaged {
            try await wait(for: "The previous Channel sheet did not close") { window.openModal == nil }
            try await checkManagedChannelRun(ticket, channel: channel, project: project, agent: agent, worktree: checkout,
                                             root: root, store: store, capture: captureManaged)
        }
        if let captureEdit {
            try await wait(for: "The previous Channel sheet did not close") { window.openModal == nil }
            try await checkManagedChannelEdit(ticket, channel: channel, project: project, agent: agent, worktree: checkout,
                                              other: plans[1].destination, root: root, store: store, baseline: baseline, capture: captureEdit)
        }
        if let captureCoordination {
            try await checkChannelCoordination(project: project, channel: channel, store: store, root: root, capture: captureCoordination)
        }
    }

    /// Live provider trial. Builds a throwaway repository, Channel and worktree, then asks a person to review the
    /// real Codex command and, if a proposal returns, the diff. It never approves a provider request itself.
    func checkLiveCodexEdit() async throws {
        guard let codex = model.spaces.first(where: { $0.id == "codex" }), let binary = codex.resolution.binaryPath else {
            throw Failure("The Codex CLI is not installed")
        }
        let root = directory.appendingPathComponent("live-codex-\(UUID())", isDirectory: true)
        let projectURL = root.appendingPathComponent("Scratch Notes", isDirectory: true)
        let sources = projectURL.appendingPathComponent("Sources", isDirectory: true)
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        let baseline = "Foreloop live trial\n\nThis note has a speling mistake and no full stop at the end\n"
        try baseline.write(to: sources.appendingPathComponent("Notes.txt"), atomically: true, encoding: .utf8)
        try "Scratch repository for one reviewed Foreloop edit.\n".write(to: projectURL.appendingPathComponent("README.md"),
                                                                       atomically: true, encoding: .utf8)
        try require(tryGit(["-C", projectURL.path, "init", "--quiet", "--template=", "--initial-branch=main"])
                    && tryGit(["-C", projectURL.path, "add", "--", "README.md", "Sources/Notes.txt"]), "Couldn’t create the scratch repository")
        guard let tree = ProjectGitChanges.git(["write-tree"], at: projectURL.path).flatMap(utf8Line),
              let commit = ProjectGitChanges.git(["-c", "user.name=Foreloop Fixture", "-c", "user.email=fixture@example.test",
                                                 "commit-tree", tree, "-m", "Scratch base"], at: projectURL.path).flatMap(utf8Line),
              tryGit(["-C", projectURL.path, "update-ref", "refs/heads/main", commit]) else {
            throw Failure("Couldn’t record the scratch base commit")
        }
        model.openProject(projectURL, in: "shell")
        try await wait(for: "The scratch project did not attach") { model.activeSpace.terminalState?.surface != nil }
        guard let store = model.channelStore, let project = model.projects.entry(at: projectURL.resolvingSymlinksInPath().path) else {
            throw Failure("The scratch project or Channel store is unavailable")
        }
        let channel = try store.create(name: "Live trial", for: project)
        var draft = AgentProfile()
        draft.name = "Codex Editor"
        draft.platformID = "codex"
        draft.permissions.writeFolders = ["Sources"]
        guard let agent = try model.saveAgent(draft), ManagedChannelRun.supports(agent) else {
            throw Failure("The trial agent does not meet the managed run policy")
        }
        try store.setMember(agent.id, in: channel, included: true)
        // Creating the local worktree runs only Git on scratch data, so the probe approves that step.
        let plan = try AgentWorktree.prepare(project: project, agent: agent, channel: channel, parent: root)
        model.queueWorktreeApproval(plan, channel: channel)
        guard let worktreeRequest = model.approvals.first else { throw Failure("The worktree approval was lost") }
        model.resolveApproval(worktreeRequest.id, allow: true)
        try await wait(for: "The scratch worktree was not created") {
            model.approvals.first(where: { $0.id == worktreeRequest.id })?.state == .approved
        }
        guard let worktree = try store.worktrees(in: channel).first else { throw Failure("The worktree was not linked") }
        try store.post("@Codex-Editor Fix the spelling mistake in Sources/Notes.txt and end its last sentence with a full stop. Change nothing else.",
                       to: channel, roster: model.agentRoster)
        guard let ticket = try store.tickets(in: channel).first else { throw Failure("The trial task was not assigned") }
        let target = URL(fileURLWithPath: worktree.path).appendingPathComponent("Sources/Notes.txt")
        model.workspaceSheet = nil
        try await wait(for: "The worktree approval did not close") { window.openModal == nil }
        model.inspectProject(.channels, for: project)
        try await model.reviewManagedRun(ticket, channel: channel, project: project, worktree: worktree, editFiles: [target])
        guard let request = model.approvals.first, case .managedRun(let run) = request.action, run.binary == binary else {
            throw Failure("The live Codex request did not appear for review")
        }
        var lines = ["Live Codex trial, \(Date.now.formatted(date: .abbreviated, time: .standard))",
                     "Codex binary: \(binary)", "Scratch worktree: \(worktree.path) on \(worktree.branch)", ""]
        func report() throws {
            try (SafetyGuards.redactSecrets(in: lines.joined(separator: "\n")) + "\n")
                .write(to: directory.appendingPathComponent("live-codex-report.txt"), atomically: true, encoding: .utf8)
        }
        func decision(_ id: UUID, minutes: Int) async throws -> WorkspaceApproval.State {
            for _ in 0..<(minutes * 120) {
                if let state = model.approvals.first(where: { $0.id == id })?.state, state != .pending, state != .running { return state }
                try await Task.sleep(for: .milliseconds(500))
            }
            return model.approvals.first(where: { $0.id == id })?.state ?? .failed
        }
        try "Waiting for a person to review the Codex request in Foreloop.\n"
            .write(to: directory.appendingPathComponent("live-codex-waiting.txt"), atomically: true, encoding: .utf8)
        let runState = try await decision(request.id, minutes: 20)
        let afterRun = try String(contentsOf: target, encoding: .utf8)
        lines.append("Request review: \(runState.rawValue)")
        guard runState == .approved else {
            let runs = try store.runHistory(in: channel).runs
            lines.append(runState == .pending ? "Nobody decided within 20 minutes. Nothing was sent."
                         : "Run records: \(runs.count). File unchanged: \(afterRun == baseline).")
            if let detail = model.approvals.first(where: { $0.id == request.id })?.statusDetail { lines.append("Detail: \(detail)") }
            try report()
            return
        }
        let record = try store.runHistory(in: channel).runs.first
        lines.append("Run state: \(record?.state.rawValue ?? "missing")")
        if let usage = record?.usage {
            lines.append("Tokens: \(usage.inputTokens) input, \(usage.cachedInputTokens ?? 0) cached, \(usage.outputTokens) output")
        }
        lines.append("Recorded edit: \(record?.edit.map { "\($0.state.rawValue) for \($0.label)" } ?? "none")")
        lines.append("File unchanged before diff review: \(afterRun == baseline)")
        if let detail = model.approvals.first(where: { $0.id == request.id })?.statusDetail { lines.append("Detail: \(detail)") }
        guard let proposal = model.approvals.first(where: { if case .managedEdit = $0.action { true } else { false } }) else {
            lines.append("No diff was proposed.")
            try report()
            return
        }
        lines += ["", "Reviewed diff:", proposal.target, ""]
        let editState = try await decision(proposal.id, minutes: 20)
        try await Task.sleep(for: .milliseconds(600))
        let final = try String(contentsOf: target, encoding: .utf8)
        let status = ProjectGitChanges.git(["status", "--porcelain", "--untracked-files=all"], at: worktree.path)
            .map { String(decoding: $0, as: UTF8.self) } ?? "unreadable"
        let original = try String(contentsOf: projectURL.appendingPathComponent("Sources/Notes.txt"), encoding: .utf8)
        lines.append("Diff review: \(editState.rawValue)")
        lines.append("Recorded edit after review: \(try store.runHistory(in: channel).runs.first?.edit?.state.rawValue ?? "none")")
        lines.append("Worktree changes: \(status.isEmpty ? "none" : status.trimmingCharacters(in: .newlines))")
        lines.append("Original project unchanged: \(original == baseline)")
        lines.append("Final file:")
        lines.append(final)
        try report()
    }

    private func checkManagedChannelEdit(_ ticket: ChannelStore.Ticket, channel: ChannelStore.Channel, project: RegisteredProject,
                                         agent: AgentProfile, worktree: ChannelStore.Worktree, other: URL, root: URL,
                                         store: ChannelStore, baseline: String,
                                         capture: (approval: (NSWindow) throws -> Void, history: (NSWindow) throws -> Void)) async throws {
        var builder = agent
        builder.permissions.writeFolders = ["Sources"]
        guard let builder = try model.saveAgent(builder),
              let slot = model.spaces.firstIndex(where: { $0.id == "codex" }) else { throw Failure("Edit fixture agent unavailable") }
        let path = "Sources/Edit.txt"
        let file = URL(fileURLWithPath: worktree.path).appendingPathComponent(path)
        let primary = URL(fileURLWithPath: project.path).appendingPathComponent(path)
        let replacement = "Accepted from the fixture.\n"
        let secondPath = "Sources/Second.txt"
        let second = URL(fileURLWithPath: worktree.path).appendingPathComponent(secondPath)
        let multi = ["Sources/Edit.txt": "Multi edit one.\n", secondPath: "Multi edit two.\n"]
        func events(_ edits: [[String: Any]], to name: String) throws -> URL {
            let response = try JSONSerialization.data(withJSONObject: ["summary": "Revised the selected fixture.", "edits": edits])
            let completed = try JSONSerialization.data(withJSONObject: ["type": "item.completed", "item": [
                "type": "agent_message", "text": String(decoding: response, as: UTF8.self)
            ]])
            let usage = #"{"type":"turn.completed","usage":{"input_tokens":49,"cached_input_tokens":0,"output_tokens":11}}"#
            let output = root.appendingPathComponent(name)
            try (String(decoding: completed, as: UTF8.self) + "\n" + usage + "\n").write(to: output, atomically: true, encoding: .utf8)
            return output
        }
        let single = try events([["path": path, "replacement": replacement]], to: "edit-fixture-events.txt")
        let pair = try events([["path": path, "replacement": multi[path]!], ["path": secondPath, "replacement": multi[secondPath]!]],
                              to: "edit-fixture-multi-events.txt")
        let fixture = root.appendingPathComponent("edit-fixture-cli")
        // The schema must limit paths to the selection: one file, or both files in selection order.
        try """
        #!/bin/sh
        /bin/cat > /dev/null
        if /usr/bin/grep -qF '"enum":["Sources/Edit.txt","Sources/Second.txt"]' foreloop-edit-schema.json; then
          /bin/cat \(quote(pair.path))
        elif /usr/bin/grep -qF '"enum":["Sources/Edit.txt"]' foreloop-edit-schema.json; then
          /bin/cat \(quote(single.path))
        else
          exit 2
        fi
        """.write(to: fixture, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fixture.path)
        model.spaces[slot] = SpaceRuntime(definition: model.spaces[slot].definition, resolution: CLIResolution(binaryPath: fixture.path))

        func editState(_ id: UUID) -> ChannelStore.Run.Edit? {
            (try? store.runHistory(in: channel))?.runs.first { $0.id == id }?.edit
        }
        func latestEdit() -> ChannelStore.Run.Edit? { (try? store.runHistory(in: channel))?.runs.first?.edit }

        func proposal(_ files: [URL]? = nil) async throws -> WorkspaceApproval {
            let files = files ?? [file]
            model.workspaceSheet = nil
            model.closeFloatingWindow(.approvals)
            try await wait(for: "The previous approval did not close") {
                !model.openWindows.contains(.approvals) && window.openModal == nil
            }
            model.inspectProject(.channels, for: project)
            try await model.reviewManagedRun(ticket, channel: channel, project: project, worktree: worktree, editFiles: files)
            guard let request = model.approvals.first, case .managedRun = request.action else {
                throw Failure("No edit request appeared for approval")
            }
            model.resolveApproval(request.id, allow: true)
            try await wait(for: "The managed edit did not produce a separate approval") {
                model.approvals.first?.id != request.id && model.approvals.first?.state == .pending
                    && model.openWindows.last == .approvals && model.workspaceSheet == nil
            }
            guard let proposed = model.approvals.first, case .managedEdit = proposed.action else { throw Failure("Missing edit diff") }
            let runRecord = model.approvals.first { $0.id == request.id }
            let paths = files.count == 1 ? [path] : [path, secondPath]
            try require(runRecord?.statusDetail?.contains("Nothing changes until you apply it") == true
                        && editState(request.id) == .init(paths: paths, state: .proposed),
                        "The proposal run did not say nothing changed and record a pending edit")
            let lines = files.count == 1 ? ["+Accepted from the fixture."] : ["+Multi edit one.", "+Multi edit two."]
            try require(paths.allSatisfy { proposed.target.contains("--- a/" + $0) } && lines.allSatisfy { proposed.target.contains($0) }
                        && proposed.title == (files.count == 1 ? "Apply edit to " + path : "Apply edits to 2 files"),
                        "The edit approval did not show every selected file and proposed line")
            return proposed
        }

        model.inspectProject(.channels, for: project)
        do {
            try await model.reviewManagedRun(ticket, channel: channel, project: project, worktree: worktree, editFiles: [primary])
            throw Failure("An edit from the original project was accepted")
        } catch ManagedEditSnapshot.EditError.invalidFile { }

        let declined = try await proposal()
        let presenter = AgentFacePresenter(model: model, showsMenuBarItem: false)
        let menu = NSMenu()
        presenter.menuNeedsUpdate(menu)
        try require(model.pendingChannelEdits == 1 && model.agentFace == .needsYou
                    && menu.item(withTitle: "Review Channel edits (1)") != nil,
                    "The ready edit did not request review in the menu bar")
        let before = try String(contentsOf: file, encoding: .utf8)
        try require(before == baseline, "The first approval wrote to the checkout")
        model.resolveApproval(declined.id, allow: false)
        presenter.menuNeedsUpdate(menu)
        try require(model.pendingChannelEdits == 0 && menu.item(withTitle: "Review Channel edits (1)") == nil,
                    "A declined proposal still requested review")
        let afterDecline = try String(contentsOf: file, encoding: .utf8)
        try require(afterDecline == baseline, "Declining the diff edited the checkout")
        try await wait(for: "The declined edit was not recorded") { latestEdit()?.state == .declined }

        let stale = try await proposal()
        let newer = "A newer local change.\n"
        try newer.write(to: file, atomically: false, encoding: .utf8)
        model.resolveApproval(stale.id, allow: true)
        try await wait(for: "A stale edit was not rejected") { model.approvals.first?.state == .failed }
        let afterStale = try String(contentsOf: file, encoding: .utf8)
        try require(afterStale == newer, "A stale proposal overwrote a newer local change")
        try await wait(for: "The stale edit was not recorded as not applied") { latestEdit()?.state == .notApplied }

        let accepted = try await proposal()
        try await Task.sleep(for: .milliseconds(250))
        try capture.approval(window)
        model.resolveApproval(accepted.id, allow: true)
        try await wait(for: "The approved edit did not finish") { model.approvals.first?.state == .approved }
        try require(latestEdit() == .init(path: path, state: .applied), "The applied edit was not recorded")
        let updated = try String(contentsOf: file, encoding: .utf8)
        let original = try String(contentsOf: primary, encoding: .utf8)
        let reviewer = try String(contentsOf: other.appendingPathComponent(path), encoding: .utf8)
        try require(updated == replacement && original == baseline && reviewer == baseline,
                    "The approved edit did not stay in the single assigned file")
        let feed = try await ProjectTimeline.load(project, shellHistory: nil, handoffFolder: nil, channelStore: store,
                                                  agents: model.agentRoster.profiles)
        let runs = feed.events.filter { $0.source == .managedRun && $0.title == ticket.text }
        try require(runs.count >= 3 && runs.first?.detail.contains(builder.name) == true,
                    "Project Timeline did not include the Channel task and agent")
        try require(runs.first?.detail.hasSuffix("Edit applied: " + path) == true
                    && runs.contains { $0.detail.hasSuffix("Edit declined: " + path) }
                    && runs.contains { $0.detail.hasSuffix("Edit not applied: " + path) },
                    "Project Timeline did not show what happened to each proposed edit")

        // Two files: a change to either one blocks both writes, and an approved proposal writes both.
        let multiStale = try await proposal([file, second])
        let secondBefore = try String(contentsOf: second, encoding: .utf8)
        try "A newer second change.\n".write(to: second, atomically: false, encoding: .utf8)
        model.resolveApproval(multiStale.id, allow: true)
        try await wait(for: "A stale multi-file edit was not rejected") { model.approvals.first?.state == .failed }
        let firstAfterStale = try String(contentsOf: file, encoding: .utf8)
        let secondAfterStale = try String(contentsOf: second, encoding: .utf8)
        try require(firstAfterStale == replacement && secondAfterStale == "A newer second change.\n" && secondBefore == baseline,
                    "A stale second file let the first file change")
        try await wait(for: "The stale multi-file edit was not recorded") { latestEdit()?.state == .notApplied }
        let multiAccepted = try await proposal([file, second])
        model.resolveApproval(multiAccepted.id, allow: true)
        try await wait(for: "The approved multi-file edit did not finish") { model.approvals.first?.state == .approved }
        let reviewerSecond = try String(contentsOf: other.appendingPathComponent(secondPath), encoding: .utf8)
        let firstFinal = try String(contentsOf: file, encoding: .utf8)
        let secondFinal = try String(contentsOf: second, encoding: .utf8)
        let primaryFinal = try String(contentsOf: primary, encoding: .utf8)
        try require(firstFinal == multi[path] && secondFinal == multi[secondPath] && primaryFinal == baseline && reviewerSecond == baseline
                    && latestEdit() == .init(paths: [path, secondPath], state: .applied),
                    "The approved multi-file edit did not write exactly the two assigned files")
        model.workspaceSheet = nil
        model.closeFloatingWindow(.approvals)
        try await wait(for: "The approval window did not close before Run History") {
            !model.openWindows.contains(.approvals) && window.openModal == nil
        }
        model.inspectProject(.channels, for: project)
        try await wait(for: "Channels did not reopen for the edit history check") { model.workspaceSheet == .channels && window.openModal == nil }
        try await captureChannelPage("Runs", showing: ["Edit applied", "Edit not applied"], capture: capture.history)

        let scoped = firstFinal + "Scoped change.\n"
        func selectedEdit(_ policy: ChannelPolicy, replacement: String) async throws -> WorkspaceApproval {
            _ = try events([["path": path, "replacement": replacement]], to: single.lastPathComponent)
            model.closeFloatingWindow(.approvals)
            model.inspectProject(.channels, for: project)
            model.channelPolicy = policy
            let previous = model.approvals.first?.id
            try await model.reviewManagedRun(ticket, channel: channel, project: project, worktree: worktree, editFiles: [file],
                                             requested: policy, context: .init(previous: [], includeProject: false), expected: builder)
            try await wait(for: "No proposal for the selected file") {
                guard let row = model.approvals.first, row.id != previous, case .managedEdit = row.action else { return false }
                return row.state == .pending || row.state == .approved
            }
            guard let row = model.approvals.first else { throw Failure("Missing edit receipt") }
            return row
        }
        let balanced = try await selectedEdit(.balanced, replacement: scoped)
        let unchanged = try String(contentsOf: file, encoding: .utf8)
        try require(unchanged == firstFinal && balanced.state == .pending, "Balanced changed the file before review")
        model.resolveApproval(balanced.id, allow: false)
        try await wait(for: "Declined edit remained pending") { latestEdit()?.state == .declined }
        let applied = try await selectedEdit(.autonomous, replacement: scoped)
        try await wait(for: "Autonomous did not apply the selected change") {
            model.approvals.first?.id == applied.id && model.approvals.first?.state == .approved && latestEdit()?.state == .applied
        }
        let broad = try await selectedEdit(.autonomous, replacement: "Replacement.\n")
        let actual = try String(contentsOf: file, encoding: .utf8)
        let neighbor = try String(contentsOf: second, encoding: .utf8)
        let untouched = try String(contentsOf: primary, encoding: .utf8)
        let peer = try String(contentsOf: other.appendingPathComponent(path), encoding: .utf8)
        try require(broad.state == .pending && actual == scoped && untouched == baseline && peer == baseline && neighbor == secondFinal,
                    "Autonomous exceeded the selected file or applied a broad replacement")
        model.resolveApproval(broad.id, allow: false)
        try await wait(for: "Broad edit was not declined") { latestEdit()?.state == .declined }
        model.channelPolicy = .balanced
        model.closeFloatingWindow(.approvals)
        model.workspaceSheet = nil
        try "A local CLI fixture generated a diff for a tracked text file. The first approval left the file intact and recorded a pending edit, and its result said the file was unchanged. Decline and stale review preserved the file and were recorded as declined and not applied. Approving the reviewed diff updated only the assigned worktree, with the real project and second worktree unchanged, and recorded the edit as applied. A two-file proposal showed both diffs in one approval. A newer change to the second file blocked both writes, and approving a fresh proposal wrote both files in the assigned worktree only. Project Timeline retained the task, agent and edit outcome for each managed run. Balanced held the diff. Autonomous applied the small append in the selected file only and held a broad rewrite for review. No model request ran.\n"
            .write(to: directory.appendingPathComponent("managed-edit-report.txt"), atomically: true, encoding: .utf8)
    }

    private func checkManagedChannelRun(_ ticket: ChannelStore.Ticket, channel: ChannelStore.Channel,
                                        project: RegisteredProject, agent: AgentProfile, worktree: ChannelStore.Worktree,
                                        root: URL, store: ChannelStore,
                                        capture: (approval: (NSWindow) throws -> Void, history: (NSWindow) throws -> Void, usage: (NSWindow) throws -> Void)) async throws {
        let fixture = root.appendingPathComponent("managed-fixture-cli")
        let received = root.appendingPathComponent("managed-fixture-input.txt")
        let cwd = root.appendingPathComponent("managed-fixture-cwd.txt")
        let invocation = root.appendingPathComponent("managed-fixture-arguments.txt")
        try """
        #!/bin/sh
        printf '%s\\n' "$@" > \(quote(invocation.path))
        printf '%s' "$PWD" > \(quote(cwd.path))
        /bin/cat > \(quote(received.path))
        printf '%s\\n' '{"type":"item.completed","item":{"type":"agent_message","text":"Fixture review finished.\\nFIXTURE_TOKEN=discard-this-value"}}'
        printf '%s\\n' '{"type":"turn.completed","usage":{"input_tokens":91,"cached_input_tokens":12,"output_tokens":17}}'
        """.write(to: fixture, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fixture.path)
        guard let slot = model.spaces.firstIndex(where: { $0.id == "codex" }) else {
            throw Failure("Codex Space was unavailable for the managed fixture")
        }
        model.spaces[slot] = SpaceRuntime(definition: model.spaces[slot].definition, resolution: CLIResolution(binaryPath: fixture.path))
        try require(model.saveGlobalRules("Fixture rules for managed review."), "The managed fixture could not set scratch rules")
        let checkout = URL(fileURLWithPath: worktree.path, isDirectory: true)
        let context = checkout.appendingPathComponent("Fixture.md")
        let content = "Changed in Builder only.\nFIXTURE_TOKEN=discard-context-value\n"
        try content.write(to: context, atomically: true, encoding: .utf8)
        let original = model.activeSpace.terminalState
        var unsafe = agent
        unsafe.permissions.shell = true
        try require(!ManagedChannelRun.supports(unsafe), "A shell-enabled profile accepted the read-only managed adapter")
        var budgeted = agent
        budgeted.budgetPercent = 15
        guard try model.saveAgent(budgeted) != nil else { throw Failure("Could not configure fixture budget") }
        defer { _ = try? model.saveAgent(agent) }


        model.inspectProject(.channels, for: project)
        try await model.reviewManagedRun(ticket, channel: channel, project: project, worktree: worktree)
        try await wait(for: "The managed approval did not show the reviewed assignment") {
            model.openWindows.last == .approvals && model.workspaceSheet == nil
                && model.approvals.first?.target.contains("Changed in Builder only.") == true
        }
        guard let declined = model.approvals.first else { throw Failure("Managed approval unavailable") }
        try require(declined.allowLabel == "Allow One Run" && declined.target.contains("15%")
                    && declined.target.contains("does not report this agent’s share") && !FileManager.default.fileExists(atPath: invocation.path),
                    "The isolated provider started before explicit budget review or the missing figure was not explained")
        try require(!declined.target.contains("discard-context-value"), "A private fixture value reached the review plan")
        let controls = ProbeControls(window: window)
        _ = try await controls.element("Allow One Run")
        try capture.approval(window)
        try await controls.press("Decline")
        let before = try store.latestRuns(in: channel)
        try require(!FileManager.default.fileExists(atPath: received.path) && before.isEmpty,
                    "Declining the managed run started or recorded a process")

        model.inspectProject(.channels, for: project)
        try await model.reviewManagedRun(ticket, channel: channel, project: project, worktree: worktree)
        guard let approved = model.approvals.first, case .managedRun(let plan) = approved.action else {
            throw Failure("The new managed approval was missing")
        }
        try await controls.press("Allow One Run")
        model.resolveApproval(approved.id, allow: true)
        try await wait(for: "The approved managed run did not finish") {
            model.approvals.first(where: { $0.id == approved.id })?.state == .approved
        }
        let runs = try store.latestRuns(in: channel)
        let input = try String(contentsOf: received, encoding: .utf8)
        let args = try String(contentsOf: invocation, encoding: .utf8)
        let actualDirectory = try String(contentsOf: cwd, encoding: .utf8)
        let unchanged = try String(contentsOf: context, encoding: .utf8)
        try require(input == plan.prompt && args == plan.arguments.joined(separator: "\n") + "\n"
                    && actualDirectory != worktree.path && unchanged == content,
                    "The managed run changed the approved input, process scope or worktree")
        try require(runs[ticket.id]?.state == .completed && runs[ticket.id]?.usage?.outputTokens == 17
                    && runs[ticket.id]?.reply == "Fixture review finished.\nFIXTURE_TOKEN=[REDACTED]",
                    "The managed run did not persist the redacted reply and provider usage")
        model.closeFloatingWindow(.approvals)
        try await wait(for: "The managed run displaced the existing terminal") {
            window.openModal == nil && model.activeSpace.terminalState === original
        }
        try "A native approved read-only Channel task handed the exact reviewed worktree context to a local CLI fixture in a separate temporary directory. Decline dispatched nothing. The existing worktree and terminal survived. The task recorded a redacted response and the reported token counts. No provider connection or inference request ran.\n"
            .write(to: directory.appendingPathComponent("managed-channel-run-report.txt"), atomically: true, encoding: .utf8)

        let retry = UUID()
        try store.beginRun(retry, ticket: ticket, worktree: worktree, in: channel)
        try store.finishRun(retry, in: channel, result: nil)
        let history = try store.runHistory(in: channel)
        try require(history.runs.map(\.state) == [.failed, .completed] && history.runs.last?.usage?.cachedInputTokens == 12,
                    "Run history did not retain the previous result and token counts after a retry")
        model.inspectProject(.channels, for: project)
        try await wait(for: "Channels did not reopen for the run history check") { model.workspaceSheet == .channels && window.openModal == nil }
        try await captureChannelPage("Runs", showing: ["Failed", "Completed", "12 of the input tokens cached"], capture: capture.history)
        model.workspaceSheet = nil
        try "The managed Channel retained the earlier completed result and cached input reading after a failed retry. The native Run History was captured with both attempts. All requests used a local fixture.\n"
            .write(to: directory.appendingPathComponent("channel-run-history-report.txt"), atomically: true, encoding: .utf8)
        try await checkChannelCommandFeatures(project: project, channel: channel, store: store, root: root, agent: budgeted, capture: capture.usage)
        try await checkMeasuredBudget(project: project, channel: channel, ticket: ticket, tree: worktree,
                                      agent: budgeted, store: store, invocation: invocation)

    }

    private func visibleModalText(in sheet: NSWindow) throws -> (CGRect, [VNRecognizedText]) {
        let pageFrame = model.workspaceSheet?.isPage == true ? sheet.contentView.map { $0.convert($0.bounds, to: nil) } : nil
        guard let content = sheet.contentView, let modal = ModalRegistry.frame(in: sheet) ?? pageFrame else {
            throw Failure("The modal is unavailable")
        }
        let bounds = content.convert(modal, from: nil)
        guard let bitmap = content.bitmapImageRepForCachingDisplay(in: bounds) else {
            throw Failure("Could not capture the active modal")
        }
        content.cacheDisplay(in: bounds, to: bitmap)
        guard let image = bitmap.cgImage else { throw Failure("The modal capture is empty") }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (modal, (request.results ?? []).compactMap { $0.topCandidates(1).first })
    }

    private func pressVisible(_ label: String, in sheet: NSWindow) async throws {
        var point: NSPoint?
        try await wait(for: "The modal did not display " + label) {
            guard let (frame, lines) = try? visibleModalText(in: sheet) else { return false }
            let choices = lines.compactMap { line -> CGRect? in
                guard let range = line.string.range(of: label, options: .caseInsensitive) else { return nil }
                return (try? line.boundingBox(for: range))?.boundingBox
            }
            guard let region = choices.max(by: { $0.midY < $1.midY }) else { return false }
            point = NSPoint(x: frame.minX + frame.width * region.midX, y: frame.minY + frame.height * region.midY)
            return true
        }
        guard let point else { throw Failure("The visible control had no location") }
        try click(point, in: sheet)
    }

    private func waitForVisible(_ labels: [String], in sheet: NSWindow) async throws {
        try await wait(for: "The modal did not display " + labels.joined(separator: ", ")) {
            guard let (_, lines) = try? visibleModalText(in: sheet) else { return false }
            let text = lines.map(\.string).joined(separator: " ")
            return labels.allSatisfy { text.localizedCaseInsensitiveContains($0) }
        }
    }

    /// Read the visible control and results within the modal. A saved run in SQLite alone cannot verify this screen.
    func captureChannelPage(_ page: String, showing labels: [String], capture: (NSWindow) throws -> Void) async throws {
        guard model.workspaceSheet == .channels, window.openModal == nil else { throw Failure("The Channels page is unavailable") }
        let sheet = window
        try await pressVisible(page, in: sheet)
        try await waitForVisible(labels, in: sheet)
        try capture(sheet)
    }

    private func utf8Line(_ bytes: Data) -> String? {
        String(data: bytes, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func checkInstallHelper(capture: (NSWindow) throws -> Void) async throws {
        model.selectSpace(id: "shell")
        guard let original = model.activeSpace.terminalState else { throw Failure("No Shell for the installer fixture") }
        let output = directory.appendingPathComponent("installer-\(UUID()).txt")
        let script = "printf '%s' installed > " + quote(output.path)
        let plan = CLIInstallPlan(platform: "Local Fixture", command: "/bin/sh -c " + quote(script))
        model.queueInstallApproval(plan)
        try await reviewAndDecline(target: plan.command, capture: capture)
        try require(!FileManager.default.fileExists(atPath: output.path) && model.activeSpace.terminalState === original,
                    "Declining the installer started a process")
        model.queueInstallApproval(plan)
        guard let approved = model.approvals.first else { throw Failure("Installer retry approval was lost") }
        model.resolveApproval(approved.id, allow: true)
        try await wait(for: "The approved installer fixture did not run in its own pane") {
            (try? String(contentsOf: output, encoding: .utf8)) == "installed" && window.openModal == nil
        }
        model.closeFloatingWindow(.approvals)
        try require(model.activeSpace.retains(original), "Installer approval replaced the existing Shell")
        try "The install helper displayed its exact command. Declining started nothing. Approval ran a local fixture in its own terminal and retained the existing Shell. No package, provider installer or network request ran.\n"
            .write(to: directory.appendingPathComponent("cli-install-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkQuickTerminal(capture: (NSWindow) throws -> Void) async throws {
        model.selectSpace(id: "shell")
        guard let original = model.activeSpace.terminalState,
              let commands = NSApp.mainMenu?.item(withTitle: "Terminal")?.submenu,
              let item = commands.items.firstIndex(where: { $0.title == "Quick Terminal" }) else {
            throw Failure("Quick Terminal menu entry unavailable")
        }
        commands.performActionForItem(at: item)
        try await wait(for: "Quick Terminal did not open a separate native panel") {
            model.quickPanel?.isVisible == true && model.quickShell?.surface != nil
                && model.activeSpace.terminalState === original
        }
        guard let terminal = model.quickShell, let panel = model.quickPanel else {
            throw Failure("Quick Terminal session unavailable")
        }
        let surface = terminal.surface
        let output = directory.appendingPathComponent("quick-shell-\(UUID()).txt")
        try runShell("printf quick > \(quote(output.path))", in: terminal)
        try await wait(for: "The quick shell did not run its local fixture") {
            (try? String(contentsOf: output, encoding: .utf8)) == "quick"
        }
        try capture(panel)
        // Only a paste that would run asks (D-050): the quick shell turns bracketed paste off for this paste.
        try await setBracketedPaste(false, in: terminal)
        try require(terminal.pasteWithProtection(text: "printf 'fixture'\n:"), "The quick shell did not offer its paste for review")
        try await wait(for: "Quick Terminal did not show its own paste confirmation") {
            model.pendingPastePrompt?.quick == true && model.confirmation?.quick == true && panel.openModal === panel
        }
        try await Task.sleep(for: .milliseconds(300))
        try capture(panel)
        let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                                      context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}",
                                      isARepeat: false, keyCode: UInt16(kVK_Escape))!
        try require(panel.performKeyEquivalent(with: escape), "Escape did not reach the quick paste confirmation")
        try await wait(for: "Cancelling the quick paste did not clear approval") { model.pendingPastePrompt == nil }
        model.toggleQuickTerminal()
        try require(!panel.isVisible && !terminal.isSurfaceVisible, "Hiding Quick Terminal left the panel rendering")
        window.makeKeyAndOrderFront(nil)
        let shortcut = model.shortcut(.quickTerminal)
        try await sendShortcut(shortcut.key, keyCode: Int(shortcut.keyCode), modifiers: shortcut.eventFlags)
        try await wait(for: "The shortcut did not restore the same Quick Terminal") {
            panel.isVisible && terminal.surface === surface && model.activeSpace.terminalState === original
        }
        model.toggleQuickTerminal()
        try "Quick Terminal opened from the menu, ran a local command, and showed its own protected-paste confirmation, which Escape cancelled. Hiding paused rendering, and the configured shortcut restored the same terminal with the original workspace still intact. Physical system-wide shortcut dispatch was not simulated.\n"
            .write(to: directory.appendingPathComponent("quick-terminal-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkWorkspaceSearch(capture: (NSWindow) throws -> Void) async throws {
        let folder = directory.appendingPathComponent("Search Project", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = directory.appendingPathComponent("Fixture Conversation.md")
        // The checkout running this probe is also searchable. Keep its source from matching the test.
        let query = "lantern-" + UUID().uuidString.prefix(6)
        try "The \(query) appears in the last message.".write(to: source, atomically: true, encoding: .utf8)
        try ProjectTranscripts.save(ProjectTranscripts.preview(file: source, platform: "Gemini"), in: folder)
        _ = try ProjectMemory.add(title: "Workspace decision", body: "Use the \(query) for the fixture.", to: folder)
        try "# Lantern\n".write(to: folder.appendingPathComponent("\(query).md"), atomically: true, encoding: .utf8)
        try "# Maps\nBring a \(query).".write(to: folder.appendingPathComponent("Checklist.md"), atomically: true, encoding: .utf8)
        model.openProject(folder, in: "shell")
        try await wait(for: "The search project did not attach") { model.activeSpace.terminalState?.surface != nil }
        guard let terminal = model.activeSpace.terminalState, let history = model.shellHistoryURL,
              let command = ShellHistory.entry(command: "printf '%s' \(query)", project: model.activeProjectPath,
                                               directory: model.activeProjectPath) else {
            throw Failure("The search history fixture was unavailable")
        }
        try ShellHistory.append(command, to: history)
        let shortcut = model.shortcut(.search)
        try await sendShortcut(shortcut.key, keyCode: Int(shortcut.keyCode), modifiers: shortcut.eventFlags)
        try await wait(for: "The workspace search shortcut did not focus its search field") {
            model.workspaceSheet == .search && (window.openModal?.firstResponder as? NSTextView)?.isFieldEditor == true
        }
        guard let sheet = window.openModal, let editor = sheet.firstResponder as? NSTextView else {
            throw Failure("Workspace Search unavailable")
        }
        editor.insertText(query, replacementRange: NSRange(location: NSNotFound, length: 0))
        let matches = try await WorkspaceSearch.find(query, projects: model.projects.entries, history: history)
        try require(Set(matches.matches.map(\.source)) == Set(WorkspaceSearch.Source.allCases)
                    && matches.matches.filter { $0.source == .file }.map(\.projectPath) == [model.activeProjectPath, model.activeProjectPath]
                    && matches.matches.contains { $0.text.contains("Checklist.md:2") && $0.text.contains("Bring a \(query).") },
                    "The search did not return all four fixture sources")
        try await Task.sleep(for: .milliseconds(450))
        try capture(sheet)
        try await sendShortcut("\u{1b}", keyCode: kVK_Escape, modifiers: [], targetWindow: sheet)
        try await wait(for: "Closing Workspace Search did not restore the same shell") {
            window.openModal == nil && model.activeSpace.terminalState === terminal
        }
        try "The shortcut focused Search. A query matched history, transcripts, memory, a file path and line 2 inside another file. Escape restored the same live terminal.\n"
            .write(to: directory.appendingPathComponent("workspace-search-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkProjectTimeline(capture: (NSWindow) throws -> Void) async throws {
        let folder = directory.appendingPathComponent("Timeline Project", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try require(tryGit(["-C", folder.path, "init", "--quiet", "--template=", "--initial-branch=main"]),
                    "The Timeline Git fixture did not initialize")
        // This commit creates fixture history only, inside a disposable repository.
        try require(tryGit(["-C", folder.path, "-c", "user.name=Foreloop Fixture", "-c", "user.email=fixture@example.invalid",
                            "-c", "commit.gpgSign=false", "-c", "core.hooksPath=/dev/null",
                            "commit", "--quiet", "--allow-empty", "-m", "Set the timeline fixture"]),
                    "The timeline commit fixture was unavailable")
        let source = directory.appendingPathComponent("Fixture Review.md")
        try "The imported transcript belongs to the timeline fixture.".write(to: source, atomically: true, encoding: .utf8)
        try ProjectTranscripts.save(ProjectTranscripts.preview(file: source, platform: "Gemini"), in: folder)
        model.openProject(folder, in: "shell")
        try await wait(for: "The timeline project did not attach") { model.activeSpace.terminalState?.surface != nil }
        guard let terminal = model.activeSpace.terminalState, let history = model.shellHistoryURL, let handoffs = model.handoffFolder,
              let store = model.channelStore,
              let project = model.projects.entry(at: model.activeProjectPath),
              let command = ShellHistory.entry(command: "git status --short", project: project.path, directory: project.path),
              let menu = NSApp.mainMenu?.item(withTitle: "Workspace")?.submenu?.item(withTitle: "Project")?.submenu,
              let item = menu.items.firstIndex(where: { $0.title == "Project Timeline…" }) else {
            throw Failure("The timeline fixture or native menu was unavailable")
        }
        try ShellHistory.append(command, to: history)
        let packet = try ProjectHandoff.prepare(project: project, from: "Claude", to: "Codex", paths: [],
                                                branch: "main", workingTree: nil, notes: "Timeline fixture")
        _ = try packet.save(in: handoffs)
        try packet.recordOpened(in: handoffs, projectPath: project.path)
        try packet.recordOpened(in: handoffs, projectPath: project.path)
        var draft = AgentProfile()
        draft.name = "Timeline Reviewer " + UUID().uuidString.prefix(5)
        guard let agent = try model.saveAgent(draft) else { throw Failure("The Timeline agent fixture was unavailable") }
        let channel = try store.create(name: "Review", for: project)
        try store.setMember(agent.id, in: channel, included: true)
        try store.recordWorktree(for: agent.id, folder: folder, branch: "main", in: channel)
        try store.post("@\(ChannelStore.handle(agent)) Review timeline fixture.", to: channel, roster: model.agentRoster)
        guard let ticket = try store.tickets(in: channel).first, let worktree = try store.worktrees(in: channel).first else {
            throw Failure("The Timeline run fixture was unavailable")
        }
        let run = UUID()
        try store.beginRun(run, ticket: ticket, worktree: worktree, in: channel)
        try store.finishRun(run, in: channel, result: nil)
        let timeline = try await ProjectTimeline.load(project, shellHistory: history, handoffFolder: handoffs,
                                                      channelStore: store, agents: model.agentRoster.profiles)
        try require(timeline.events.count == 5 && Set(timeline.events.map(\.source)) == Set(ProjectTimeline.Source.allCases)
                    && timeline.events.first?.source == .managedRun && timeline.events.first?.detail.contains(agent.name) == true
                    && timeline.events.last?.title == "Set the timeline fixture",
                    "Timeline sources, order, or handoff deduplication failed")
        menu.performActionForItem(at: item)
        try await wait(for: "Project Timeline did not open in the native window") {
            model.workspaceSheet == .projectTimeline && model.inspectedProject == project && window.openModal != nil
        }
        try await Task.sleep(for: .milliseconds(450))
        if let sheet = window.openModal { try capture(sheet) }
        model.workspaceSheet = nil
        try await wait(for: "Closing the Timeline replaced the active shell") {
            window.openModal == nil && model.activeSpace.terminalState === terminal
        }
        try "Project Timeline joined a local commit, a history record, an imported transcript, an opened handoff, and a Channel run in time order. Other project runs stayed out. A repeat handoff record was idempotent and closing the timeline preserved the original shell.\n"
            .write(to: directory.appendingPathComponent("project-timeline-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkProjectGitApproval(capture: (NSWindow) throws -> Void) async throws {
        let folder = directory.appendingPathComponent("Git Approval Fixture", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let git = ["-C", folder.path]
        try require(tryGit(git + ["init", "--quiet", "--template=", "--initial-branch=feature"])
                    && tryGit(git + ["remote", "add", "origin", "git@github.com:foreloop-fixture/approval.git"])
                    && tryGit(git + ["-c", "user.name=Foreloop Fixture", "-c", "user.email=fixture@example.invalid",
                                     "-c", "commit.gpgSign=false", "-c", "core.hooksPath=/dev/null",
                                     "commit", "--quiet", "--allow-empty", "-m", "Create fixture branch"]),
                    "The scratch Git fixture did not initialize")
        let data = directory.appendingPathComponent("gh-approval-args.txt")
        let cli = directory.appendingPathComponent("fixture-gh")
        try "#!/bin/sh\nprintf '%s\\n' \"$@\" > \(quote(data.path))\n"
            .write(to: cli, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
        model.openProject(folder, in: "shell")
        guard let original = model.activeSpace.terminalState,
              let project = model.projects.entry(at: model.activeProjectPath),
              let push = ProjectGitAction.push(project: project, gh: cli.path),
              let create = ProjectGitAction.createPullRequest(project: project, gh: cli.path, base: "main", title: "Fixture title",
                                                              body: "Closes #9\n\nFixture description.") else {
            throw Failure("The expected push and PR plans were unavailable")
        }
        try require(push.arguments.last?.hasSuffix(":refs/heads/feature") == true
                    && push.arguments.contains("https://github.com/foreloop-fixture/approval.git")
                    && !push.arguments.contains("--force"), "The push was not scoped to the expected ref and origin")
        model.queueProjectGitApproval(create)
        try await reviewAndDecline(target: create.command, capture: capture)
        try require(!FileManager.default.fileExists(atPath: data.path), "Decline ran the PR fixture")
        model.queueProjectGitApproval(create)
        guard let allowed = model.approvals.first else { throw Failure("The PR retry was unavailable") }
        model.resolveApproval(allowed.id, allow: true)
        try await wait(for: "The approved PR fixture did not complete") {
            model.approvals.first(where: { $0.id == allowed.id })?.state == .approved
        }
        let created = try String(contentsOf: data, encoding: .utf8)
        try require(created == create.arguments.joined(separator: "\n") + "\n",
                    "The approved PR ran different arguments")
        try require(tryGit(git + ["branch", "-m", "other-feature"]) && create.execute() == .failed,
                    "A stale branch was allowed to run its previously staged PR")
        let number = 23
        let oid = String(repeating: "a", count: 40)
        guard let url = URL(string: "https://github.com/foreloop-fixture/approval/pull/\(number)") else {
            throw Failure("Fixture pull request URL invalid")
        }
        let request = ProjectGitChanges.PullRequest(number: number, title: "Fixture", url: url,
                                                     headRefName: "feature", isDraft: false, headRefOid: oid)
        guard let merge = ProjectGitAction.squash(request, project: project, gh: cli.path) else {
            throw Failure("The squash merge plan was unavailable")
        }
        model.queueProjectGitApproval(merge)
        guard let item = model.approvals.first else { throw Failure("The merge approval was lost") }
        model.resolveApproval(item.id, allow: true)
        try await wait(for: "The approved squash fixture did not complete") {
            model.approvals.first(where: { $0.id == item.id })?.state == .approved
        }
        let merged = try String(contentsOf: data, encoding: .utf8)
        try require(merged == merge.arguments.joined(separator: "\n") + "\n"
                    && merge.arguments.suffix(3) == ["--match-head-commit", oid, "--squash"],
                    "The squash fixture did not use the selected head commit")
        try require(tryGit(git + ["config", "url.https://example.invalid/.insteadOf", "https://github.com/"])
                    && ProjectGitAction.push(project: project, gh: cli.path) == nil,
                    "A Git URL rewrite was allowed to prepare a push")
        model.closeFloatingWindow(.approvals)
        try await wait(for: "Closing Git approval replaced the project shell") {
            !model.openWindows.contains(.approvals) && window.openModal == nil && model.activeSpace.terminalState === original
        }
        try "Draft PR and squash merge approvals invoked only a local GitHub CLI fixture with the exact reviewed arguments. Decline was inert, and a branch change blocked a staged PR. The push plan pinned one GitHub ref and rejected a URL rewrite. No push or GitHub request ran.\n"
            .write(to: directory.appendingPathComponent("project-git-approval-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkFirstRun(capture: (NSWindow) throws -> Void) async throws {
        let folder = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app/Contents/Resources/Initial Settings",
                         isDirectory: true)
        let apple = try ImportedShellProfile.read(folder.appendingPathComponent("Basic.terminal"))
        let file = directory.appendingPathComponent("iTerm fixture.json")
        let payload: [String: Any] = ["Profiles": [
            ["Guid": UUID().uuidString, "Name": "Imported iTerm Profile", "Normal Font": "Menlo-Regular 15",
             "Custom Directory": "Yes", "Working Directory": directory.path, "Custom Command": "Yes",
             "Command": "printf unsafe-import-fixture", "Initial Text": "Fixture text"]
        ]]
        try JSONSerialization.data(withJSONObject: payload).write(to: file, options: .atomic)
        let iterm = try ImportedShellProfile.read(file)
        guard let native = apple.first, let imported = iterm.first, let font = imported.font,
              let menu = NSApp.mainMenu?.item(withTitle: "Workspace")?.submenu?.item(withTitle: "Set Up Foreloop")?.submenu,
              let item = menu.items.firstIndex(where: { $0.title == "Set Up Foreloop…" }),
              let terminal = model.activeSpace.terminalState else {
            throw Failure("First-run profiles or the native setup menu were unavailable")
        }
        try require(native.profile.name == "Basic" && native.font != nil && imported.profile.startupCommand.isEmpty
                    && imported.profile.workingDirectory == directory.resolvingSymlinksInPath().path && font.size == 15,
                    "Import did not preserve expected profile settings or ignored command fields")
        menu.performActionForItem(at: item)
        try await wait(for: "First-run setup did not open in the native window") {
            model.workspaceSheet == .setup && window.openModal != nil
        }
        if let sheet = window.openModal { try capture(sheet) }
        let before = model.terminalSettings.profiles.count
        try require(model.finishSetup(profiles: [native.profile, imported.profile, imported.profile], font: font),
                    "First-run setup did not save the selected profiles")
        model.workspaceSheet = nil
        model.reloadTerminalSettings()
        try await wait(for: "Setup did not restore the original terminal") {
            window.openModal == nil && model.activeSpace.terminalState === terminal
        }
        try require(model.terminalSettings.setupCompleted == true && model.terminalSettings.profiles.count == before + 2
                    && model.look.font == font.family && model.look.fontSize == font.size,
                    "First-run setup did not persist profiles or apply the selected font")
        model.openShell(using: imported.profile)
        try await wait(for: "The imported shell profile did not attach") {
            model.activeSpace.terminalState !== terminal && model.activeSpace.terminalState?.surface != nil
        }
        guard let importedTerminal = model.activeSpace.terminalState else { throw Failure("Imported shell unavailable") }
        let workingDirectory = directory.appendingPathComponent("imported-shell-cwd.txt")
        try runShell("printf '%s' \"$PWD\" > \(quote(workingDirectory.path))", in: importedTerminal)
        try await wait(for: "The imported shell profile did not open its working directory") {
            (try? String(contentsOf: workingDirectory, encoding: .utf8)) == directory.resolvingSymlinksInPath().path
        }
        try "Native setup opened from the Workspace menu. Foreloop imported a real bundled Apple Terminal profile and an iTerm2 JSON fixture, kept the optional font and local folder, discarded imported startup commands, and avoided duplicate profiles. The original shell stayed attached and the imported profile opened a new shell.\n"
            .write(to: directory.appendingPathComponent("first-run-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkMCPAuthentication(capture: (NSWindow) throws -> Void) async throws {
        model.selectSpace(id: "shell")
        let original = model.activeSpace.terminalState
        let home = directory.appendingPathComponent("MCP Login Fixture", isDirectory: true)
        let config = home.appendingPathComponent(".codex", isDirectory: true)
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        let settings = config.appendingPathComponent("config.toml")
        try """
        [mcp_servers.design-docs]
        url = "https://fixture.example.invalid/mcp"
        """.write(to: settings, atomically: true, encoding: .utf8)
        let contents = try Data(contentsOf: settings)
        let homeBefore = model.skillHome
        model.skillHome = home
        defer { model.skillHome = homeBefore }
        let cli = home.appendingPathComponent("fixture-codex")
        let log = home.appendingPathComponent("arguments.txt")
        try "#!/bin/sh\nprintf '%s\\n' \"$@\" > \(quote(log.path))\n"
            .write(to: cli, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
        guard let slot = model.spaces.firstIndex(where: { $0.id == "codex" }) else {
            throw Failure("Codex Space unavailable")
        }
        let definition = model.spaces[slot].definition
        model.spaces[slot] = SpaceRuntime(definition: definition, resolution: CLIResolution(binaryPath: cli.path))
        let entries = await model.readMCPInventory(for: nil)
        guard let entry = entries.first, let plan = model.mcpLoginPlan(for: entry) else {
            throw Failure("The remote MCP sign-in plan was unavailable")
        }
        model.queueMCPLogin(plan)
        try await reviewAndDecline(target: plan.command, capture: capture)
        try require(!FileManager.default.fileExists(atPath: log.path), "Decline launched the fixture CLI")
        model.queueMCPLogin(plan)
        guard let approved = model.approvals.first else { throw Failure("No sign-in approval to confirm") }
        model.resolveApproval(approved.id, allow: true)
        try await wait(for: "The approved MCP CLI did not receive exact sign-in arguments") {
            (try? String(contentsOf: log, encoding: .utf8)) == plan.arguments.joined(separator: "\n") + "\n"
                && model.approvals.first?.state == .approved
        }
        model.closeFloatingWindow(.approvals)
        model.setCodexMCPExcluded(entry.name, excluded: true)
        model.reloadTerminalSettings()
        try require(model.isCodexMCPExcluded(entry.name), "The app-only server exclusion did not persist")
        let attention = model.useSpaceAttention ? ["-c", "tui.notifications=true", "-c", #"tui.notification_method="osc9""#,
                                                     "-c", #"tui.notification_condition="always""#] : []
        let expected = ["-c", MCPLoginPlan.keychainSetting, "-c", "mcp_servers.design-docs.enabled=false"]
            + attention + definition.launchArguments
        model.newTab()
        try await wait(for: "A new Codex session did not receive the Keychain and disabled-server overrides") {
            (try? String(contentsOf: log, encoding: .utf8)) == expected.joined(separator: "\n") + "\n"
        }
        model.selectSpace(id: "shell")
        let unchanged = try Data(contentsOf: settings)
        try require(model.activeSpace.terminalState === original && unchanged == contents,
                    "The MCP controls changed provider settings or replaced the user’s shell")
        try "The MCP approval routed only the selected server name and explicit Keychain preference to a local Codex CLI fixture. Decline launched nothing. A newly opened Codex tab received the saved Keychain and server-off overrides. Existing Shell and provider config remained unchanged. No MCP server, OAuth browser flow, or Keychain interaction ran.\n"
            .write(to: directory.appendingPathComponent("mcp-sign-in-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkSpaceOverview(capture: () throws -> Void) async throws {
        model.selectSpace(id: "shell")
        let ready = model.spaces.compactMap { space -> (SpaceRuntime, TerminalViewState)? in
            space.terminalState.map { (space, $0) }
        }
        guard let codex = ready.first(where: { $0.0.id == "codex" })?.1,
              let codexSurface = codex.surface, ready.count >= 3 else {
            throw Failure("Space Overview needs the native four-Space fixture")
        }
        let base = ready.map { $0.1.surfaceSize }
        for (space, state) in ready {
            try runShell("clear; printf 'Live overview: %s\\n' \(quote(space.definition.name))", in: state)
        }
        let shortcut = model.shortcut(.spaceOverview)
        try await sendShortcut(shortcut.key, keyCode: Int(shortcut.keyCode), modifiers: shortcut.eventFlags)
        try await wait(for: "Space Overview did not wake the existing terminals") {
            model.showSpaceOverview && ready.allSatisfy { $0.1.isSurfaceVisible }
        }
        try await Task.sleep(for: .milliseconds(450))
        try require(zip(ready, base).allSatisfy { entry, size in
            entry.1.surfaceSize?.columns == size?.columns && entry.1.surfaceSize?.rows == size?.rows
        }, "Thumbnail rendering changed the live PTY grid")
        try capture()
        try await sendShortcut("\u{1b}", keyCode: kVK_Escape, modifiers: [])
        try await wait(for: "Escape did not leave Space Overview") {
            !model.showSpaceOverview && model.activeSpaceID == "shell"
        }
        try await sendShortcut(shortcut.key, keyCode: Int(shortcut.keyCode), modifiers: shortcut.eventFlags)
        try await sendShortcut("2", keyCode: kVK_ANSI_2)
        try await wait(for: "Selecting a Space did not restore its original terminal and focus") {
            !model.showSpaceOverview && model.activeSpaceID == "codex" && codex.surface === codexSurface
                && codex.attachedPlatformView.map { window.firstResponder === $0 } == true
                && ready.filter { $0.1.isSurfaceVisible }.count == 1
        }
        try "Space Overview made four retained shell-backed Spaces visible without changing their PTY grid. Escape restored Shell. The native Space shortcut selected the existing Codex surface, returned keyboard focus, and suspended the other Space renderers. No agent or model process ran.\n"
            .write(to: directory.appendingPathComponent("space-overview-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkClaudeTurnNotifications() async throws {
        let fixture = directory.appendingPathComponent("fixture-claude")
        let configuration = directory.appendingPathComponent("claude-settings.json")
        try """
        #!/bin/sh
        [ "$1" = --settings ] || exit 1
        printf '%s' "$2" > \(quote(configuration.path))
        exec /bin/zsh -f
        """.write(to: fixture, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fixture.path)
        guard let slot = model.spaces.firstIndex(where: { $0.id == "claude" }) else {
            throw Failure("Claude fixture Space missing")
        }
        model.spaces[slot] = SpaceRuntime(definition: model.spaces[slot].definition,
                                          resolution: CLIResolution(binaryPath: fixture.path))
        var delivered = 0
        model.requestCommandNotificationAccess = { true }
        model.deliverClaudeNotification = { delivered += 1 }
        await model.setClaudeTurnNotifications(true)
        model.useClaudeContext = true
        model.selectSpace(id: "claude")
        model.startActiveSpace()
        try await wait(for: "A new Claude fixture did not receive its scoped hook settings") {
            model.activeSpace.terminalState?.surface != nil && FileManager.default.fileExists(atPath: configuration.path)
        }
        let data = try Data(contentsOf: configuration)
        guard let config = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hooks = config["hooks"] as? [String: [[String: Any]]],
              let entries = hooks["Stop"]?.first?["hooks"] as? [[String: Any]],
              let command = entries.first?["command"] as? String, config["statusLine"] != nil else {
            throw Failure("The fixture did not get both documented Claude hooks")
        }
        model.selectSpace(id: "shell")
        try await ForeloopPilotApp.sendContextFixture(#"{"hook_event_name":"StopFailure","error":"rate_limit"}"#, to: command)
        model.refreshClaudeTurns()
        try require(delivered == 0, "A failed Claude turn sent a completion notification")
        let stop = #"{"hook_event_name":"Stop","last_assistant_message":"Fixture completion text is never copied."}"#
        try await ForeloopPilotApp.sendContextFixture(stop, to: command)
        try await ForeloopPilotApp.sendContextFixture(stop, to: command)
        model.refreshClaudeTurns()
        try require(delivered == 2, "Two completed turns did not reach the local receiver")
        model.refreshClaudeTurns()
        try require(delivered == 2, "Polled turn completions were sent twice")
        await model.setClaudeTurnNotifications(false)
        try await ForeloopPilotApp.sendContextFixture(stop, to: command)
        model.refreshClaudeTurns()
        try require(delivered == 2, "Turning off the option left notifications enabled")
        try "A local Claude fixture received scoped status-line and Stop hook settings. Two completed turns reached the test receiver while Shell was active, failure events stayed quiet, and repeat polling and disabling did not send duplicate notifications. No model prompt or system banner ran.\n"
            .write(to: directory.appendingPathComponent("claude-turn-notifications-report.txt"), atomically: true, encoding: .utf8)
    }

    /// The fixture receives the real provider's options. Start a clean interactive shell without passing those options to zsh.
    private func useFixtureAgentShell(for ids: [String], in folder: URL) throws {
        let executable = folder.appendingPathComponent("fixture-agent-shell")
        try "#!/bin/sh\nexec /bin/zsh -fi\n".write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        for id in ids {
            guard let index = model.spaces.firstIndex(where: { $0.id == id }) else { throw Failure("Fixture Space missing: \(id)") }
            model.spaces[index] = SpaceRuntime(definition: model.spaces[index].definition, resolution: CLIResolution(binaryPath: executable.path))
        }
    }

    private func checkChildDirectory(_ expected: String, in terminal: TerminalViewState, writingTo proof: URL) async throws {
        try runShell("/bin/pwd -P > \(quote(proof.path))", in: terminal)
        try await wait(for: "The child process did not report its directory in \(proof.lastPathComponent)") {
            (try? Data(contentsOf: proof).isEmpty) == false
        }
        let actual = try String(contentsOf: proof, encoding: .utf8)
        guard actual.hasPrefix("/"), actual.hasSuffix("\n") else { throw Failure("The child did not print an absolute path") }
        let path = URL(fileURLWithPath: String(actual.dropLast()), isDirectory: true).resolvingSymlinksInPath()
        try require(path.path == expected, "The child process reported the wrong directory in \(proof.lastPathComponent)")
    }

    private func tryGit(_ arguments: [String]) -> Bool {
        let git = Process()
        git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        git.arguments = arguments
        git.environment = ["PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"]
        git.standardOutput = FileHandle.nullDevice
        git.standardError = FileHandle.nullDevice
        do {
            try git.run()
            git.waitUntilExit()
            return git.terminationStatus == 0
        } catch { return false }
    }

    func click(_ location: NSPoint, in window: NSWindow) throws {
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil,
                                                 eventNumber: 0, clickCount: 1, pressure: 1) else {
                throw Failure("Could not create a native click")
            }
            window.sendEvent(event)
        }
    }

    func sendShortcut(_ character: String, keyCode: Int, modifiers: NSEvent.ModifierFlags = .control,
                              targetWindow: NSWindow? = nil) async throws {
        guard let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                                        timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: (targetWindow ?? window).windowNumber, context: nil,
                                        characters: character, charactersIgnoringModifiers: character,
                                        isARepeat: false, keyCode: UInt16(keyCode)) else {
            throw Failure("Could not create keyboard event")
        }
        NSApp.sendEvent(key)
        try await Task.sleep(for: .milliseconds(150))
    }

    /// Turns zsh's bracketed paste off or back on in `terminal`'s shell, for the next prompt on (D-050: only a paste
    /// into a program without it, which runs a line as its newline lands, still asks).
    private func setBracketedPaste(_ on: Bool, in terminal: TerminalViewState? = nil) async throws {
        try runShell(on ? "zle_bracketed_paste=($'\\e[?2004h' $'\\e[?2004l')" : "unset zle_bracketed_paste", in: terminal)
        try await Task.sleep(for: .milliseconds(300))
    }

    private func runShell(_ line: String, in terminal: TerminalViewState? = nil) throws {
        let terminal = terminal ?? shell
        try require(terminal.paste(text: line) && terminal.sendKey(.enter), "Could not issue a local shell command")
    }

    func wait(for message: String, until ready: () -> Bool) async throws {
        for _ in 0..<30 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw Failure(message)
    }

    func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        guard condition() else { throw Failure(message) }
    }

    private func quote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
