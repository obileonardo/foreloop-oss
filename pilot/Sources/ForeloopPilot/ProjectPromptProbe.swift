import AppKit
import Carbon.HIToolbox
import ForeloopCore
import GhosttyTerminal

extension WorkspacePagesProbe {
    /// A local reader draws a marked input and updates a file after Return, without calling a provider.
    func checkPrompt(capture: (String) throws -> Void) async throws {
        let root = directory.appendingPathComponent("Orchard")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let source = root.appendingPathComponent("Review.md")
        try "First".write(to: source, atomically: true, encoding: .utf8)
        model.selectLayout(.severance)
        model.openProject(root, in: "shell")
        guard let project = model.projects.entry(at: model.activeProjectPath),
              let store = model.channelStore, let index = model.spaces.firstIndex(where: { $0.id == "codex" }),
              model.terminalSettings.tracksTasks && model.terminalSettings.keepsCheckpoints else {
            throw Failure("Project Work unavailable or disabled")
        }
        let runtime = SpaceRuntime(definition: model.spaces[index].definition, resolution: CLIResolution(binaryPath: "/bin/sh"))
        model.spaces[index] = runtime
        model.selectSpace(id: "codex")
        let script = #"printf '\033[2J\033[H\033[?2004l› '; read -r one; printf 'Second' > Review.md; printf '› '; read -r two; printf 'Third' > Review.md; sleep 90"#
        model.launchPane(in: runtime, overrideArguments: ["-c", script], directory: project.path)
        try await Task.sleep(for: .milliseconds(1700))
        guard let pane = runtime.activePane, let view = pane.state.attachedPlatformView as? ForeloopTerminalView,
              window.makeFirstResponder(view) else { throw Failure("No agent input") }
        func send(_ text: String, key: Int) throws {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: UInt16(key)) else {
                throw Failure("No input event")
            }
            view.keyDown(with: event)
        }
        let board = NSPasteboard.withUniqueName()
        let originalBoard = view.clipboard
        let originalDraft = view.onPromptDraft
        var drafts = 0
        view.clipboard = { board }
        view.onPromptDraft = { drafts += 1; originalDraft?() }
        defer {
            view.clipboard = originalBoard
            view.onPromptDraft = originalDraft
            board.releaseGlobally()
        }
        func commandV() throws {
            guard window.makeFirstResponder(view),
                  let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, characters: "v", charactersIgnoringModifiers: "v", isARepeat: false, keyCode: UInt16(kVK_ANSI_V)),
                  view.performKeyEquivalent(with: event) else { throw Failure("Command-V was not handled") }
        }
        func protectedPaste(allow: Bool) async throws {
            let before = drafts
            board.clearContents()
            guard board.setString("Review\nDraft", forType: .string) else { throw Failure("Private clipboard unavailable") }
            view.paste(nil)
            for _ in 0..<40 {
                if model.pendingPastePrompt != nil { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            guard let request = model.pendingPastePrompt, drafts == before else { throw Failure("Paste started work before approval") }
            model.respondToPaste(request, allow: allow)
            try await Task.sleep(for: .milliseconds(220))
            guard drafts == before + (allow ? 1 : 0) else { throw Failure("Draft did not follow the paste decision") }
        }
        try commandV()
        guard drafts == 0 else { throw Failure("Empty clipboard started a draft") }
        try await protectedPaste(allow: false)
        let prompt = "Check the first response. Review the files."
        board.clearContents()
        guard board.setString(prompt, forType: .string) else { throw Failure("Private clipboard unavailable") }
        try commandV()
        guard drafts == 1 else { throw Failure("Command-V did not start one draft") }
        try await Task.sleep(for: .milliseconds(850))
        try capture("draft")
        guard ProjectPrompt.visible(view.screenRows?()?.rows ?? [], agent: "codex") == prompt,
              try store.projectTasks(in: project).isEmpty else { throw Failure("Draft was not visible or was saved before Return") }
        let versions = ProjectVersions(storage: directory.appendingPathComponent("Versions"))
        guard let baseline = try versions.history(project: project).first else { throw Failure("Missing early checkpoint") }
        try send("\r", key: kVK_Return)
        try await Task.sleep(for: .milliseconds(620))
        let tasks = try store.projectTasks(in: project)
        guard try String(contentsOf: source, encoding: .utf8) == "Second", tasks.map(\.title).joined(separator: " ") == prompt,
              tasks.allSatisfy({ $0.version == baseline.id && $0.state != .done }) else {
            throw Failure("Task, source or checkpoint does not match the submitted request")
        }
        model.projectWork.finish(pane.id)
        model.setTaskTracking(false)
        model.setAutomaticCheckpoints(false)
        try send("x", key: kVK_ANSI_X)
        try await Task.sleep(for: .milliseconds(350))
        try send("\r", key: kVK_Return)
        try await Task.sleep(for: .milliseconds(480))
        let rows = try store.projectTasks(in: project)
        guard try String(contentsOf: source, encoding: .utf8) == "Third", try versions.history(project: project).count == 1,
              rows.map(\.title).joined(separator: " ") == prompt, rows.allSatisfy({ $0.state == .review }) else {
            throw Failure("Opt-out, review or version isolation failed")
        }
        // The reader has finished both requests. No subsequent bytes can change the project.
        let priorDrafts = drafts
        try send(String(UnicodeScalar(NSDownArrowFunctionKey)!), key: kVK_DownArrow)
        guard drafts == priorDrafts else { throw Failure("Navigating started a draft") }
        try await protectedPaste(allow: true)
        model.setTaskTracking(true)
        model.setAutomaticCheckpoints(true)
        model.showWorkspacePage(.projectWork)
        await ProbeControls.exposeNativeHierarchy()
        try await Task.sleep(for: .milliseconds(400))
        try capture("linked-task")
        try await ProbeControls(window: window).press("work.version." + rows[0].id.uuidString)
        try await Task.sleep(for: .milliseconds(550))
        try capture("linked-version")
        try "Real PTY, local reader. Private clipboard, empty and protected pastes, Command-V and arrow key checked. Request saved only on Return. Prior source linked, review, opt-out, re-enable and navigation checked.\n"
            .write(to: directory.appendingPathComponent("work.txt"), atomically: true, encoding: .utf8)
    }
}
