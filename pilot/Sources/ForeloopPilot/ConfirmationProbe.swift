import AppKit
import ForeloopCore

/// Opens a harmless confirmation in each layout, and in each Look in the Workstation, and captures it with the window
/// behind it (#30). Checks that Return answers Cancel, Escape cancels and only a yes runs the action.
@MainActor
struct ConfirmationProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    private final class Answer { var value: Bool? }

    func run(capture: (NSWindow, String) throws -> Void) async throws {
        var notes: [String] = []
        let startLayout = model.workspaceLayout
        let cases: [(WorkspaceLayout, LookPreset)] = [
            (.workstation, .midnightGlass), (.workstation, .paperStudio), (.workstation, .monoGrid),
            (.silo, .midnightGlass), (.roadster, .midnightGlass), (.severance, .midnightGlass),
        ]
        for (layout, preset) in cases {
            model.selectLook(preset)
            model.selectLayout(layout)
            try await settle(500)
            let name = "confirmation-\(layout.rawValue)-\(preset.rawValue)"

            // Return presses Cancel, the filled button.
            let answer = Answer()
            let sheet = try await open(answer)
            try capture(window, name + "-window")
            try capture(sheet, name)
            let handled = sheet.performKeyEquivalent(with: key("\r", code: 36, in: sheet))
            try await wait("Return did not answer the confirmation in \(name)") { answer.value != nil }
            try require(answer.value == false, "Return confirmed in \(name)")
            try await noSheet()

            // Escape cancels.
            let escaped = Answer()
            let second = try await open(escaped)
            _ = second.performKeyEquivalent(with: key("\u{1b}", code: 53, in: second))
            try await wait("Escape did not cancel in \(name)") { escaped.value != nil }
            try require(escaped.value == false, "Escape confirmed in \(name)")
            try await noSheet()
            notes.append("\(name): captured; Return answered Cancel (key equivalent handled: \(handled)); Escape cancelled.")
        }

        // A yes runs the action, once.
        let yes = Answer()
        _ = try await open(yes)
        guard let question = model.confirmation else { throw Failure("The confirmation was not open") }
        model.answerConfirmation(question.id, allow: true)
        model.answerConfirmation(question.id, allow: true)
        try await noSheet()
        try require(yes.value == true && model.confirmation == nil, "Confirming did not run the action")
        notes.append("Confirming ran the action once; a second answer did nothing.")

        model.selectLook(.midnightGlass)
        model.selectLayout(startLayout)
        try (notes.joined(separator: "\n") + "\n")
            .write(to: directory.appendingPathComponent("confirmation-report.txt"), atomically: true, encoding: .utf8)
    }

    private func open(_ answer: Answer) async throws -> NSWindow {
        let asked = model.ask(WorkspaceConfirmation(
            title: "Close terminal tab?", message: "Running sessions in this selection will end.", confirmTitle: "Close",
            confirm: { answer.value = true }, cancel: { answer.value = false }))
        try require(asked, "Another confirmation was already open")
        for _ in 0..<40 {
            if let sheet = window.openModal {
                try await settle(450)
                return sheet
            }
            try await settle(100)
        }
        throw Failure("The confirmation did not open as a sheet")
    }

    private func key(_ characters: String, code: UInt16, in sheet: NSWindow) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                         windowNumber: sheet.windowNumber, context: nil, characters: characters,
                         charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }

    private func noSheet() async throws {
        try await wait("The confirmation did not close") { window.openModal == nil }
        try await settle(300)
    }

    private func settle(_ milliseconds: Int) async throws {
        try await Task.sleep(for: .milliseconds(milliseconds))
    }

    private func wait(_ message: String, until ready: () -> Bool) async throws {
        for _ in 0..<60 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw Failure(message)
    }

    private func require(_ condition: Bool, _ message: String) throws {
        guard condition else { throw Failure(message) }
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
