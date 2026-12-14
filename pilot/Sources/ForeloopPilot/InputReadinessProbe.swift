import AppKit
import Carbon.HIToolbox
import ForeloopCore
import GhosttyTerminal

/// Measure a disposable zsh prompt and its echo. This reads Ghostty cells,
/// not display scanout. No input is submitted to the shell.
@MainActor
struct InputReadinessProbe {
    let model: PilotModel
    let directory: URL

    func run() async throws {
        guard !BuildVariant.isDaily, model.activeSpaceID == "shell",
              let terminal = model.activeSpace.terminalState else { throw CocoaError(.userCancelled) }
        let prompt = "FORELOOP_READY>"
        func echoed(_ suffix: String) -> Bool {
            guard let grid = terminal.surfaceSize, grid.rows > 0, grid.columns > 0 else { return false }
            let count = Int(grid.rows) * Int(grid.columns)
            return terminal.surface?.readCells(0...(count - 1), columns: Int(grid.columns),
                viewport: true)?.text.contains(prompt + suffix) == true
        }
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while ContinuousClock.now < deadline {
            if let view = terminal.attachedPlatformView, let window = view.window,
               window.isKeyWindow, window.firstResponder === view,
               window.occlusionState.contains(.visible), echoed("") { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        guard let view = terminal.attachedPlatformView, let window = view.window,
              window.isKeyWindow, window.firstResponder === view,
              window.occlusionState.contains(.visible), echoed("") else {
            throw TerminalInteractionProbe.Failure("Expected the isolated foreground zsh prompt")
        }
        try Data().write(to: directory.appendingPathComponent("prompt-ready"))
        var typed = ""
        var samples: [Double] = []
        for _ in 0..<12 {
            try await Task.sleep(for: .milliseconds(60))
            guard window.isKeyWindow, view === window.firstResponder,
                  let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                      context: nil, characters: "x", charactersIgnoringModifiers: "x",
                      isARepeat: false, keyCode: UInt16(kVK_ANSI_X)) else { throw CocoaError(.userCancelled) }
            typed.append("x")
            let limit = ContinuousClock.now.advanced(by: .seconds(1))
            let sent = DispatchTime.now().uptimeNanoseconds
            NSApp.sendEvent(event)
            while !echoed(typed) {
                guard ContinuousClock.now < limit else {
                    throw TerminalInteractionProbe.Failure("The focused shell missed a key")
                }
                try await Task.sleep(for: .microseconds(250))
            }
            samples.append(Double(DispatchTime.now().uptimeNanoseconds - sent) / 1e6)
        }
        let sorted = samples.sorted()
        let report = String(format: "12 AppKit events to zsh echo in terminal cells, median %.2f ms, maximum %.2f ms. Display latency unmeasured.\n",
                            (sorted[5] + sorted[6]) / 2, sorted[11])
        try report.write(to: directory.appendingPathComponent("responsiveness.txt"), atomically: true, encoding: .utf8)
    }
}
