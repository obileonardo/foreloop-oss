import AppKit
import Carbon.HIToolbox
import ForeloopCore
import GhosttyTerminal

extension TerminalInteractionProbe {
    /// Run with a disposable --probe-dir and a local zsh. No providers or network.
    func checkPaneNavigation(capture: (String) throws -> Void) async throws {
        let space = model.activeSpace
        let controls = ProbeControls(window: window)
        let root = directory.appendingPathComponent("Workspace")
        for name in ["Client", "Server", "Notes", "Review"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        func command(_ line: String, in state: TerminalViewState) throws {
            try require(state.paste(text: line) && state.sendKey(.enter), "Fixture input failed")
        }
        func settle() async throws { try await Task.sleep(for: .milliseconds(340)) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        try await wait(for: "Navigation requires the isolated test window to be key") { window.isKeyWindow }
        window.setFrame(NSRect(x: 40, y: 40, width: 1440, height: 900), display: true)
        model.selectLayout(.workstation)
        model.selectLook(.paperStudio)
        await ProbeControls.exposeNativeHierarchy()
        guard space.id == "shell", space.panes.count == 1, let initial = space.activePane,
              let tab = space.activeTab else { throw Failure("Expected a fresh Shell") }
        for (path, split) in [("Client", nil), ("Server", TerminalSplit.right), ("Notes", TerminalSplit.below)] {
            if let split { model.splitPane(split) }
            guard let state = space.terminalState else { throw Failure("Missing split") }
            try await wait(for: "Split never attached") { state.surface != nil && state.attachedPlatformView?.window === window }
            let folder = root.appendingPathComponent(path).path
            let quoted = "'" + folder.replacingOccurrences(of: "'", with: "'\\''") + "'"
            try command("cd -- \(quoted) && clear && printf 'Ready in \(path)\\n'", in: state)
            try await wait(for: "Missing working folder \(path)") { state.workingDirectory == folder }
            try await settle()
        }
        guard space.panes.count == 3, let lower = space.activePane, let surface = lower.state.surface else {
            throw Failure("Expected three mounted panes")
        }
        let server = space.panes[1]
        try command("printf '%s' \"$$\" > process-before", in: lower.state)
        let notes = root.appendingPathComponent("Notes")
        func read(_ name: String) -> String? {
            try? String(contentsOf: notes.appendingPathComponent(name), encoding: .utf8)
        }
        try await wait(for: "Missing process fixture") { read("process-before") != nil }
        try require(lower.state.paste(text: "printf '%s' \"$$\" > process-after"), "Missing unsent draft")
        try command("sleep 0.5 && cd ../Review && clear && printf 'Review ready\\n'", in: server.state)
        model.newTab()
        guard let other = space.activeTab, other.id != tab.id else { throw Failure("Missing second tab") }
        try await wait(for: "Background change did not reach the pane title") {
            space.folderLabel(for: server.id, among: [initial.id, server.id, lower.id]) == "Review"
        }
        model.hoverTab(tab.id, in: space, inside: true)
        try await wait(for: "Tab preview did not open") { model.tabPreview?.tab == tab.id }
        try await settle()
        try capture("live-folders")
        try await controls.press("Pane 2, Review, Open")
        try await wait(for: "Preview did not jump to the selected live pane") {
            space.activeTabID == tab.id && space.activePane?.id == server.id && model.tabPreview == nil &&
                window.firstResponder === server.state.attachedPlatformView
        }
        model.previewTab(tab.id, in: space, keyboard: true)
        try await settle()
        try await sendShortcut("\u{1b}", keyCode: kVK_Escape, modifiers: [])
        try await wait(for: "Escape left the keyboard preview open") { model.tabPreview == nil }
        try await wait(for: "Escape failed to return focus to the selected terminal. Key \(window.isKeyWindow), selection \(space.activePane?.id == server.id), responder \(String(describing: window.firstResponder.map { type(of: $0) }))") {
            model.tabPreview == nil && window.firstResponder === server.state.attachedPlatformView
        }

        model.previewTab(tab.id, in: space, keyboard: true)
        try await settle()
        try await sendShortcut("\u{f701}", keyCode: kVK_DownArrow, modifiers: [.function, .numericPad])
        try require(model.tabPreview?.highlighted == lower.id, "Down Arrow did not move the preview highlight")
        try await sendShortcut("\r", keyCode: kVK_Return, modifiers: [])
        try await wait(for: "Arrow and Return did not select the third pane") {
            model.tabPreview == nil && space.activePane?.id == lower.id &&
                window.firstResponder === lower.state.attachedPlatformView
        }
        model.focusPane(server.id)
        try await settle()
        guard let original = space.activeTab?.layout else { throw Failure("Lost split") }
        let size = space.terminalBounds.size
        let current = original.frames(in: size)
        for placement in PanePlacement.allCases {
            guard let moved = original.moving(lower.id, to: initial.id, placement: placement),
                  let proposal = space.paneDrop(lower.id, to: initial.id, placement: placement),
                  let frame = moved.frames(in: size)[lower.id], let adjacent = moved.frames(in: size)[initial.id] else {
                throw Failure("Missing valid placement")
            }
            try require(Set(moved.paneIDs) == Set(original.paneIDs) && moved.paneIDs.count == 3 &&
                        proposal.frame == frame, "A move duplicated a pane or missed the preview")
            let valid: Bool = switch placement {
            case .left: frame.maxX < adjacent.minX
            case .right: frame.minX > adjacent.maxX
            case .above: frame.maxY < adjacent.minY
            case .below: frame.minY > adjacent.maxY
            case .swap: frame == current[initial.id] && adjacent == current[lower.id]
            }
            try require(valid, "Wrong orientation for \(placement)")
        }
        let oldBounds = space.terminalBounds
        space.terminalBounds = CGRect(x: 0, y: 0, width: 250, height: 170)
        let tooSmall = space.paneDrop(lower.id, to: initial.id, placement: .right)
        space.terminalBounds = oldBounds
        try require(tooSmall == nil, "An undersized split was offered")
        try require(original.moving(lower.id, to: other.selectedPaneID, placement: .left) == nil &&
                    original.moving(lower.id, to: lower.id, placement: .swap) == nil, "Accepted an invalid move")
        try await dragPane(lower.id, to: initial.id, cancel: true, capture: capture)
        try require(space.activeTab?.layout.frames(in: size) == current, "Escape changed the layout")
        try await dragPane(lower.id, to: initial.id, cancel: false, capture: capture)
        try await wait(for: "Wrong selection or focus after dropping") {
            space.activePane?.id == lower.id && lower.state.surface === surface && window.firstResponder === lower.state.attachedPlatformView
        }
        guard let grid = space.activeTab?.layout else { throw Failure("Missing new grid") }
        let expected = grid.frames(in: size)
        try require(grid.paneIDs == [initial.id, lower.id, server.id], "The drag did not change the tree")
        model.setRestoreShellWorkspace(true)
        let mode = model.terminalSettings.workspaceMode
        for layout in [WorkspaceLayout.workstation, .silo, .severance, .roadster] {
            model.selectLayout(layout)
            for (compact, preset) in [(false, LookPreset.paperStudio), (false, .midnightGlass), (true, .midnightGlass)] {
                model.selectLook(preset)
                let dimensions = compact ? NSSize(width: 1024, height: 680) : NSSize(width: 1440, height: 900)
                window.setFrame(NSRect(origin: window.frame.origin, size: dimensions), display: true)
                try await settle()
                let name = "\(layout.rawValue)-\(compact ? "compact" : preset.rawValue)"
                model.previewTab(tab.id, in: space, keyboard: false)
                try await settle()
                _ = try await controls.element("Pane 2, Notes, Open")
                try capture("\(name)-preview")
                model.dismissTabPreview()
                try await controls.press("Float Pane")
                try await settle()
                try require(space.floatingPane?.id == lower.id && space.zoomedPaneID == nil &&
                            space.paneDrop(lower.id, to: initial.id, placement: .left) == nil,
                            "Float did not protect the split in \(name)")
                try capture("\(name)-floating")
                if layout == .workstation && preset == .paperStudio {
                    try await dragFloatingPane()
                    let frame = window.frame
                    window.setFrame(NSRect(origin: frame.origin, size: NSSize(width: 1024, height: 680)), display: true)
                    try await settle()
                    guard let floated = space.floatingPane, let view = lower.state.attachedPlatformView else {
                        throw Failure("Lost the floating surface on resize")
                    }
                    let panel = floated.frame(in: space.terminalBounds.size)
                    try require(CGRect(origin: .zero, size: space.terminalBounds.size).contains(panel) &&
                                abs(view.bounds.width - panel.width) < 2 &&
                                abs(view.bounds.height + FloatingPane.header - panel.height) < 2,
                                "Resized terminal escaped the workspace")
                    try capture("floating-dragged")
                    window.setFrame(frame, display: true)
                    try await settle()
                    model.focusPane(initial.id)
                    try await wait(for: "The terminal underneath could not take focus") {
                        window.firstResponder === initial.state.attachedPlatformView && space.floatingPane?.id == lower.id
                    }
                }
                model.saveWorkspaceSnapshot()
                try require(model.shellWorkspaceURL.flatMap(ShellWorkspaceSnapshot.read)?
                    .tabs.first(where: { $0.id == tab.id })?.layout.frames(in: size) == expected,
                    "Floating changed the saved split")
                try await controls.press(compact ? "Dock" : "Dock Pane")
                try require(space.floatingPane == nil, "Dock did not dismiss the panel in \(name)")
                try require(lower.state.surface === surface, "Float replaced the live terminal in \(name)")
                try require(space.activeTab?.layout.frames(in: size) == expected, "Dock changed the split in \(name)")
                try await wait(for: "Dock did not refocus the original pane in \(name)") {
                    space.activePane?.id == lower.id && window.firstResponder === lower.state.attachedPlatformView
                }
                try await controls.press("Zoom Pane")
                try await wait(for: "Zoom left other panes visible in \(name)") {
                    space.panes.filter { $0.state.isSurfaceVisible }.map(\.id) == [lower.id]
                }
                try await settle()
                try capture("\(name)-zoom")
                model.saveWorkspaceSnapshot()
                guard let saved = model.shellWorkspaceURL.flatMap(ShellWorkspaceSnapshot.read),
                      saved.tabs.first(where: { $0.id == tab.id })?.layout.frames(in: size) == expected else {
                    throw Failure("Zoom changed the saved split")
                }
                try await controls.press("Restore Panes")
                try await wait(for: "Restore lost a terminal in \(name)") {
                    space.panes.filter { $0.state.isSurfaceVisible }.count == 3 &&
                        window.firstResponder === lower.state.attachedPlatformView
                }
                try require(space.activeTab?.layout.frames(in: size) == expected && space.activePane?.id == lower.id &&
                            model.terminalSettings.workspaceMode == mode && lower.state.surface === surface,
                            "Restore changed mode, layout, selection or surface")
            }
        }
        // Put the earliest mounted terminal above later siblings. Test AppKit's
        // actual hit target independently of SwiftUI's painted stacking order.
        model.focusPane(initial.id)
        model.togglePaneFloat()
        try await settle()
        model.focusPane(server.id)
        try await settle()
        guard let view = initial.state.attachedPlatformView, let content = window.contentView else {
            throw Failure("Missing view for floating hit test")
        }
        let center = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: content.superview)
        guard let hit = content.hitTest(center), hit === view || hit.isDescendant(of: view) else {
            throw Failure("A terminal underneath intercepted the floating pane")
        }
        model.togglePaneFloat()
        model.focusPane(lower.id)
        model.togglePaneFloat()
        model.selectTab(other.id)
        try require(space.floatingPane == nil, "A floating pane leaked into another tab")
        model.selectTab(tab.id)
        try await wait(for: "Returning to a tab lost its shell") {
            window.firstResponder === lower.state.attachedPlatformView && lower.state.surface === surface
        }
        try require(read("process-after") == nil, "The draft ran without approval")
        try require(lower.state.sendKey(.enter), "Could not submit the preserved draft")
        try await wait(for: "The draft or original process did not survive") { read("process-after") == read("process-before") }
        try command("printf 'Navigation verified\\n'", in: lower.state)
        try "Live directories, preview jump, Escape, four placements, swap, cancelled and completed drags, a floating drag, resize and native hit test, twelve float and zoom round trips and saved split trees, original Shell PID and unsent draft verified.\n"
            .write(to: directory.appendingPathComponent("pane-navigation.txt"), atomically: true, encoding: .utf8)
    }

    private func dragPane(_ id: UUID, to target: UUID, cancel: Bool, capture: (String) throws -> Void) async throws {
        let space = model.activeSpace
        guard let button = space.paneButtons[id], let height = window.contentView?.bounds.height,
              let destination = space.activeTab?.layout.frames(in: space.terminalBounds.size)[target] else {
            throw Failure("Drag coordinates unavailable")
        }
        let start = CGPoint(x: button.midX, y: height - button.midY)
        let end = CGPoint(x: space.terminalBounds.minX + destination.maxX - 12,
                          y: height - space.terminalBounds.minY - destination.midY)
        try await drag(from: start, to: end) {
            try await wait(for: "Native drag missed its destination") { space.paneDropPreview?.placement == .right }
            if cancel {
                try await sendShortcut("\u{1b}", keyCode: kVK_Escape, modifiers: [])
                try require(space.paneDropPreview == nil, "Escape retained a drop target")
            } else {
                try await Task.sleep(for: .milliseconds(160))
                try capture("move-right")
            }
        }
    }

    private func dragFloatingPane() async throws {
        let space = model.activeSpace
        let bounds = space.terminalBounds
        guard let panel = space.floatingPane?.frame(in: bounds.size), let height = window.contentView?.bounds.height else {
            throw Failure("Missing floating pane")
        }
        let start = CGPoint(x: bounds.minX + panel.midX, y: height - bounds.minY - panel.minY - FloatingPane.header / 2)
        try await drag(from: start, to: CGPoint(x: start.x - 170, y: start.y - 100)) {
            try await wait(for: "Dragging the title did not move the terminal") {
                guard let after = space.floatingPane?.frame(in: bounds.size) else { return false }
                return after.minX < panel.minX - 120 && after.minY > panel.minY + 70
            }
        }
    }

    private func drag(from start: CGPoint, to end: CGPoint, check: () async throws -> Void) async throws {
        func send(_ type: NSEvent.EventType, _ p: CGPoint) throws {
            guard let event = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [],
                                                  timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                  clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) else {
                throw Failure("Cannot make a pane drag event")
            }
            window.sendEvent(event)
        }
        try send(.leftMouseDown, start)
        defer { try? send(.leftMouseUp, end) }
        for fraction: CGFloat in [0.1, 0.25, 0.5, 0.75, 1] {
            try await Task.sleep(for: .milliseconds(45))
            try send(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction))
        }
        try await check()
    }
}
