import AppKit
import Carbon.HIToolbox
import ForeloopCore
import GhosttyTerminal

/// Both panes run local zsh fixtures. The foreground pass also dispatches AppKit keyboard and pointer input.
@MainActor
struct SplitSpacesProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL
    let shell: TerminalViewState
    private typealias Failure = TerminalInteractionProbe.Failure

    private var check: TerminalInteractionProbe { .init(model: model, shell: shell, window: window, directory: directory) }
    private var foreground: Bool { !ProcessInfo.processInfo.arguments.contains("--probe-background") }

    func run(capture: (String) throws -> Void) async throws {
        if foreground { try await focusTestWindow() }
        let base = directory.appendingPathComponent("fixture-\(UUID())", isDirectory: true)
        let directories = ["shell": base.appendingPathComponent("shell-project", isDirectory: true),
                           "codex": base.appendingPathComponent("review", isDirectory: true)]
        for folder in directories.values { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        guard let leftDir = directories["shell"], let rightDir = directories["codex"],
              let slot = model.spaces.firstIndex(where: { $0.id == "codex" }) else { throw Failure("Missing fixture Space") }
        model.closeSpacePair()
        model.selectLayout(.workstation)
        model.selectLook(.paperStudio)
        model.showSidebar = true
        model.showInlineMeters = true
        model.showThemeInspector = false
        model.spaces[slot] = SpaceRuntime(definition: model.spaces[slot].definition, resolution: CLIResolution(binaryPath: "/bin/zsh"))
        model.startSpace(id: "codex", overrideArguments: ["-f"], workingDirectory: rightDir.path)
        model.selectSpace(id: "codex")
        try await check.wait(for: "Second fixture terminal never started") { model.activeSpace.terminalState?.surfaceSize != nil }
        guard let right = model.activeSpace.terminalState else { throw Failure("Lost Codex fixture") }
        let beforeLeft = try await seed(shell, id: "shell", folder: leftDir)
        let beforeRight = try await seed(right, id: "codex", folder: rightDir)
        try check.require(beforeLeft != beforeRight, "Two Spaces reported the same PID")
        model.selectSpace(id: "shell")
        if foreground {
            try await focusTestWindow()
            try await check.sendShortcut("2", keyCode: kVK_ANSI_2, modifiers: [.control, .command])
        } else { model.chooseSpaceBeside() }
        try check.require(model.workspaceSheet == .spacePairPicker, "Open Space Beside did not show the partner picker")
        if foreground {
            try await waitForPicker()
            try await check.sendShortcut("\r", keyCode: kVK_Return, modifiers: [])
        } else { model.showSpaceBeside("codex") }
        try await check.wait(for: "Partner picker did not open Shell and Codex") {
            model.spacePair?.left == "shell" && model.spacePair?.right == "codex" && model.activeSpaceID == "shell"
        }
        try check.require(model.spacePair?.leftFraction == 0.6, "The pair did not start at 60 percent")
        guard let shellSpace = model.spaces.first(where: { $0.id == "shell" }), let other = model.spaces.first(where: { $0.id == "gemini" }) else {
            throw Failure("Missing attention fixtures")
        }
        model.raiseAttention(.approval, in: shellSpace)
        model.raiseAttention(.question, in: model.spaces[slot])
        model.raiseAttention(.question, in: other)
        try check.require(shellSpace.attention == nil && model.spaces[slot].attention == nil && other.attention == .question,
                          "Attention marks did not distinguish the two visible Spaces")
        other.attention = nil

        var readings: [String] = []
        for layout in [WorkspaceLayout.workstation, .silo, .severance, .roadster] {
            model.selectLayout(layout)
            model.selectLook(layout == .severance ? .midnightGlass : .paperStudio)
            for size in [NSSize(width: 1440, height: 900), WorkspaceView.minimumWindowSize] {
                window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
                try await settle(left: shell, right: right, fraction: 0.60)
                let a = try terminalView(shell), b = try terminalView(right)
                let l = a.convert(a.bounds, to: nil), r = b.convert(b.bounds, to: nil)
                try check.require(window.frame.size == size && l.maxX <= r.minX + 1 && l.height > 150 &&
                                  shell.isSurfaceVisible && right.isSurfaceVisible, "Pair geometry failed in \(layout.name)")
                try check.require(dropTargets() == ["codex", "shell"], "Expected both terminal drop registrations in \(layout.name)")
                try check.require(hit(in: a) === a, "Shell failed its native hit test in \(layout.name) at \(size): \(hitDetails(a))")
                try check.require(hit(in: b) === b, "Codex failed its native hit test in \(layout.name) at \(size): \(hitDetails(b))")
                guard let g = shell.surfaceSize, let h = right.surfaceSize else { throw Failure("Missing terminal grid") }
                readings.append("\(layout.name) \(Int(size.width)) × \(Int(size.height)): Shell \(g.columns) × \(g.rows), Codex \(h.columns) × \(h.rows).")
                if foreground && layout == .workstation && size.width == 1440 {
                    try await verifyDividerDrag(left: shell, right: right)
                }
                if layout == .severance && size == WorkspaceView.minimumWindowSize {
                    try await verifyProgramOverPair(left: shell, right: right, capture: capture)
                }
                model.resizeSpacePair(to: 0.35)
                try await settle(left: shell, right: right, fraction: 0.35)
                model.resizeSpacePair(to: 0.65)
                try await settle(left: shell, right: right, fraction: 0.65)
                model.resizeSpacePair(to: 0.60)
                try await settle(left: shell, right: right, fraction: 0.60)
            }
        }

        try await verifyNestedTerminals(partner: right)
        try await verifyDrop(on: right, folder: rightDir, payload: "right")
        try await verifyDrop(on: shell, folder: leftDir, payload: "left")
        if foreground {
            try await verifyKeyboardFocus(right, folder: rightDir, id: "codex")
            try await verifyKeyboardFocus(shell, folder: leftDir, id: "shell")
        }
        model.selectSpace(id: "codex")
        guard model.spacePair?.focused == "codex", model.spacePair?.leftFraction == 0.60 else { throw Failure("Focus moved the divider") }
        model.swapSpaceSides()
        try await settle(left: right, right: shell, fraction: 0.60)
        try check.require(model.activeSpaceID == "codex", "Swapping moved focus to a different Space")
        let saved = try TerminalSettings.read(from: directory.appendingPathComponent("Terminal.json"))
        try check.require(saved.spacePair == model.spacePair, "Saved pair lost its order, focus or divider")
        model.selectSpace(id: "gemini")
        try check.require(model.spacePair?.left == "gemini" && model.spacePair?.right == "shell" && !right.isSurfaceVisible,
                          "Opening a third Space did not replace the focused half")
        model.selectSpace(id: "codex")
        if foreground {
            guard let exit = axElement("Exit split", role: "AXButton"), exit.responds(to: NSSelectorFromString("accessibilityPerformPress"))
            else { throw Failure("Missing native Exit split action") }
            _ = ax(exit, "accessibilityPerformPress")
        } else { model.closeSpacePair() }
        try await check.wait(for: "Exit split did not keep the focused terminal and release the other drop target") {
            model.activeSpaceID == "codex" && right.isSurfaceVisible && !shell.isSurfaceVisible && dropTargets() == ["codex"]
        }
        let afterRight = try await receipt(right, folder: rightDir, name: "after")
        model.selectSpace(id: "shell")
        let afterLeft = try await receipt(shell, folder: leftDir, name: "after")
        try check.require(afterLeft == beforeLeft && afterRight == beforeRight, "A shell PID or working directory changed")
        for id in ["shell", "codex"] {
            model.selectSpace(id: id)
            model.openFind()
            model.find?.query = "old-scrollback-\(id)"
            try await check.wait(for: "Native Find did not find \(id)’s original offscreen marker") { (model.find?.total ?? 0) > 0 }
            model.closeFind()
        }
        model.selectSpace(id: "shell")
        model.showSpaceBeside("codex")
        try await captureMatrix(left: shell, right: right, folders: [leftDir, rightDir], capture: capture)
        try await verifyInactivePartner(right: right, capture: capture)
        if foreground {
            try await focusTestWindow()
            try await check.sendShortcut("2", keyCode: kVK_ANSI_2, modifiers: [.control, .command])
            try await waitForPicker()
            try await check.sendShortcut("\u{f701}", keyCode: kVK_DownArrow, modifiers: [])
            try await check.sendShortcut("\r", keyCode: kVK_Return, modifiers: [])
            do {
                try await check.wait(for: "The partner picker's Down Arrow and Return did not choose its second row") {
                    model.spacePair?.right == "antigravity"
                }
            } catch {
                try capture("picker-keyboard-failure")
                let state = "key \(window.isKeyWindow), sheet \(String(describing: model.workspaceSheet)), focused \(model.activeSpaceID)"
                throw Failure("Down Arrow then Return did not choose the second row (\(state))")
            }
            model.showSpaceBeside("codex")
        }
        model.swapSpaceSides()
        model.resizeSpacePair(to: 0.55)
        try check.require(model.spacePair?.left == "codex" && model.spacePair?.leftFraction == 0.55,
                          "Could not prepare a saved pair to reopen in a fresh process")
        let report = readings.joined(separator: "\n") + """
        \nBoth real zsh fixtures retained their original PID, working directory and offscreen scrollback through split, focus, swap, replacement and exit.
        Each visible side won its AppKit hit test and accepted its own file drop. Hidden terminals were unregistered.
        Shell retained its own tab, nested split and selected pane while its partner stayed visible.
        Each layout retained two independently sized native grids at desktop and minimum. The 35/60/65 percent layouts, saved order, attention and collapse passed.
        Opening and closing the Severance palette suspended both drop targets and retained both original surfaces and divider.\n        Both accessible terminal text areas exposed their own current screen. The missing and idle provider controls fit inside the narrower compact pane.
        \(foreground ? "AppKit dispatched Control-Command-2, Down Arrow and Return. The native slider increment, divider drag, Exit split accessibility action, terminal clicks and typed input passed." : "Background pass used the model for picker and focus. Keyboard and mouse dispatch require the foreground pass.")
        No provider was invoked.\n
        """
        try report.write(to: directory.appendingPathComponent("split-spaces-report.txt"), atomically: true, encoding: .utf8)
    }

    private func verifyProgramOverPair(left: TerminalViewState, right: TerminalViewState,
                                       capture: (String) throws -> Void) async throws {
        let pair = model.spacePair
        let leftSurface = left.surface
        let rightSurface = right.surface
        model.openCommandPalette()
        try await check.wait(for: "The Severance palette did not take input from both Spaces") {
            window.openModal != nil && dropTargets().isEmpty
        }
        try capture("severance-split-palette")
        model.workspaceSheet = nil
        try await check.wait(for: "Closing the Severance program did not restore both drop targets") {
            window.openModal == nil && dropTargets() == ["codex", "shell"]
        }
        try check.require(model.spacePair == pair && leftSurface === left.surface && rightSurface === right.surface,
                          "Opening the Severance program replaced a paired terminal or moved its divider")
    }

    private func waitForPicker() async throws {
        try await check.wait(for: "The partner picker did not render in the key window") {
            window.isKeyWindow && (ModalRegistry.frame(in: window)?.width ?? 0) > 100
        }
    }

    private func focusTestWindow() async throws {
        if !window.isKeyWindow || !NSApp.isActive {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
        try await check.wait(for: "Could not acquire the isolated test window before dispatching input") {
            window.isKeyWindow && NSApp.isActive
        }
    }

    private func verifyInactivePartner(right: TerminalViewState, capture: (String) throws -> Void) async throws {
        model.selectLayout(.workstation)
        model.resizeSpacePair(to: 0.65)
        try await settle(left: shell, right: right, fraction: 0.65)
        let view = try terminalView(right)
        let target = window.convertToScreen(view.convert(view.bounds, to: nil)).insetBy(dx: -1, dy: -1)
        guard let index = model.spaces.firstIndex(where: { $0.id == "gemini" }) else { throw Failure("Missing Gemini Space") }
        let definition = model.spaces[index].definition
        // The real missing card rechecks its binary when it appears, even on a Mac that already has Gemini installed.
        let unavailable = SpaceDefinition(id: definition.id, slot: definition.slot, name: definition.name,
            shortLabel: definition.shortLabel, binaryCandidates: [directory.appendingPathComponent("unavailable/gemini").path],
            usageHint: definition.usageHint, installHint: definition.installHint, summary: definition.summary, cliName: definition.cliName)
        model.selectSpace(id: "codex")
        model.spaces[index] = SpaceRuntime(definition: unavailable, resolution: .init(binaryPath: nil))
        model.selectSpace(id: "gemini")
        try await Task.sleep(for: .milliseconds(250))
        await ProbeControls.exposeNativeHierarchy()
        try capture("compact-missing-partner")
        var labels = ["Open the \(definition.cliName) install guide", "Remove \(definition.name) from the bar"]
        if model.installPlan(for: "gemini") != nil { labels.append("Install \(definition.cliName)") }
        for label in labels {
            guard let action = axElement(label, role: "AXButton"), let rect = ax(action, "accessibilityFrame") as? NSValue
            else { throw Failure("Missing accessible compact action: \(label)") }
            try check.require(!rect.rectValue.isEmpty && target.contains(rect.rectValue),
                              "Compact action \(label) at \(rect.rectValue) overflows the side \(target)")
        }
        model.spaces[index] = SpaceRuntime(definition: definition, resolution: .init(binaryPath: "/bin/zsh"))
        try await Task.sleep(for: .milliseconds(200))
        await ProbeControls.exposeNativeHierarchy()
        guard let start = axElement("Start \(definition.name)", role: "AXButton"), let frame = ax(start, "accessibilityFrame") as? NSValue,
              !frame.rectValue.isEmpty && target.contains(frame.rectValue) else { throw Failure("The idle partner's Start action was clipped") }
        try capture("compact-idle-partner")
        model.selectSpace(id: "codex")
        model.selectSpace(id: "shell")
    }

    private func axElement(_ label: String, role: String) -> NSObject? {
        func search(_ node: NSObject, depth: Int) -> NSObject? {
            guard depth < 80 else { return nil }
            let names = ["accessibilityLabel", "accessibilityTitle"].compactMap { attribute in
                let value = ax(node, attribute)
                return value as? String ?? (value as? NSAttributedString)?.string
            }
            if names.contains(label), ax(node, "accessibilityRole") as? String == role { return node }
            for child in ax(node, "accessibilityChildren") as? [NSObject] ?? [] {
                if let match = search(child, depth: depth + 1) { return match }
            }
            return nil
        }
        return window.contentView.flatMap { search($0, depth: 0) }
    }

    private func ax(_ node: NSObject, _ attribute: String) -> Any? {
        node.responds(to: NSSelectorFromString(attribute)) ? node.value(forKey: attribute) : nil
    }

    private func verifyNestedTerminals(partner: TerminalViewState) async throws {
        let space = model.activeSpace
        guard space.id == "shell", let original = space.activeTabID else { throw Failure("Missing original shell tab") }
        model.splitPane(.below)
        guard let lower = space.terminalState, lower !== shell else { throw Failure("Nested shell split did not open") }
        try await check.wait(for: "Nested shell split hid a terminal") { lower.surface != nil && shell.isSurfaceVisible && partner.isSurfaceVisible }
        model.newTab()
        guard let tab = space.terminalState, tab !== lower else { throw Failure("A paired Space could not open its own tab") }
        try await check.wait(for: "Switching tabs affected the partner") { tab.surface != nil && !lower.isSurfaceVisible && !shell.isSurfaceVisible && partner.isSurfaceVisible }
        model.selectSpace(id: "codex")
        model.selectSpace(id: "shell")
        try check.require(space.terminalState === tab, "Changing Space focus lost its selected tab")
        model.selectTab(original)
        try await check.wait(for: "The nested split lost its selected pane or its partner") {
            space.terminalState === lower && shell.isSurfaceVisible && lower.isSurfaceVisible && !tab.isSurfaceVisible && partner.isSurfaceVisible
        }
        try command("exit", in: tab)
        try command("exit", in: lower)
        try await check.wait(for: "Exiting the fixture shells altered the original pair") {
            space.tabs.count == 1 && space.terminalState === shell && partner.isSurfaceVisible
        }
    }

    private func verifyDividerDrag(left: TerminalViewState, right: TerminalViewState) async throws {
        try await focusTestWindow()
        guard let slider = axElement("Left Space width", role: "AXSlider"),
              slider.responds(to: NSSelectorFromString("accessibilityPerformIncrement")) else {
            throw Failure("The native accessibility tree lacked an adjustable Left Space width slider")
        }
        _ = ax(slider, "accessibilityPerformIncrement")
        try await settle(left: left, right: right, fraction: 0.65)
        model.resizeSpacePair(to: 0.60)
        try await settle(left: left, right: right, fraction: 0.60)
        let a = try terminalView(left), b = try terminalView(right)
        let l = a.convert(a.bounds, to: nil), r = b.convert(b.bounds, to: nil)
        let start = NSPoint(x: (l.maxX + r.minX) / 2, y: l.midY)
        let travel = (l.width + r.width) * 0.10
        let end = NSPoint(x: start.x - travel, y: start.y)
        try await check.wait(for: "Native divider gesture requires the key window") { window.isKeyWindow && NSApp.isActive }
        var events: [(NSEvent.EventType, NSPoint)] = [(.leftMouseDown, start)]
        for step in 1...8 {
            events.append((.leftMouseDragged, NSPoint(x: start.x - travel * CGFloat(step) / 8, y: start.y)))
        }
        events.append((.leftMouseUp, end))
        for (sequence, item) in events.enumerated() {
            let (type, point) = item
            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: sequence, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) else { throw Failure("Could not create divider drag") }
            window.sendEvent(event)
            try await Task.sleep(for: .milliseconds(35))
        }
        try await check.wait(for: "Dragging the native divider did not persist 50 percent; recorded \(model.spacePair?.leftFraction ?? 0), key \(window.isKeyWindow)") {
            abs((model.spacePair?.leftFraction ?? 0) - 0.50) < 0.012
        }
        model.resizeSpacePair(to: 0.60)
        try await settle(left: left, right: right, fraction: 0.60)
    }

    /// Continuity has already been checked, so each screenshot can start with an empty scrollback at its final grid size.
    private func captureMatrix(left: TerminalViewState, right: TerminalViewState, folders: [URL],
                               capture: (String) throws -> Void) async throws {
        for (index, term) in [left, right].enumerated() {
            let script = folders[index].appendingPathComponent("scene")
            try command("cd -- " + quote(FileManager.default.currentDirectoryPath) + "; scene() { printf '\\033[3J'; . " + quote(script.path) + "; }", in: term)
        }
        for layout in [WorkspaceLayout.workstation, .silo, .severance, .roadster] {
            model.selectLayout(layout)
            model.selectLook(layout == .severance ? .midnightGlass : .paperStudio)
            for size in [NSSize(width: 1440, height: 900), WorkspaceView.minimumWindowSize] {
                window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
                try await settle(left: left, right: right, fraction: 0.60)
                try command("scene", in: left)
                try command("scene", in: right)
                try await Task.sleep(for: .milliseconds(300))
                for (terminal, label, text) in [(left, "Shell terminal", "git status"), (right, "Codex terminal", "Review the focused")] {
                    let view = try terminalView(terminal)
                    try check.require(view.accessibilityRole() == .textArea && view.accessibilityLabel() == label &&
                        (view.accessibilityValue() as? String)?.contains(text) == true,
                        "The \(label) accessibility value lost its own screen text in \(layout.name)")
                }
                try capture("pair-\(layout.rawValue)-\(Int(size.width))")
            }
        }
    }

    static func verifyRestored(model: PilotModel, directory: URL) throws {
        guard let pair = model.spacePair, pair.left == "codex", pair.right == "shell", pair.focused == "shell",
              pair.leftFraction == 0.55, model.activeSpaceID == "shell", model.activeSpace.terminalState != nil,
              let codex = model.spaces.first(where: { $0.id == "codex" }), codex.terminalState == nil else {
            throw Failure("A new process lost the saved pair or started the provider without approval")
        }
        try "A fresh Foreloop process restored Codex on the left, Shell on the right, Shell focused and the divider at 55 percent. Shell started; Codex remained stopped.\n"
            .write(to: directory.appendingPathComponent("split-spaces-restore.txt"), atomically: true, encoding: .utf8)
    }

    private func settle(left: TerminalViewState, right: TerminalViewState, fraction: Double) async throws {
        try await check.wait(for: "Native grids did not settle at \(Int(fraction*100)) percent in \(model.workspaceLayout.name)") {
            guard let a = left.attachedPlatformView, let b = right.attachedPlatformView, a.window === window, b.window === window,
                  let modelPair = model.spacePair else { return false }
            let l = a.convert(a.bounds, to: nil), r = b.convert(b.bounds, to: nil), total = l.width + r.width
            return total > 350 && l.midX < r.midX && abs(modelPair.leftFraction-fraction) < 0.001 &&
                abs(l.width / total-modelPair.displayedFraction(width: total)) < 0.012
        }
        try await Task.sleep(for: .milliseconds(160))
    }

    private func seed(_ term: TerminalViewState, id: String, folder: URL) async throws -> String {
        try command("cd -- \(quote(folder.path)); PROMPT='\(id) % '; RPROMPT=''; printf '%s%s\\n' 'old-scrollback-' '\(id)'; repeat 110 print 'history fixture'", in: term)
        let initial = try await receipt(term, folder: folder, name: "before")
        let lines = id == "shell" ? ["shell % git status --short", " M Sources/WorkspaceView.swift", " M Tests/SpacePairTests.swift"] :
                                    ["Review the focused-pane change.", "Read WorkspaceView.swift", "Read SpacePairTests.swift"]
        let scene = "printf '\\033[2J\\033[H'; printf '%s\\n' " + lines.map(quote).joined(separator: " ") + "\n"
        try scene.write(to: folder.appendingPathComponent("scene"), atomically: true, encoding: .utf8)
        try command(". ./scene", in: term)
        return initial
    }

    private func receipt(_ term: TerminalViewState, folder: URL, name: String) async throws -> String {
        let file = folder.appendingPathComponent(name)
        try command("printf '%s\\n' $$ \"$PWD\" > \(quote(file.path))", in: term)
        try await check.wait(for: "Shell did not write \(name) in \(folder.lastPathComponent)") { (try? String(contentsOf: file, encoding: .utf8).hasSuffix("\n")) == true }
        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
        guard lines.count == 2, let pid = Int(lines[0]), pid > 1,
              URL(fileURLWithPath: String(lines[1])).resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().path
        else { throw Failure("The fixture did not report its intended PID and directory") }
        return "\(pid)"
    }

    private func verifyDrop(on term: TerminalViewState, folder: URL, payload: String) async throws {
        let marker = folder.appendingPathComponent("source \(payload).txt")
        try payload.write(to: marker, atomically: true, encoding: .utf8)
        let a = try terminalView(term)
        guard let recipient = hit(in: a), recipient === a else { throw Failure("No native drop recipient for \(payload)") }
        let drag = ProbeFileDrag(files: [marker])
        defer { drag.release() }
        guard term.paste(text: "/bin/cat "), recipient.draggingEntered(drag) == .copy, recipient.performDragOperation(drag) else {
            throw Failure("Native drop rejected on \(payload)")
        }
        try await Task.sleep(for: .milliseconds(160))
        try command(" > dropped", in: term)
        try await check.wait(for: "Drop reached the wrong shell or path: \(payload)") {
            (try? String(contentsOf: folder.appendingPathComponent("dropped"), encoding: .utf8)) == payload
        }
    }

    private func verifyKeyboardFocus(_ term: TerminalViewState, folder: URL, id: String) async throws {
        try await focusTestWindow()
        let view = try terminalView(term), rect = view.convert(view.bounds, to: nil)
        try check.require(window.isKeyWindow && NSApp.isActive, "Another app took focus before the \(id) click")
        try check.require(hit(in: view) === view, "The \(id) terminal was covered before its click")
        let p = NSPoint(x: rect.midX, y: rect.midY)
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let e = NSEvent.mouseEvent(with: kind, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { throw Failure("Missing click event") }
            window.sendEvent(e)
        }
        do {
            try await check.wait(for: "Click failed to focus \(id)") { model.activeSpaceID == id && window.firstResponder === view }
        } catch {
            let responder = window.firstResponder.map { String(describing: type(of: $0)) } ?? "none"
            throw Failure("Click failed to focus \(id); focused \(model.activeSpaceID), responder \(responder), key \(window.isKeyWindow)")
        }
        guard term.paste(text: "printf '%s' ") else { throw Failure("Could not prepare keyboard input") }
        try await check.sendShortcut("7", keyCode: kVK_ANSI_7, modifiers: [])
        try command(" > keyed", in: term)
        try await check.wait(for: "AppKit key missed the focused \(id) shell") {
            (try? String(contentsOf: folder.appendingPathComponent("keyed"), encoding: .utf8)) == "7"
        }
    }

    private func hit(in view: NSView) -> ForeloopTerminalView? {
        var target = hitView(in: view)
        while let node = target {
            if let terminal = node as? ForeloopTerminalView { return terminal }
            target = node.superview
        }
        return nil
    }

    private func hitView(in view: NSView) -> NSView? {
        guard let content = window.contentView else { return nil }
        // AppKit's hitTest takes coordinates in the receiver's superview, including flipped hosting views.
        let frame = view.convert(view.bounds, to: content.superview)
        return content.hitTest(NSPoint(x: frame.midX, y: frame.midY))
    }

    private func hitDetails(_ view: NSView) -> String {
        let target = hitView(in: view).map { String(describing: type(of: $0)) } ?? "none"
        return "frame \(view.convert(view.bounds, to: nil)), hit \(target)"
    }

    private func dropTargets() -> [String] {
        model.spaces.compactMap { space in
            guard let view = space.terminalState?.attachedPlatformView as? ForeloopTerminalView,
                  !view.registeredDraggedTypes.isEmpty else { return nil }
            return space.id
        }.sorted()
    }

    private func terminalView(_ term: TerminalViewState) throws -> ForeloopTerminalView {
        guard let view = term.attachedPlatformView as? ForeloopTerminalView else { throw Failure("Missing native terminal view") }
        return view
    }

    private func command(_ text: String, in term: TerminalViewState) throws {
        guard term.paste(text: text), term.sendKey(.enter) else { throw Failure("Fixture shell refused its command") }
    }

    private func quote(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}
