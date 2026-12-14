import AppKit
import ForeloopCore
import GhosttyTerminal

/// Reads the Shell's terminal the way VoiceOver does, through its accessibility answers, after known output: each
/// screen row is a line, the insertion point follows the terminal's cursor (moved with the Left arrow), the
/// attributed text matches the plain text, and every range has bounds on the row it is on, so VoiceOver can
/// speak the text and draw its cursor over it. Writes `voiceover-report.txt`.
@MainActor
struct VoiceOverProbe {
    let model: PilotModel
    let shell: TerminalViewState
    let window: NSWindow
    let directory: URL

    func run() async throws {
        model.selectSpace(id: "shell")
        guard let view = shell.attachedPlatformView as? ForeloopTerminalView else { throw Failure("The Shell has no terminal view") }
        window.makeFirstResponder(view)
        var report = ["VoiceOver reading of the Shell terminal"]

        try require(shell.paste(text: "clear; printf 'alpha\\nbeta\\ngamma\\n'") && shell.sendKey(.enter),
                    "Could not run the known output")
        try await wait(for: "The known output never reached VoiceOver's text") {
            line(0, of: view) == "alpha" && line(1, of: view) == "beta" && line(2, of: view) == "gamma"
                && view.accessibilityInsertionPointLineNumber() >= 3
        }
        let lines = view.accessibilityLine(for: view.accessibilityNumberOfCharacters()) + 1
        let promptLine = view.accessibilityInsertionPointLineNumber()
        report.append("Lines read: \(lines); the cursor's line: \(promptLine) (\"\(line(promptLine, of: view) ?? "")\")")
        try require(promptLine == lines - 1, "After the output, the insertion point is not on the prompt's line")
        let attributed = view.accessibilityAttributedString(for: view.accessibilityRange(forLine: 0))?.string
        report.append("Attributed text of line 0: \"\(attributed ?? "none")\"")
        try require(attributed == "alpha", "VoiceOver's attributed text does not match the screen")

        // The cursor in the middle of a typed line: the insertion point must follow it, not sit at the end.
        try require(shell.paste(text: "echo hi"), "Could not type the half line")
        try await wait(for: "The typed line never reached VoiceOver's text") {
            line(promptLine, of: view)?.contains("echo hi") == true
        }
        for _ in 0..<3 { try require(shell.sendKey(.arrowLeft), "The Left arrow was not accepted") }
        let typed = view.accessibilityRange(forLine: promptLine)
        let expected = typed.location + ((line(promptLine, of: view) ?? "") as NSString).range(of: "echo hi").location + 4
        try await wait(for: "The insertion point did not follow the cursor to \(expected)") {
            view.accessibilitySelectedTextRange().location == expected
        }
        report.append("After typing \"echo hi\" and three Left arrows: insertion point \(expected), on the space")

        // Bounds: the insertion point's cell is where the engine draws its caret, and lines stack a cell apart.
        let caret = view.firstRect(forCharacterRange: NSRange(location: 0, length: 0), actualRange: nil)
        let point = view.accessibilityFrame(for: NSRange(location: expected, length: 0))
        let first = view.accessibilityFrame(for: view.accessibilityRange(forLine: 0))
        let second = view.accessibilityFrame(for: view.accessibilityRange(forLine: 1))
        report.append("Caret \(describe(caret)); insertion point bounds \(describe(point))")
        report.append("Line 0 bounds \(describe(first)); line 1 bounds \(describe(second))")
        try require(abs(point.minY - caret.minY) < 1 && abs(point.height - caret.height) < 1,
                    "The insertion point's bounds are not on the caret's row")
        try require(abs(point.minX - caret.minX) <= point.width / 2 + 1, "The insertion point's bounds are not on the caret's cell")
        try require(abs((first.minY - second.minY) - point.height) < 1 && abs(first.height - point.height) < 1,
                    "Lines are not one cell high and one cell apart")
        try require(abs(first.width - 5 * point.width) < 1, "\"alpha\" is not five cells wide")
        try require(window.frame.contains(first), "Line 0's bounds are outside the window")

        // A point on screen finds the character drawn there.
        let gamma = view.accessibilityRange(forLine: 2)
        let m = NSRange(location: gamma.location + 2, length: 1)
        let cell = view.accessibilityFrame(for: m)
        let found = view.accessibilityRange(for: NSPoint(x: cell.midX, y: cell.midY))
        report.append("The middle of \"gamma\"'s first m is at \(describe(cell)) and reads as range \(found.location)+\(found.length)")
        try require(found == m, "A point on screen does not find the character drawn there")

        try require(shell.sendKey(.u, modifiers: .ctrl), "Could not clear the half line")
        report.append("Passed.")
        try report.joined(separator: "\n").write(to: directory.appendingPathComponent("voiceover-report.txt"),
                                                 atomically: true, encoding: .utf8)
    }

    /// For a check by ear (`--probe-voiceover-hold`): leaves three short lines in the Shell with the terminal
    /// focused and the window in front, then every 15 seconds the Claude tab asks for you in turn (finished, a
    /// question, an approval), so a person with VoiceOver on can hear the terminal read and each announcement.
    /// Nothing runs in the Claude Space. Ends when the window closes.
    func hold() async throws {
        model.selectSpace(id: "shell")
        guard let view = shell.attachedPlatformView as? ForeloopTerminalView,
              let claude = model.spaces.first(where: { $0.id == "claude" }) else { throw Failure("No Shell or Claude Space") }
        try require(shell.paste(text: "clear; printf 'VoiceOver check, line one\\nline two\\nline three\\n'") && shell.sendKey(.enter),
                    "Could not write the lines to read")
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        try "ready".write(to: directory.appendingPathComponent("voiceover-hold-ready"), atomically: true, encoding: .utf8)
        var turn = 0
        while window.isVisible {
            try await Task.sleep(for: .seconds(15))
            guard window.isVisible else { break }
            claude.attention = nil
            model.raiseAttention([SpaceAttention.finished, .question, .approval][turn % 3], in: claude)
            turn += 1
        }
    }

    private func line(_ index: Int, of view: ForeloopTerminalView) -> String? {
        view.accessibilityString(for: view.accessibilityRange(forLine: index))
    }

    private func describe(_ rect: NSRect) -> String {
        String(format: "x %.1f y %.1f, %.1f x %.1f", rect.minX, rect.minY, rect.width, rect.height)
    }

    private func wait(for message: String, until ready: () -> Bool) async throws {
        for _ in 0..<50 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw Failure(message)
    }

    private func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        guard condition() else { throw Failure(message) }
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
