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
        let script = #"printf '\033[2J\033[H\033[?2004l› '; read -r one; printf 'Second' > Review.md; printf '› '; read -r two; printf 'Third' > Review.md; printf '› '; read -r three; sleep 1; printf 'Fourth' > Review.md; printf '› Recalled request'; read -r four; sleep 1; printf 'Fifth' > Review.md; printf '› '; read -r five; printf 'Sixth' > Review.md; sleep 90"#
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
        try await checkFastPrompts(project: project, source: source, versions: versions, view: view, store: store, capture: capture) {
            board.clearContents()
            guard board.setString($0, forType: .string) else { throw Failure("Private clipboard unavailable") }
            try commandV()
        } returnKey: { try send("\r", key: kVK_Return) }
        // The reader has finished every request. No subsequent bytes can change the project.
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

    /// Return 60 ms after a paste, with a floating window open and 1,200 files not yet read, then a recalled
    /// request sent without typing. Both need a restore point from before the reader changed the file.
    private func checkFastPrompts(project: RegisteredProject, source: URL, versions: ProjectVersions, view: ForeloopTerminalView,
                                  store: ChannelStore, capture: (String) throws -> Void,
                                  paste: (String) throws -> Void, returnKey: () throws -> Void) async throws {
        func fill(_ text: String) throws {
            for index in 0..<1200 {
                try "\(text) \(index)".write(to: source.deletingLastPathComponent().appendingPathComponent("Row-\(index).md"),
                                             atomically: false, encoding: .utf8)
            }
        }
        try fill("Row")
        model.setTaskTracking(true)
        model.setAutomaticCheckpoints(true)
        model.toggleSettings()
        try await Task.sleep(for: .milliseconds(400))
        guard !model.openWindows.isEmpty, window.makeFirstResponder(view) else { throw Failure("No floating window beside the terminal") }
        let request = "Rename the orchard rows"
        try paste(request)
        try await Task.sleep(for: .milliseconds(60))
        try returnKey()
        let returned = ContinuousClock.now
        var task: ProjectTask?
        while returned.duration(to: .now) < .seconds(8) {
            task = try store.projectTasks(in: project).first { $0.title == request }
            if task?.version != nil { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        let took = returned.duration(to: .now)
        guard let id = task?.version else { throw Failure("A fast request beside a floating window has no restore point") }
        try await Task.sleep(for: .milliseconds(1300))
        guard try String(contentsOf: source, encoding: .utf8) == "Fourth" else { throw Failure("The reader did not change the file") }
        func before(_ id: UUID) throws -> String? {
            try versions.review(project: project, id: id).changes.first { $0.path == "Review.md" }?.excerpt
        }
        guard try before(id) == "- Fourth\n+ Third" else { throw Failure("The restore point is not from before the request") }
        try capture("fast-prompt")
        model.toggleSettings()
        try await Task.sleep(for: .milliseconds(300))
        guard window.makeFirstResponder(view) else { throw Failure("No agent input") }
        let count = try store.projectTasks(in: project).count
        try returnKey()
        try await Task.sleep(for: .milliseconds(1800))
        guard try String(contentsOf: source, encoding: .utf8) == "Fifth", let latest = try versions.history(project: project).first,
              try before(latest.id) == "- Fifth\n+ Fourth", try store.projectTasks(in: project).count == count else {
            throw Failure("A recalled request has no restore point")
        }
        // Every file is new and the reader writes as soon as it has the line, so there can be no restore point.
        try fill("Changed row")
        let known = try versions.history(project: project).count
        try paste("Sort them")
        try returnKey()
        try await Task.sleep(for: .milliseconds(900))
        guard try String(contentsOf: source, encoding: .utf8) == "Sixth", try versions.history(project: project).count == known,
              let pane = model.activeSpace.activePane, pane.selection.receipt?.note != nil,
              model.projectWork.notices[project.path] != nil else { throw Failure("A missing restore point was not reported") }
        try capture("missed-restore-point")
        try "Return 60 ms after a paste. Restore point linked \(took) after Return. Recalled request covered. Miss reported in the pane.\n"
            .write(to: directory.appendingPathComponent("fast-prompt.txt"), atomically: true, encoding: .utf8)
    }
}
