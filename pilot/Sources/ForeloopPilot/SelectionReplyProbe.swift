import AppKit
import Carbon.HIToolbox
import ForeloopCore
import GhosttyTerminal

/// A real Ghostty selection, private clipboard and local input reader. Never starts a provider.
@MainActor
struct SelectionReplyProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    func run(capture: (String) throws -> Void) async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let reader = directory.appendingPathComponent("selection-fixture.py")
        try #"""
        import os, pathlib, select, sys, termios, tty
        target = pathlib.Path(sys.argv[1])
        previous = termios.tcgetattr(0)
        try:
            tty.setraw(0)
            if sys.argv[2] != "openclaw": os.write(1, b"\x1b[?2004h")
            if sys.argv[2] == "antigravity": os.write(1, b"\x1b[?1002h\x1b[?1006h")
            os.write(1, b"\x1b[2J\x1b[HReview the change\r\nKeep the original file.\r\n\r\nReady for your reply\r\n")
            pathlib.Path(sys.argv[1]+".ready").touch()
            data = bytes()
            while select.select([0], [], [], 60 if not data else 0.35)[0]:
                chunk = os.read(0, 8192)
                if not chunk: break
                data += chunk
            target.write_bytes(data)
            # Keep this pane live until the test host closes it. A client exit can
            # open a summary sheet on top of the next layout under test.
            if select.select([0], [], [], 90)[0]:
                extra = os.read(0, 8192)
                if extra: target.write_bytes(data + extra)
        finally:
            termios.tcsetattr(0, termios.TCSANOW, previous)
        """#.write(to: reader, atomically: true, encoding: .utf8)

        var report = [String]()
        guard let shell = model.activeSpace.terminalState else { throw Failure("Missing fixture shell") }
        let interaction = TerminalInteractionProbe(model: model, shell: shell, window: window, directory: directory)
        let ui = ProbeControls(window: window)
        model.setSpaceAttention(true)
        model.setCopyOnSelect(true)
        guard model.terminalSettings.showsQuoteOnSelect else { throw Failure("Quoting defaults off") }
        model.selectLayout(.workstation)
        for id in ["codex", "antigravity", "claude", "gemini", "mistral", "grok", "openclaw"] {
            guard let index = model.spaces.firstIndex(where: { $0.id == id }) else { throw Failure("Missing \(id)") }
            let output = directory.appendingPathComponent("reply-\(UUID()).bytes")
            let runtime = SpaceRuntime(definition: model.spaces[index].definition,
                                       resolution: CLIResolution(binaryPath: "/usr/bin/python3"))
            model.spaces[index] = runtime
            model.selectSpace(id: id)
            model.startSpace(id: id, overrideArguments: ["-I", reader.path, output.path, id])
            try await wait("Reader did not open for \(id)") {
                runtime.terminalState?.attachedPlatformView != nil &&
                FileManager.default.fileExists(atPath: output.path + ".ready")
            }
            guard let view = runtime.terminalState?.attachedPlatformView as? ForeloopTerminalView,
                  let pane = runtime.activePane, pane.runsAgent else { throw Failure("Missing pane \(id)") }
            view.clipboard = { board }
            let selection = pane.selection
            if ["codex", "antigravity", "gemini", "mistral"].contains(id) {
                try await Task.sleep(for: .milliseconds(1650))
            }
            try sendEvents(id, pane: pane, start: true)
            try await wait("Child signals did not arrive for \(id)") { pane.workers.activity.rows.count == 2 }
            let expectedRoles = id == "gemini" ? ["cli_help", "generalist"] : ["Research", "Review"]
            guard pane.workers.activity.rows.map(\.name) == expectedRoles else {
                throw Failure("Wrong roles for \(id)")
            }
            if ["codex", "antigravity", "gemini", "mistral"].contains(id) {
                try await Task.sleep(for: .milliseconds(380))
                try capture("activity-\(id)")
            }
            if id == "codex" {
                await ProbeControls.exposeNativeHierarchy()
                try await ui.press("workspace.activity")
                guard model.workspaceSheet == .agentActivity, window.openModal == nil else { throw Failure("Activity should fill the workspace") }
                try await ui.press("activity.clear." + pane.id.uuidString)
                try await wait("Could not dismiss reported children") { pane.workers.activity.rows.isEmpty }
                try sendEvents(id, pane: pane, start: true)
                try await wait("New events stopped after Clear list") { pane.workers.activity.rows.count == 2 }
                try await ui.press("activity.open." + pane.id.uuidString)
                guard model.workspaceSheet == nil else { throw Failure("Activity did not return to the pane") }
            }
            try sendEvents(id, pane: pane, start: false)
            try await wait("Workers did not clear in \(id)") { pane.workers.activity.rows.isEmpty }
            let start = board.changeCount
            let mouseFlags: NSEvent.ModifierFlags = id == "antigravity" ? .shift : []
            if id == "antigravity", !view.isMouseCaptured { throw Failure("Missing mouse-reporting fixture") }
            func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws -> NSEvent {
                let point = view.convert(NSPoint(x: x, y: view.bounds.height - y), to: nil)
                guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: mouseFlags,
                                                    timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: window.windowNumber, context: nil,
                                                    eventNumber: 0, clickCount: 1, pressure: 1) else {
                    throw Failure("Missing drag event")
                }
                return event
            }
            try await Task.sleep(for: .milliseconds(220))
            view.mouseDown(with: try mouse(.leftMouseDown, 1, 5))
            view.mouseDragged(with: try mouse(.leftMouseDragged, 270, 43))
            guard board.changeCount == start else { throw Failure("Copied before mouse up") }
            view.mouseUp(with: try mouse(.leftMouseUp, 270, 43))
            guard let text = board.string(forType: .string), text.contains("Review the change"),
                  text.contains("Keep the original file."), selection.receipt?.copied == true,
                  let candidate = selection.receipt?.candidate else {
                try capture("selection-miss-\(id)")
                let count = view.readSelectedText?()?.utf8.count ?? 0
                throw Failure("Selection did not copy \(id). Bytes \(count), copy \(view.copyOnSelection()), receipt \(selection.receipt?.copied == true)")
            }
            if id == "codex" {
                try await Task.sleep(for: .milliseconds(5200))
                guard selection.receipt?.candidate == candidate else { throw Failure("Quote action expired") }
                try capture("selection-copied")
            }
            if id == "claude" {
                let after = board.changeCount
                model.setCopyOnSelect(false)
                view.completedSelection()
                guard board.changeCount == after, selection.receipt?.copied == false,
                      selection.receipt?.candidate == candidate else { throw Failure("Quote requires copy") }
                model.setQuoteOnSelect(false)
                view.completedSelection()
                guard selection.receipt == nil, board.changeCount == after else { throw Failure("Quote opt-out") }
                let menu = view.selectionContextMenu()
                guard let index = menu.items.firstIndex(where: { $0.title == InterfaceLanguage.text("Quote Reply") }),
                      menu.items.count >= 2 else { throw Failure("Missing native quote/copy menu") }
                menu.performActionForItem(at: index)
                guard selection.quote == candidate, board.changeCount == after else { throw Failure("Context menu quote") }
                model.setQuoteOnSelect(true)
                model.setCopyOnSelect(true)
                report.append("Manual right-click quote with both automatic actions off, private clipboard unchanged.")
            } else if id == "gemini" {
                window.makeFirstResponder(view)
                try await interaction.sendShortcut("R", keyCode: kVK_ANSI_R, modifiers: [.command, .shift])
                try await wait("Keyboard did not quote the current selection") { selection.quote == candidate }
                report.append("Shift-Command-R used the focused terminal.")
            } else if id == "codex" {
                try await Task.sleep(for: .milliseconds(180))
                await ProbeControls.exposeNativeHierarchy()
                try await ui.press(InterfaceLanguage.text("Quote Reply"))
                try await wait("Quote button did not open the reply") { selection.quote != nil }
                selection.cancel()
                view.completedSelection(at: CGPoint(x: view.bounds.width - 2, y: view.bounds.height - 2))
                try await Task.sleep(for: .milliseconds(200))
                let button = try await ui.element(InterfaceLanguage.text("Quote Reply"))
                guard let frame = (button.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue,
                      !frame.isEmpty, window.convertToScreen(view.convert(view.bounds, to: nil)).contains(frame) else {
                    throw Failure("Quote action escaped the pane")
                }
                let point = window.convertPoint(fromScreen: CGPoint(x: frame.midX, y: frame.midY))
                try interaction.click(point, in: window)
                try await wait("Pointer did not open the quote") { selection.quote != nil }
            } else {
                selection.begin(candidate.text)
            }
            let reply = "Which lines need review?"
            if id == "codex" {
                try await wait("Reply editor did not take focus") { window.firstResponder is NSTextView }
                guard let editor = window.firstResponder as? NSTextView else { throw Failure("Missing editor") }
                editor.insertText(reply, replacementRange: editor.selectedRange())
                try await wait("Reply did not reach the draft") { selection.reply == reply }
                report.append("Persistent action past five seconds, edge placement, native pointer and focused text input.")
            } else { selection.reply = reply }
            if ["codex", "antigravity", "gemini", "mistral"].contains(id) {
                try await Task.sleep(for: .milliseconds(340))
                try capture("selection-draft-\(id)")
            }
            guard !FileManager.default.fileExists(atPath: output.path) else { throw Failure("Early paste \(id)") }
            if id == "openclaw" {
                guard !selection.insert(into: pane), selection.blocked, selection.quote != nil else {
                    throw Failure("Unbracketed quote was not held for review")
                }
                try await Task.sleep(for: .milliseconds(500))
                guard !FileManager.default.fileExists(atPath: output.path) else { throw Failure("Unsafe paste") }
                try capture("selection-single-line")
            }
            if id == "codex" {
                try await ui.press(InterfaceLanguage.text("Insert reply"))
                try await wait("Insert button did not dismiss the draft") { selection.quote == nil }
            } else if !selection.insert(into: pane) { throw Failure("Insert \(id)") }
            guard !selection.insert(into: pane), selection.quote == nil else { throw Failure("Duplicate paste") }
            try await wait("No input for \(id)") { FileManager.default.fileExists(atPath: output.path) }
            let bytes = try Data(contentsOf: output)
            let expected = id == "openclaw"
                ? "“Review the change ↵ Keep the original file.”  Which lines need review?"
                : "\u{1B}[200~> Review the change\n> Keep the original file.\n\nWhich lines need review?\u{1B}[201~"
            guard bytes == Data(expected.utf8) else { throw Failure("Unexpected reply bytes \(id) \(bytes.count)") }
            let route = id == "openclaw" ? "unbracketed blocked then single line" : "single bracketed paste"
            report.append("\(id) | two worker signals and clear, drag, private copy, quote, \(route), no submit")
            if id == "codex" { model.selectLayout(.severance) }
            if id == "antigravity" { model.selectLayout(.silo) }
            if id == "gemini" { model.selectLayout(.roadster) }
        }
        model.selectSpace(id: "shell")
        guard model.activeSpace.activePane?.runsAgent == false else { throw Failure("Quote in shell") }
        model.selectLayout(.workstation)
        try await Task.sleep(for: .milliseconds(450))
        model.openFloatingWindow(.settings)
        try await Task.sleep(for: .milliseconds(670))
        try await ui.press("settings.quoteOnSelect")
        guard !model.terminalSettings.showsQuoteOnSelect, model.terminalSettings.copyOnSelect else {
            throw Failure("Unable to hide the quote action independently")
        }
        try await ui.press("settings.quoteOnSelect")
        guard model.terminalSettings.showsQuoteOnSelect else { throw Failure("Unable to restore the quote action") }
        report.append("Independent Settings toggle. Shift-drag selected across a mouse-reporting terminal.")
        try await ui.press(InterfaceLanguage.text("Notifications"))
        try await Task.sleep(for: .milliseconds(350))
        try capture("worker-settings")
        model.closeFloatingWindow(.settings)
        try report.joined(separator: "\n").write(to: directory.appendingPathComponent("selection-report.txt"),
                                                atomically: true, encoding: .utf8)
    }

    func sendEvents(_ id: String, pane: TerminalPane, start: Bool) throws {
        let environment = pane.state.configuration.envVars
        guard let app = Bundle.main.executableURL, environment[AttentionRelay.environmentKey] != nil else {
            throw Failure("Missing per-pane event receiver \(id)")
        }
        let agy = id == "antigravity"
        let kind: String
        switch id {
        case "antigravity": kind = start ? "PreToolUse" : "PostToolUse"
        case "gemini": kind = start ? "BeforeTool" : "AfterTool"
        case "mistral": kind = start ? "pre_agent" : "post_agent"
        default: kind = start ? "SubagentStart" : "SubagentStop"
        }
        let providers: [String: SubagentHooks] = ["codex": .codex, "antigravity": .antigravity,
                                                 "gemini": .gemini, "mistral": .vibe]
        let command = id == "grok" ? GrokAttentionHook.command : providers[id]?.command(executable: app)
        let roles = id == "gemini" ? ["cli_help", "generalist"] : ["Research", "Review"]
        for role in agy ? ["delegation"] : roles {
            let event: [String: Any]
            if agy {
                let call: [String: Any] = ["name": "invoke_subagent", "id": "call-test",
                                          "args": ["Subagents": roles.map { ["TypeName": $0] }]]
                event = ["hookEventName": kind, "toolCall": call]
            } else if id == "gemini" {
                event = ["hook_event_name": kind, "tool_name": role]
            } else if id == "mistral" {
                event = ["hook_event_name": kind, "session_id": role, "parent_session_id": "main", "agent_name": role]
            } else if id == "grok" {
                event = ["hookEventName": kind, "sessionId": "fixture", "agentId": role, "agentType": role]
            } else {
                event = ["hook_event_name": kind, "agent_id": "test-" + role, "agent_type": role]
            }
            let process = Process()
            process.executableURL = command == nil ? app : URL(fileURLWithPath: "/bin/sh")
            process.arguments = command.map { ["-c", $0] } ?? ["--receive-attention", id == "claude" ? "claude" : "worker"]
            process.environment = environment
            let input = Pipe()
            process.standardInput = input
            try process.run()
            try input.fileHandleForWriting.write(contentsOf: JSONSerialization.data(withJSONObject: event))
            try input.fileHandleForWriting.close()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw Failure("Event receiver failed \(id)") }
        }
    }

    private func wait(_ description: String, until ready: () -> Bool) async throws {
        for _ in 0..<60 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw Failure(description)
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
