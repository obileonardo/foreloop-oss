import AppKit
import ForeloopCore

/// Runs after ``FourSpaceProbe`` (four fixture shells, Shell on screen). Each agent Space out of sight sends its own
/// kind of signal through the path the real agent uses: Codex an OSC 9 notification, Claude a hook event through the
/// receiver named in its environment, Antigravity a working then idle status line, and Grok's hook file command run by
/// `sh`. Checks that each tab gets its wait, that the Space on screen gets none, that opening a Space clears it, that
/// turning the setting off clears every tab and removes the hook file, and captures every layout at a pulse's peak, at
/// rest and with Reduce Motion's steady highlight.
@MainActor
struct AttentionProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL
    let capture: (NSWindow, String) throws -> Void

    func run() async throws {
        var report: [String] = []
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("foreloop-attention-probe-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".grok"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        model.grokHooksDirectory = home.appendingPathComponent(".grok/hooks", isDirectory: true)
        guard model.useSpaceAttention else { throw failure("Attention alerts were not on by default") }

        var notices: [String: [SpaceAttention]] = [:]
        model.deliverAgentNotice = { name, wait in notices[name, default: []].append(wait) }
        guard model.terminalSettings.notifyOnAgentAttention != true else { throw failure("Notices should start off") }
        model.requestCommandNotificationAccess = { false }
        await model.setAgentNotices(true)
        guard model.terminalSettings.notifyOnAgentAttention != true else { throw failure("Denial enabled notices") }
        model.requestCommandNotificationAccess = { true }
        await model.setAgentNotices(true)
        guard model.terminalSettings.notifyOnAgentAttention == true else { throw failure("Notice opt-in failed") }
        model.selectSpace(id: "shell")
        try await settle(300)
        try type(#"printf '\033]9;%s\007' 'Approval requested: rm -rf build'"#, in: "codex")
        try type(#"printf '%s' '{"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion"}' | "$FORELOOP_ATTENTION_RECEIVER" --receive-attention claude"#,
                 in: "claude")
        try type(#"for s in working idle; do printf '{"agent_state":"%s"}' "$s" | "$FORELOOP_ATTENTION_RECEIVER" --receive-antigravity-status - "$FORELOOP_ATTENTION"; done"#,
                 in: "antigravity")
        try await wait("Codex approval, Claude question and Antigravity finished never all arrived") {
            attention("codex") == .approval && attention("claude") == .question && attention("antigravity") == .finished
        }
        guard attention("shell") == nil else { throw failure("The Space on screen was marked") }
        for (id, expected) in [("codex", SpaceAttention.approval), ("claude", .question), ("antigravity", .finished)] {
            guard let runtime = space(id), let pane = runtime.activePane, runtime.paneStatus(pane) == expected.label else {
                throw failure("The pane preview missed the reported activity for \(id)")
            }
        }
        guard notices == ["Codex": [.approval], "Claude": [.question], "Antigravity": [.finished]] else {
            throw failure("Unexpected background notice types or duplicate delivery")
        }
        await model.setAgentNotices(false)
        report.append("Notices defaulted off, handled denial and opt-in, then delivered each of three event types once.")
        report.append("Pane statuses matched approval, question and completed work from the fixture shells.")
        guard let codex = space("codex"), spaceStatusLabel(codex, nil).hasPrefix("Needs approval") else {
            throw failure("Codex's tab value does not say it needs approval")
        }
        report.append("Out of sight: Codex OSC 9 gave approval, Claude's hook question, Antigravity working then idle finished.")
        report.append("Shell, on screen, stayed clear. Codex's tab value: \(spaceStatusLabel(codex, nil)).")

        try await captureLayouts(&report)

        model.selectSpace(id: "claude")
        try await settle(300)
        guard attention("claude") == nil else { throw failure("Opening Claude did not clear its question") }
        try type(#"printf '%s' '{"hook_event_name":"Stop"}' | "$FORELOOP_ATTENTION_RECEIVER" --receive-attention claude"#,
                 in: "claude")
        try await settle(800)
        model.refreshAttention()
        guard attention("claude") == nil else { throw failure("Claude on screen was marked when it finished") }
        report.append("Opening Claude cleared its question; a finished turn while it was on screen left it clear.")

        model.selectSpace(id: "shell")
        try await settle(300)
        guard try GrokAttentionHook.install(in: model.grokHooksDirectory) else { throw failure("No Grok hook file") }
        let hookFile = model.grokHooksDirectory.appendingPathComponent(GrokAttentionHook.fileName)
        let written = String(decoding: try Data(contentsOf: hookFile), as: UTF8.self)
        guard written.contains("--receive-attention grok"), !GrokAttentionHook.command.contains("'") else {
            throw failure("The Grok hook file does not hold Foreloop's command")
        }
        try type(#"printf '%s' '{"hookEventName":"Notification","message":"Grok needs your permission to run a command"}' | sh -c '"#
                 + GrokAttentionHook.command + "'", in: "claude")
        try await wait("Grok's hook command, run by sh in a Foreloop terminal, did not raise an approval") {
            attention("claude") == .approval
        }
        report.append("Grok's hook command, run by sh with a permission notification, raised Claude's tab to approval.")

        guard notices.values.flatMap({ $0 }).count == 3 else { throw failure("A notice escaped after opt-out") }
        report.append("No further notices after opt-out.")
        model.setSpaceAttention(false)
        guard model.spaces.allSatisfy({ $0.attention == nil && $0.paneSignals.isEmpty }),
              !FileManager.default.fileExists(atPath: hookFile.path) else {
            throw failure("Turning attention off left a tab marked or the Grok hook file in place")
        }
        model.setSpaceAttention(true)
        guard model.useSpaceAttention, model.terminalSettings.spaceAttention == nil else {
            throw failure("Attention did not turn back on")
        }
        report.append("Turning it off cleared every tab and removed the hook file; on again saved no choice (the default).")

        try (report.joined(separator: "\n") + "\n")
            .write(to: directory.appendingPathComponent("attention-report.txt"), atomically: true, encoding: .utf8)
    }

    /// Every layout, each at a pulse's peak, at rest and held steady.
    private func captureLayouts(_ report: inout [String]) async throws {
        let original = model.workspaceLayout
        defer {
            SpaceAttentionMark.probeLevel = nil
            model.selectLayout(original)
        }
        for layout in WorkspaceLayout.allCases {
            model.selectLayout(layout)
            for (level, label) in [(1.0, "peak"), (0.0, "rest"), (0.6, "steady")] {
                SpaceAttentionMark.probeLevel = level
                for space in model.spaces where space.attention != nil {
                    let held = space.attention
                    space.attention = nil
                    space.attention = held
                }
                try await settle(450)
                let name = ["attention", layout.rawValue, label].joined(separator: "-")
                try capture(window, name)
                report.append("  \(name)")
            }
        }
    }

    private func attention(_ id: String) -> SpaceAttention? { space(id)?.attention }

    private func space(_ id: String) -> SpaceRuntime? { model.spaces.first { $0.id == id } }

    private func type(_ command: String, in id: String) throws {
        guard let terminal = space(id)?.terminalState, terminal.paste(text: command), terminal.sendKey(.enter) else {
            throw failure("The \(id) terminal did not take a command")
        }
    }

    private func wait(_ message: String, _ condition: () -> Bool) async throws {
        for _ in 0..<40 {
            model.refreshAttention()
            if condition() { return }
            try await settle(150)
        }
        throw failure(message)
    }

    private func settle(_ milliseconds: Int) async throws {
        try await Task.sleep(for: .milliseconds(milliseconds))
    }

    private func failure(_ message: String) -> Error {
        CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
