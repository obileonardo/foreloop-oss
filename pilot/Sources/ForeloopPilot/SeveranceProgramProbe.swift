import AppKit
import ForeloopCore

/// Checks the visible program against the frame of the original native terminal, including with an inspector open.
@MainActor
struct SeveranceProgramProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    func run(capture: (String) throws -> Void) async throws {
        window.makeKeyAndOrderFront(nil)
        model.selectLayout(.severance)
        model.closeProjects()
        model.showInlineMeters = false
        model.setSeveranceGlow(100)
        guard let terminal = model.activeSpace.terminalState,
              let surface = terminal.surface, let view = terminal.attachedPlatformView as? ForeloopTerminalView else {
            throw TerminalInteractionProbe.Failure("Missing native Shell terminal")
        }
        let marker = "Foreloop program probe"
        terminal.paste(text: " printf '\\nForeloop program %s\\n' probe")
        terminal.sendKey(.enter)
        try await wait("Shell did not print the fixture") { view.screenRows?()?.rows.contains { $0.contains(marker) } == true }
        var report: [String] = []
        func snapshot(_ name: String) throws {
            try capture(name)
        }
        for (size, sizeName) in [(NSSize(width: 1440, height: 900), "desktop"), (WorkspaceView.minimumWindowSize, "minimum")] {
            window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
            for (look, inspector) in [(LookPreset.midnightGlass, false), (.paperStudio, true)] {
                model.selectLook(look)
                model.showThemeInspector = inspector
                try await Task.sleep(for: .milliseconds(420))
                let place = "\(sizeName)-\(look.rawValue)"
                let aperture = view.convert(view.bounds, to: nil)
                try snapshot(place + "-terminal")

                var cancelled = false
                func ask() {
                    _ = model.ask(WorkspaceConfirmation(title: "Close terminal tab?",
                        message: "Running sessions in this selection will end.", confirmTitle: "Close",
                        confirm: {}, cancel: { cancelled = true }))
                }
                ask()
                if place == "desktop-midnightGlass" {
                    try await captureRefresh(in: aperture)
                }
                try await wait("Confirmation did not mount") { ModalRegistry.frame(in: window) != nil }
                try await Task.sleep(for: .milliseconds(360))
                guard let dialog = ModalRegistry.frame(in: window), aperture.insetBy(dx: -2, dy: -2).contains(dialog),
                      view.convert(view.bounds, to: nil).equalTo(aperture) else {
                    throw TerminalInteractionProbe.Failure("Dialog or retained terminal moved outside the original aperture in \(place): \(aperture), \(String(describing: ModalRegistry.frame(in: window)))")
                }
                try snapshot(place + "-confirmation")
                send("\r", code: 36)
                try await wait("Return did not cancel in \(place)") { cancelled && model.confirmation == nil }
                func correctDestination() -> Bool {
                    inspector ? model.openWindows.last == .looks && window.firstResponder !== view : window.firstResponder === view
                }
                try await wait("Cancelling did not return to the visible workspace in \(place)") { correctDestination() }

                model.workspaceSheet = .commandPalette
                try await wait("Picker search did not receive focus") { (window.firstResponder as? NSTextView)?.isFieldEditor == true }
                guard let editor = window.firstResponder as? NSTextView else { throw TerminalInteractionProbe.Failure("Missing search field") }
                if NSApp.isActive {
                    await ProbeControls.exposeNativeHierarchy()
                    let checker = TerminalInteractionProbe(model: model, shell: terminal, window: window, directory: directory)
                    report.append(try checker.paletteRowsAreNamed(in: place))
                }
                editor.insertText("split", replacementRange: NSRange(location: NSNotFound, length: 0))
                try await Task.sleep(for: .milliseconds(380))
                guard let picker = ModalRegistry.frame(in: window), aperture.insetBy(dx: -2, dy: -2).contains(picker) else {
                    throw TerminalInteractionProbe.Failure("Picker did not adapt to the \(place) aperture")
                }
                try snapshot(place + "-picker")
                cancelled = false
                ask()
                try await wait("Confirmation did not take focus away from the picker") {
                    model.confirmation != nil && !(window.firstResponder as? NSTextView == editor)
                }
                try await Task.sleep(for: .milliseconds(360))
                try snapshot(place + "-nested")
                send("\t", code: 48, equivalent: false)
                guard window.firstResponder !== view else { throw TerminalInteractionProbe.Failure("Tab reached the terminal through the dialog") }
                send("\u{1b}", code: 53)
                try await wait("Escape dismissed the wrong program in \(place)") { cancelled && model.workspaceSheet == .commandPalette }
                try await wait("The retained picker did not regain its text field") {
                    (window.firstResponder as? NSTextView)?.string == "split"
                }
                send("\u{1b}", code: 53)
                try await wait("Escape did not return to the visible workspace in \(place)") {
                    model.workspaceSheet == nil && correctDestination()
                }
                if inspector {
                    try await ProbeControls(window: window).press("Close Looks")
                    try await wait("Closing Looks did not restore the original Shell in \(place)") { window.firstResponder === view }
                }
                let proof = "CRT121_" + place
                guard terminal.paste(text: " printf '\\nCRT121_%s\\n' " + place) else {
                    throw TerminalInteractionProbe.Failure("Could not stage the restored Shell input check in " + place)
                }
                send("\r", code: 36)
                try await wait("The restored Shell did not run new input in " + place) {
                    view.screenRows?()?.rows.contains { $0.trimmingCharacters(in: .whitespaces) == proof } == true
                }
                guard terminal.surface === surface, view.screenRows?()?.rows.contains(where: { $0.contains(marker) }) == true else {
                    throw TerminalInteractionProbe.Failure("The original terminal surface or its output was lost in \(place)")
                }
                report.append("\(place), inspector \(inspector ? "open" : "closed"): terminal \(NSStringFromRect(aperture)); confirmation \(NSStringFromRect(dialog)); picker \(NSStringFromRect(picker)); Return, Tab, nested Escape, Shell focus and scrollback passed.")
            }
        }
        model.showThemeInspector = false
        model.openFloatingWindow(.exploreAgents)
        try await Task.sleep(for: .milliseconds(400))
        try snapshot("minimum-explore")
        model.setSeveranceGlow(0)
        try await Task.sleep(for: .milliseconds(380))
        try snapshot("minimum-explore-glow-off")
        model.workspaceSheet = nil
        try await wait("Explore failed to return to Shell") { window.firstResponder === view }
        try (report.joined(separator: "\n") + "\n").write(to: directory.appendingPathComponent("severance-program-report.txt"),
                                                          atomically: true, encoding: .utf8)
    }

    /// A narrow strip of the actual window isolates the refresh from the clock, cursor, meter and buttons.
    private func captureRefresh(in aperture: NSRect) async throws {
        guard let content = window.contentView?.superview ?? window.contentView else { return }
        let strip = CGRect(x: aperture.minX + aperture.width * 0.08, y: aperture.minY + 20,
                           width: 96, height: max(1, aperture.height - 40))
        let rect = content.convert(strip, from: nil)
        let start = ContinuousClock.now
        for index in 0..<15 {
            try await Task.sleep(until: start.advanced(by: .milliseconds(35 * index)), clock: .continuous)
            guard let bitmap = content.bitmapImageRepForCachingDisplay(in: rect) else { throw CocoaError(.fileWriteUnknown) }
            content.cacheDisplay(in: rect, to: bitmap)
            guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: directory.appendingPathComponent(String(format: "refresh-%02d.png", index)))
        }
    }

    private func send(_ characters: String, code: UInt16, equivalent: Bool = true) {
        guard let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: code) else { return }
        if !equivalent || !window.performKeyEquivalent(with: key) { NSApp.sendEvent(key) }
    }

    private func wait(_ message: String, until ready: () -> Bool) async throws {
        for _ in 0..<50 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(60))
        }
        throw TerminalInteractionProbe.Failure(message)
    }
}
