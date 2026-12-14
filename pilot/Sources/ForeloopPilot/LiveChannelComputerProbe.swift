import AppKit
@preconcurrency import ApplicationServices
import ForeloopCore
import GhosttyTerminal
import Vision

extension TerminalInteractionProbe {
    /// The local fixture checks staging. The live path leaves submission and per-app consent to the operator.
    func stageChannelComputer(live: Bool) async throws {
        guard Bundle.main.bundleIdentifier == "com.elvisobi.foreloop.pilot.test" else {
            throw Failure("The live computer trial uses Foreloop Test.")
        }
        let files = FileManager.default
        let permissions = "Foreloop Test macOS grants: Accessibility \(AXIsProcessTrusted()), Screen Recording \(CGPreflightScreenCaptureAccess())."
        try permissions.write(to: directory.appendingPathComponent("macos-grants.txt"), atomically: true, encoding: .utf8)
        let scratch = directory.appendingPathComponent("Button Trial Project", isDirectory: true)
        try files.createDirectory(at: scratch, withIntermediateDirectories: false)
        model.openProject(scratch, in: "shell")
        guard let project = model.projects.entry(at: scratch.resolvingSymlinksInPath().path),
              let store = model.channelStore, let slot = model.spaces.firstIndex(where: { $0.id == "claude" }) else {
            throw Failure("The test Project or Claude Space is unavailable.")
        }
        let isolatedCLI = directory.appendingPathComponent("claude-fixture-session")
        let capturedInput = directory.appendingPathComponent("local-client-input")
        func quoted(_ value: String) -> String { "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let script: String
        if live {
            guard let binary = model.spaces[slot].resolution.binaryPath else { throw Failure("Install Claude Code to run the live check.") }
            // Remove custom connections and code-running tools from this disposable session.
            script = "exec " + quoted(binary) + " --safe-mode --no-chrome --permission-mode manual --tools ''"
        } else {
            script = "/bin/stty -icanon -echo -icrnl min 1 time 0 || exit 1\n"
                + "printf 'Local control ready\\n'\nexec /bin/cat > " + quoted(capturedInput.path)
        }
        try ("#!/bin/sh\n" + script + "\n").write(to: isolatedCLI, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: isolatedCLI.path)
        model.spaces[slot] = SpaceRuntime(definition: model.spaces[slot].definition,
                                          resolution: CLIResolution(binaryPath: isolatedCLI.path))
        let channel = try store.create(name: "Button trial", for: project)
        var reviewer = AgentProfile()
        reviewer.name = "Button Reviewer"
        reviewer.platformID = "claude"
        reviewer.permissions.computerUse = true
        guard let agent = try model.saveAgent(reviewer) else { throw Failure("Could not save the fixture reviewer.") }
        try store.setMember(agent.id, in: channel, included: true)
        let task = "Use only the built-in computer use tool and only the native app Foreloop Button Check (com.elvisobi.foreloop.button-check). Read its six-digit check code, click Record check exactly once, and reply with that code. Use no shell, files, web, other apps or clipboard. If access is unavailable, stop and say which permission is missing."
        let controls = ProbeControls(window: window)
        model.selectLayout(.workstation)
        model.selectLook(.paperStudio)
        model.inspectProject(.channels, for: project)
        try await wait(for: "The temporary Project's Channels was not visible in the review window.") {
            model.workspaceSheet == .channels && window.openModal == nil
        }
        let input = "/use @Button-Reviewer " + task
        let accessible = try? await controls.element("channel.composer")
        var field: NSObject? = accessible
        if field == nil, let frame = ModalRegistry.frame(in: window), let content = window.contentView {
            func editor(in view: NSView) -> NSTextView? {
                if let text = view as? NSTextView, text.isEditable, !text.isHiddenOrHasHiddenAncestor,
                   frame.intersects(text.convert(text.bounds, to: nil)) { return text }
                return view.subviews.lazy.compactMap { editor(in: $0) }.first
            }
            field = editor(in: content)
        }
        if let editor = field as? NSTextView {
            window.makeFirstResponder(editor)
            editor.insertText(input, replacementRange: editor.selectedRange())
        } else if let field, field.responds(to: NSSelectorFromString("setAccessibilityValue:")) {
            field.setValue(input, forKey: "accessibilityValue")
        } else { throw Failure("The visible Channel composer could not accept the test input.") }
        try await pressTrialButton("Review Computer use…", controls: controls)
        guard let approval = model.approvals.first, case .channelCommand(let plan) = approval.action,
              plan.command.kind == .computer, plan.command.text == task else { throw Failure("Unexpected computer-use review.") }
        try await pressTrialButton("Approve", controls: controls)
        try await wait(for: "The dedicated pane did not receive the reviewed Channel draft.") {
            model.activeSpaceID == "claude" && model.activeChannelDraft?.id == approval.id
                && model.activeSpace.activePane?.directory == project.path && model.activeSpace.terminalStatus == .open
        }
        var proof = "Entered /use in the visible Channel composer, approved the exact task and staged it in a dedicated Claude pane."
        if live {
            proof += " The operator controls submission.\n" + permissions
        } else {
            guard let terminal = model.activeSpace.terminalState,
                  let view = terminal.attachedPlatformView as? ForeloopTerminalView else { throw Failure("Missing local terminal.") }
            func screen() -> String { view.accessibilityValue() as? String ?? "" }
            try await wait(for: "The local control did not start.") { screen().contains("Local control ready") }
            if (try? await controls.press("channel.draft.insert." + plan.id.uuidString)) == nil {
                try await pressTrialButton("Insert Draft", controls: controls)
            }
            try await wait(for: "Insert Draft did not deliver the reviewed text to the local client.") {
                model.activeChannelDraft == nil && (try? String(contentsOf: capturedInput, encoding: .utf8))?.contains(plan.draftText) == true
            }
            let received = try Data(contentsOf: capturedInput)
            guard !received.contains(10), !received.contains(13) else { throw Failure("The local client received an unapproved submit.") }
            proof += " Insert Draft placed the prompt in the local control with zero submitted lines."
        }
        try (proof + "\n").write(to: directory.appendingPathComponent("channel-computer-stage.txt"), atomically: true, encoding: .utf8)
    }

    // SwiftUI may defer publishing a virtual button until VoiceOver requests it. Use the label
    // rendered in the same test window when that happens. No other application is captured.
    private func pressTrialButton(_ label: String, controls: ProbeControls) async throws {
        if (try? await controls.press(label)) != nil { return }
        guard let content = window.contentView, let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) else {
            throw Failure("Could not capture the test window.")
        }
        content.cacheDisplay(in: content.bounds, to: bitmap)
        guard let image = bitmap.cgImage else { throw Failure("The test window is empty.") }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        let clean = { (s: String) in s.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines)) }
        guard let rect = request.results?.first(where: { $0.topCandidates(1).first.map { clean($0.string) == clean(label) } == true })?.boundingBox else {
            if ProcessInfo.processInfo.arguments.contains("--probe-channel-computer-staging") {
                try bitmap.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("missing-control.png"))
            }
            throw Failure("The signed test window is missing the visible " + label + " button.")
        }
        let box = content.convert(content.bounds, to: nil)
        try click(NSPoint(x: box.minX + rect.midX * box.width, y: box.minY + rect.midY * box.height), in: window)
        try await Task.sleep(for: .milliseconds(250))
    }
}
