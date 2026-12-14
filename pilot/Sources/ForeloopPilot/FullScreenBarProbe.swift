import AppKit
import ForeloopCore
import GhosttyTerminal

extension TerminalInteractionProbe {
    /// Exercise the actual full-screen Space, including the system title bar moving to a different window.
    func checkFullScreenBar(capture: (String) throws -> Void) async throws {
        func strip(in view: NSView) -> WindowDragRegion.DragView? {
            if let region = view as? WindowDragRegion.DragView { return region }
            return view.subviews.lazy.compactMap { strip(in: $0) }.first
        }
        func settle() async throws { try await Task.sleep(for: .milliseconds(500)) }
        var entries = [String]()
        func record(_ line: String) throws {
            entries.append(line)
            try entries.joined(separator: "\n").write(to: directory.appendingPathComponent("full-screen.txt"),
                                                     atomically: true, encoding: .utf8)
        }
        @discardableResult
        func measure(_ name: String, fullScreen: Bool) throws -> [NSButton] {
            guard let content = window.contentView, let root = content.superview, let band = strip(in: content),
                  let metrics = band.measured, let screen = window.screen else { throw Failure("Missing title strip") }
            try require(window.styleMask.contains(.fullScreen) == fullScreen, "\(name) wrong window state")
            let kinds: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
            let buttons = fullScreen ? band.fullScreenButtons : kinds.compactMap { window.standardWindowButton($0) }
            try capture(name)
            try require(buttons.count == 3 && band.fullScreenButtons.count == (fullScreen ? 3 : 0), "\(name) button count")
            if fullScreen {
                let top = window.convertToScreen(band.convert(band.bounds, to: nil)).maxY
                try require(top <= screen.frame.maxY - screen.safeAreaInsets.top + 0.5, "\(name) overlaps camera")
                try require(abs(metrics.controlCenter - band.bounds.midY) < 0.5, "\(name) off-center title")
            }
            var right: CGFloat = 0
            for button in buttons {
                let rect = band.convert(button.bounds, from: button)
                let point = root.convert(NSPoint(x: rect.midX, y: rect.midY), from: band)
                let hit = root.hitTest(point)
                try require(button.window === window && button.isEnabled && !button.isHiddenOrHasHiddenAncestor &&
                            (hit === button || hit?.isDescendant(of: button) == true), "\(name) button unreachable at \(point)")
                try require(rect.minX > right && abs(rect.midY - metrics.controlCenter) < 0.5 &&
                            band.bounds.contains(rect), "\(name) misaligned window buttons")
                if fullScreen {
                    try require(button.accessibilityLabel()?.isEmpty == false, "\(name) missing accessibility label")
                }
                right = rect.maxX
            }
            try require(metrics.leadingInset >= right + 15, "\(name) first control overlaps window buttons")
            try record("\(name) \(band.bounds.height) pt strip, center \(metrics.controlCenter), three visible hit targets")
            return buttons
        }
        func enter() async throws {
            window.toggleFullScreen(nil)
            try await Task.sleep(for: .seconds(2))
            try await wait(for: "Full-screen controls did not appear") {
                guard let content = window.contentView else { return false }
                return strip(in: content)?.fullScreenButtons.count == 3
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        model.selectLayout(.severance)
        model.selectLook(.monoGrid)
        try await settle()
        try measure("before", fullScreen: false)
        try await enter()
        for layout in [WorkspaceLayout.severance, .workstation, .silo, .roadster] {
            model.selectLayout(layout)
            for compact in [false, true] {
                model.look.compactTitleBar = compact
                try await settle()
                try measure("\(layout.rawValue)-\(compact ? "compact" : "regular")", fullScreen: true)
            }
        }
        model.selectLayout(.severance)
        try await settle()
        let buttons = try measure("exit", fullScreen: true)
        buttons[2].performClick(nil)
        try await Task.sleep(for: .seconds(2))
        try measure("returned", fullScreen: false)
        try await enter()
        let second = try measure("minimize", fullScreen: true)
        second[1].performClick(nil)
        try await wait(for: "Minimize did not leave full screen and minimize") { window.isMiniaturized }
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .seconds(1))
        try measure("restored", fullScreen: false)
        try await enter()
        let last = try measure("close", fullScreen: true)
        model.setConfirmQuitWithSessions(true)
        try require(shell.paste(text: "/bin/sleep 30") && shell.sendKey(.enter), "Could not start fixture")
        try await wait(for: "Missing fixture Shell job") { model.quitInventory().jobs == 1 }
        last[0].performClick(nil)
        try await wait(for: "Close skipped live job confirmation") { model.confirmation?.title == "Quit Foreloop?" }
        guard let question = model.confirmation else { throw Failure("Missing quit question") }
        model.answerConfirmation(question.id, allow: false)
        try require(model.quitInventory().jobs == 1 && shell.sendKey(.c, modifiers: .ctrl), "Cancel lost the job")
        try await wait(for: "Fixture job did not stop") { model.quitInventory().jobs == 0 }
        try record("Exit, minimize, restore and close with cancel preserved the test shell.")
    }
}
