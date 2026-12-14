import AppKit
import ForeloopCore
import SwiftUI

/// Checks the actual roster, nested confirmation and project drawer using disposable local Spaces.
@MainActor
struct CRTDialogReviewProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL
    private var controls: ProbeControls { ProbeControls(window: window) }

    enum Review: String, CaseIterable {
        case roster = "--probe-crt-dialog-review"
        case display = "--probe-crt-dialog-display"
        case projects = "--probe-silo-project-focus"
    }

    func run(_ review: Review) async throws {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        model.selectLook(.midnightGlass)
        if review == .display {
            model.selectLayout(.severance)
            _ = try await verifyDisplayPreferences()
            return
        }
        for space in SpaceDefinition.defaultEight { model.addSpace(id: space.id) }
        guard let agent = model.spaces.first(where: { $0.id == "codex" }) else { throw failure("Codex fixture missing") }
        agent.updateResolution(CLIResolution(binaryPath: "/bin/zsh"))
        model.selectLayout(.severance)
        model.selectSpace(id: agent.id)
        model.startSpace(id: agent.id, overrideArguments: ["-f"])
        try await wait("Disposable Codex Space did not launch its local shell") { agent.terminalStatus == .open }
        var report = [String]()
        if review == .roster {
            for (name, size) in [("minimum", WorkspaceView.minimumWindowSize), ("desktop", NSSize(width: 1440, height: 900))] {
                report += try await verifyRoster(agent, size: size, name: name)
            }
        } else {
            report = try await verifyProjects(agent)
        }
        let name = review == .roster ? "crt-dialog-report.txt" : "silo-project-focus-report.txt"
        try (report.joined(separator: "\n") + "\n").write(to: directory.appendingPathComponent(name),
                                                           atomically: true, encoding: .utf8)
    }

    /// Render the production dialog with app-local accessibility inputs. The account's display settings stay put.
    private func verifyDisplayPreferences() async throws -> [String] {
        guard let parent = window.contentView else { throw failure("Missing review window content") }
        let states = [
            ("standard", 100, false, false, false),
            ("reduce-motion", 100, false, false, true),
            ("increase-contrast", 100, true, false, false),
            ("reduce-transparency", 100, false, true, false),
            ("zero-glow", 0, false, false, false)
        ]
        var report = [String]()
        let style = model.workspaceStyle
        for (name, glow, contrast, transparency, motion) in states {
            let dialog = WorkspaceModal(style: style, severanceChrome: .init(path: "FORELOOP // CONFIRM", icon: .shield)) {
                ConfirmationSheet(title: "Remove Codex from the bar?", message: "Its running session will end. Codex stays installed, and you can add it back from Explore Agents.",
                                  confirmTitle: "Remove", style: style, onConfirm: {}, onCancel: {})
            }
            let host = NSHostingView(rootView: AnyView(Color.clear))
            host.frame = NSRect(x: 12, y: 12, width: 880, height: 440)
            parent.addSubview(host, positioned: .above, relativeTo: nil)
            defer { host.removeFromSuperview() }
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(200))
            host.rootView = AnyView(dialog.modifier(SeveranceProgramOptics(glow: glow, increasedContrast: contrast,
                                          reduceTransparency: transparency, reduceMotion: motion, needsGlass: true)))
            let content = parent.superview ?? parent
            let strip = host.convert(NSRect(x: 80, y: 18, width: 36, height: 400), to: content)
            let start = ContinuousClock.now
            var distinct = Set<Data>()
            for index in 0..<12 {
                try await Task.sleep(until: start.advanced(by: .milliseconds(42 * index)), clock: .continuous)
                guard let bitmap = content.bitmapImageRepForCachingDisplay(in: strip) else { throw failure("Missing CRT raster sample") }
                content.cacheDisplay(in: strip, to: bitmap)
                guard let image = bitmap.representation(using: .png, properties: [:]) else { throw failure("Unreadable CRT raster sample") }
                distinct.insert(image)
            }
            guard let full = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw failure("Missing display accommodation image") }
            host.cacheDisplay(in: host.bounds, to: full)
            guard let data = full.representation(using: .png, properties: [:]) else { throw failure("Unreadable display accommodation image") }
            try data.write(to: directory.appendingPathComponent("dialog-" + name + ".png"))
            report.append("App-local " + name + " produced " + String(distinct.count) + " distinct raster-strip frames across 12 samples.")
            if name == "standard" ? distinct.count < 2 : distinct.count > 1 {
                throw failure("Unexpected native CRT refresh for " + name + ": " + String(distinct.count) + " distinct frames")
            }
        }
        try (report.joined(separator: "\n") + "\n").write(to: directory.appendingPathComponent("crt-display-report.txt"), atomically: true, encoding: .utf8)
        return report
    }

    private func verifyRoster(_ agent: SpaceRuntime, size: NSSize, name: String) async throws -> [String] {
        window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
        try await settle()
        await ProbeControls.exposeNativeHierarchy()
        guard let terminal = agent.terminalState, let original = terminal.surface,
              let terminalView = terminal.attachedPlatformView as? ForeloopTerminalView else { throw failure("The local shell is unavailable") }
        let marker = "CRT121_" + name
        guard terminal.paste(text: " printf '\\nCRT121_%s\\n' " + name) else { throw failure("Could not stage the local PTY check") }
        try await controls.press("Look: \(model.look.preset.name)")
        try await controls.press("Explore agents")
        guard model.barSpaceIDs.count == 8, model.openWindows.suffix(2).elementsEqual([.looks, .exploreAgents]) else {
            throw failure("The full roster did not open above Looks with the original terminal present")
        }
        let roster = try await frame(of: "Explore Agents window")
        let done = try await frame(of: "Done")
        let add = try await frame(of: "Add Custom Space…")
        let first = try await frame(of: "Remove Codex from the bar")
        guard roster.insetBy(dx: -2, dy: -2).contains(done), roster.insetBy(dx: -2, dy: -2).contains(add),
              roster.intersects(first) else { throw failure("Clipped compact roster or footer") }
        try await capture("severance-" + name + "-roster")
        let lastName = model.agentCatalogue.last!.definition.name
        let lastControl = "Remove \(lastName) from the bar"
        _ = try await controls.element(lastControl)
        // The dossier body scrolls independently above its fixed footer.
        if let list = scrollArea(at: NSPoint(x: first.midX, y: first.midY)) {
            guard let document = list.documentView, document.frame.height > list.contentView.bounds.height else {
                throw failure("The compact roster did not provide a scrollable body")
            }
            let clip = list.contentView
            let lastY = document.bounds.maxY - clip.bounds.height
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: document.isFlipped ? lastY : document.bounds.minY))
            list.reflectScrolledClipView(clip)
            try await settle()
            let last = try await frame(of: lastControl)
            let end = try await frame(of: "Done")
            guard roster.intersects(last), abs(done.midY - end.midY) < 1,
                  last.minY >= done.maxY - 2 else { throw failure("Bottom row did not scroll clear of the footer") }
            try await capture("severance-" + name + "-roster-end")
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: document.isFlipped ? document.bounds.minY : lastY))
            list.reflectScrolledClipView(clip)
            try await settle()
        } else {
            let last = try await frame(of: lastControl)
            guard roster.contains(last), last.minY >= done.maxY - 2 else { throw failure("The last row is unreachable") }
        }
        try await controls.press("Remove Codex from the bar")
        try await wait("Removal confirmation did not open") { model.confirmation != nil && ModalRegistry.frame(in: window) != nil }
        try await settle()
        _ = try await controls.element("Cancel", enabledOnly: true)
        _ = try await controls.element("Remove", enabledOnly: true)
        let aperture = terminalView.convert(terminalView.bounds, to: nil)
        guard model.confirmation?.title == "Remove Codex from the bar?", let dialog = ModalRegistry.frame(in: window),
              aperture.insetBy(dx: -2, dy: -2).contains(dialog), model.openWindows.last == .exploreAgents else {
            throw failure("Running-Space confirmation escaped the tube or replaced the roster")
        }
        try await capture("severance-" + name + "-remove-running-confirmation")
        try send("\r", code: 36)
        try await wait("Return did not cancel removal") { model.confirmation == nil }
        try await settle()
        guard model.isInBar(agent.id), terminal.surface === original, agent.isRunning, model.openWindows.last == .exploreAgents else {
            throw failure("Cancelling removal interrupted the session or closed its roster")
        }
        guard window.firstResponder !== terminalView else { throw failure("Cancelling the nested confirmation sent focus to the terminal behind the open roster") }
        try await controls.press("Remove Codex from the bar")
        try await wait("Second removal confirmation did not appear") { model.confirmation != nil && ModalRegistry.frame(in: window) != nil }
        try send("\t", code: 48)
        guard model.confirmation != nil, window.firstResponder !== terminalView else { throw failure("Tab left the nested confirmation") }
        try send("\u{1b}", code: 53)
        try await wait("Escape did not restore the roster") { model.confirmation == nil && model.openWindows.last == .exploreAgents }
        try await controls.press("Done")
        try await controls.press("Close Looks")
        try await wait("Closing the roster and Looks did not restore the original PTY") { window.firstResponder === terminalView && terminal.surface === original }
        try send("\r", code: 36)
        try await wait("Return did not execute the retained command in the original PTY") {
            terminalView.screenRows?()?.rows.contains { $0.trimmingCharacters(in: .whitespaces) == marker } == true
        }
        var report = ["Severance \(Int(window.frame.width))x\(Int(window.frame.height)), eight Spaces plus Explore, Looks open. Scroll reached \(lastName) with a fixed footer. Roster \(NSStringFromRect(roster)), footer action \(NSStringFromRect(done)).",
                      "Composited confirmation \(NSStringFromRect(dialog)) inside original terminal \(NSStringFromRect(aperture)). Return cancelled, Tab stayed out of the PTY, Escape returned to the roster, and the restored original PTY executed the command it held before opening the dialogs."]
        if name == "desktop" {
            model.showExploreAgents()
            try await controls.press("Remove Codex from the bar")
            try await controls.press("Remove")
            func removed() -> Bool { !model.isInBar(agent.id) && !agent.isRunning }
            try await wait("Remove neither closed the disposable session nor offered a session summary") {
                removed() || model.workspaceSheet?.rawValue == "sessionSummary"
            }
            if model.workspaceSheet?.rawValue == "sessionSummary" {
                guard agent.isRunning, model.isInBar(agent.id) else { throw failure("Removal ran before the summary decision") }
                try await controls.press("Skip")
                report.append("The running session stayed available for summary review. The native Skip button completed the close.")
            }
            try await wait("Explicit Remove did not end the disposable session and return to Explore Agents") {
                removed() && model.workspaceSheet == nil && model.openWindows.last == .exploreAgents
            }
            try await controls.press("Done")
            report.append("Explicit removal ended the disposable session and removed its Space from the bar.")
        }
        return report
    }

    private func verifyProjects(_ agent: SpaceRuntime) async throws -> [String] {
        model.selectLayout(.silo)
        try await wait("Disposable Silo Space did not open") { agent.terminalStatus == .open }
        var report = [String]()
        for (name, size) in [("minimum", WorkspaceView.minimumWindowSize), ("desktop", NSSize(width: 1440, height: 900))] {
            window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
            model.selectSpace(id: "shell")
            try await settle()
            await ProbeControls.exposeNativeHierarchy()
            let project = "Project: \(model.activeProjectName)"
            let layout = "Layout: \(model.workspaceLayout.name)"
            let look = "Look: \(model.look.preset.name)"
            let labels = [project, layout, "Approvals: \(model.channelPolicy.displayName)", "Instruments", look]
            var plates = [NSRect]()
            for label in labels { plates.append(try await frame(of: label)) }
            guard zip(plates, plates.dropFirst()).allSatisfy({ lhs, rhs in
                abs(lhs.midY - rhs.midY) < 1 && lhs.maxX <= rhs.minX + 1
            }) else { throw failure("Misaligned numbered title plates at \(name): \(plates)") }
            try await capture("silo-\(name)-plates")
            // These are the actual two controls. Perform both before yielding to reproduce a pending terminal focus.
            let spaceButton = try await controls.element("\(agent.definition.name) Space", enabledOnly: true)
            let projectButton = try await controls.element(project, enabledOnly: true)
            _ = spaceButton.value(forKey: "accessibilityPerformPress")
            _ = projectButton.value(forKey: "accessibilityPerformPress")
            do {
                try await wait("Projects did not focus search after the Space switch at \(name)") {
                    model.activeSpaceID == agent.id && model.openWindows.last == .projects && (window.firstResponder as? NSTextView)?.isFieldEditor == true
                }
            } catch {
                try await capture("silo-\(name)-project-focus-failure")
                let responder = window.firstResponder.map { String(describing: type(of: $0)) } ?? "none"
                throw failure("\(error). Active Space \(model.activeSpaceID), windows \(model.openWindows), responder \(responder)")
            }
            try await settle()
            guard let editor = window.firstResponder as? NSTextView, editor.isFieldEditor else {
                throw failure("A late terminal focus request took the Projects field at \(name)")
            }
            let needle = "no-project-matches-121"
            editor.insertText(needle, replacementRange: NSRange(location: NSNotFound, length: 0))
            _ = try await controls.element("No matching projects")
            let drawer = try await frame(of: "Projects window")
            guard editor.string == needle, window.contentView!.bounds.insetBy(dx: -2, dy: -2).contains(drawer) else {
                throw failure("Projects lost typed text or extended past the window at \(name)")
            }
            for (i, label) in labels.enumerated() {
                guard (try await frame(of: label)).equalTo(plates[i]) else { throw failure("Projects shifted the \(label) title plate at \(name)") }
            }
            try await capture("silo-\(name)-projects")
            if name == "desktop" {
                guard let terminal = agent.terminalState, let view = terminal.attachedPlatformView, let content = window.contentView else {
                    throw failure("No native Silo terminal for the pointer focus check")
                }
                let area = view.convert(view.bounds, to: nil)
                let points = [NSPoint(x: area.minX + 12, y: area.midY), NSPoint(x: area.maxX - 12, y: area.midY)]
                guard let exposed = points.first(where: { point in
                    guard let hit = content.hitTest(content.convert(point, from: nil)) else { return false }
                    return hit === view || hit.isDescendant(of: view)
                }) else { throw failure("No exposed terminal alongside the Projects window") }
                try TerminalInteractionProbe(model: model, shell: terminal, window: window, directory: directory).click(exposed, in: window)
                try await wait("Clicking the exposed terminal did not give it keyboard focus") { window.firstResponder === view }
                report.append("A deliberate native click outside the desktop Projects drawer returned the keyboard to the exposed terminal.")
            }
            try await controls.press("Close Projects")
            try await controls.press(look)
            _ = try await controls.element("Looks window")
            try await capture("silo-\(name)-looks")
            try await controls.press("Close Looks")
            try await controls.press("Explore agents")
            let catalog = try await frame(of: "Explore Agents window")
            let footer = try await frame(of: "Add Custom Space…")
            guard catalog.insetBy(dx: -2, dy: -2).contains(footer) else { throw failure("The Silo catalogue footer clipped at " + name) }
            try await capture("silo-\(name)-explore")
            try await controls.press("Close Explore Agents")
            report.append("One Silo \(Int(size.width))x\(Int(size.height)), native Space then Project presses in one event-loop turn. Typing filtered results. Projects \(NSStringFromRect(drawer)), all five title plates kept their position and baseline. Looks opened from plate 05. Explore Agents kept its Add Custom Space footer visible.")
        }
        return report
    }

    private func scrollArea(at point: NSPoint) -> NSScrollView? {
        func find(in view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView, let document = scroll.documentView,
               document.bounds.height > scroll.contentView.bounds.height, scroll.convert(scroll.bounds, to: nil).contains(point) { return scroll }
            for child in view.subviews.reversed() { if let found = find(in: child) { return found } }
            return nil
        }
        return window.contentView.flatMap(find)
    }

    private func frame(of name: String) async throws -> NSRect {
        let node = try await controls.element(name)
        guard let rect = (node.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue, !rect.isEmpty else {
            throw failure("Missing native frame for \(name)")
        }
        return window.convertFromScreen(rect)
    }

    private func send(_ characters: String, code: UInt16) throws {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: code) else { throw failure("Cannot create fixture key") }
        if !window.performKeyEquivalent(with: event) { NSApp.sendEvent(event) }
    }

    private func capture(_ name: String) async throws {
        try await ProbeWindowCapture.write(window, in: directory, as: name)
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(400)) }

    private func wait(_ message: String, until ready: () -> Bool) async throws {
        for _ in 0..<50 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(65))
        }
        throw failure(message)
    }

    private func failure(_ message: String) -> TerminalInteractionProbe.Failure { .init(message) }
}
