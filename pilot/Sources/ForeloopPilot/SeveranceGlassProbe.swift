import AppKit
import ForeloopCore
import GhosttyTerminal

/// Replays local terminal output with the same SGR styles used by chat and diff interfaces.
@MainActor
struct SeveranceGlassProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    func run(capture: (String) throws -> Void) async throws {
        let oldFrame = window.frame
        let oldGlow = model.severanceGlowPercent
        let oldMeters = model.showInlineMeters
        defer {
            model.setSeveranceGlow(oldGlow)
            model.showInlineMeters = oldMeters
            window.setFrame(oldFrame, display: true)
        }
        model.selectSpace(id: "shell")
        model.selectLook(.midnightGlass)
        model.selectLayout(.severance)
        model.showInlineMeters = false
        guard let terminal = model.activeSpace.terminalState, let surface = terminal.surface else {
            throw TerminalInteractionProbe.Failure("Severance did not mount the fixture terminal")
        }
        // Include the private input panel, a dim reply, both 16-colour and true-colour patches, and an input field.
        // Each explicit panel includes stable blank cells for measuring its background in the final capture.
        let fixture = directory.appendingPathComponent("readability.ansi")
        let esc = "\u{1B}["
        func band(_ text: String, _ style: String) -> String {
            esc + style + "m" + text.padding(toLength: 84, withPad: " ", startingAt: 0) + esc + "0m"
        }
        let lines = [
            "Project review",
            "",
            band("  Review the retry delay and show the proposed change.", "48;2;43;53;70;38;2;167;179;193"),
            "",
            esc + "2mContext: two files reviewed" + esc + "0m",
            "The retry delay now increases after the first attempt.",
            "",
            band("  -  let delay = attempt", "48;2;63;35;43;38;2;173;130;140"),
            band("  +  let delay = attempt + 1", "48;2;33;58;47;38;2;136;173;150"),
            "",
            esc + "31m- previous behaviour" + esc + "0m    " + esc + "32m+ proposed behaviour" + esc + "0m",
            "",
            band("  > Ask about this change", "48;2;36;44;62;2;37")
        ]
        try (esc + "2J" + esc + "H" + esc + "?25l" + lines.joined(separator: "\n"))
            .write(to: fixture, atomically: true, encoding: .utf8)
        let quoted = "'" + fixture.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let command = " PS1='' RPROMPT='' PROMPT_EOL_MARK=''; /bin/cat " + quoted
        var report: [String] = []
        for (size, label) in [(NSSize(width: 1440, height: 900), "desktop"), (WorkspaceView.minimumWindowSize, "minimum")] {
            window.setFrame(NSRect(origin: oldFrame.origin, size: size), display: true)
            try await Task.sleep(for: .milliseconds(350))
            guard window.frame.size == size else {
                throw TerminalInteractionProbe.Failure("Severance did not reach the requested window size")
            }
            guard terminal.paste(text: command), terminal.sendKey(.enter) else {
                throw TerminalInteractionProbe.Failure("Severance could not print the fixture")
            }
            let reader = terminal.attachedPlatformView as? ForeloopTerminalView
            var ready = false
            for _ in 0..<30 {
                let rows = reader?.screenRows?()?.rows ?? []
                if rows.contains(where: { $0.contains("Ask about this change") }) && rows.contains(where: { $0.contains("Project review") }) {
                    ready = true
                    break
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            guard ready, let grid = terminal.surfaceSize, terminal.surface === surface else {
                throw TerminalInteractionProbe.Failure("The fixture did not survive the resize")
            }
            for glow in [100, 0] {
                model.setSeveranceGlow(glow)
                try await Task.sleep(for: .milliseconds(350))
                try capture("severance-chat-\(label)-glow-\(glow)")
            }
            report.append("\(label) | \(grid.columns) x \(grid.rows) | retained surface, message, dim text, ANSI and true-colour diff, input")
        }
        try report.joined(separator: "\n").write(to: directory.appendingPathComponent("severance-glass-report.txt"),
                                                atomically: true, encoding: .utf8)
    }
}
