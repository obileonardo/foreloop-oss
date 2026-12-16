import AppKit
import Carbon.HIToolbox
import ForeloopCore

/// `--probe-command-palette` (#66): the palette against the menu bar, then opened, named, captured and closed in every
/// layout, Look and window size, and run from the keyboard alone in every layout.
extension TerminalInteractionProbe {
    /// Include the same application event path as a real click, including local monitors.
    private func pickerClick(_ location: NSPoint, in window: NSWindow, drag: Bool = false) throws {
        var types: [NSEvent.EventType] = [.leftMouseDown]
        if drag { types.append(.leftMouseDragged) }
        types.append(.leftMouseUp)
        for type in types {
            guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil,
                                                 eventNumber: 0, clickCount: 1, pressure: 1) else {
                throw Failure("Unable to send picker event")
            }
            NSApp.sendEvent(event)
        }
    }

    func checkLayoutPickers(capture: (String) throws -> Void) async throws {
        let controls = ProbeControls(window: window)
        let layouts = WorkspaceLayout.allCases
        let original = model.activeSpace.terminalState
        model.selectLayout(.workstation)
        await ProbeControls.exposeNativeHierarchy()
        for (index, layout) in layouts.enumerated() {
            let item = "Layout: " + layout.name
            try await Task.sleep(for: .milliseconds(420))
            try require(model.workspaceLayout == layout, "Incorrect layout before " + item)
            try await controls.press(item)
            try await controls.checkLayoutList()
            try await sendShortcut("\u{1B}", keyCode: kVK_Escape, modifiers: [])
            try await wait(for: "Escape did not close and refocus " + item) {
                !model.showLayoutPopover && model.siloPopover == nil && terminalHasFocusAgain
            }
            try await controls.press(item)
            try await controls.checkLayoutList()
            // The header and the gutter beside the first row are inside the list.
            let row = window.convertFromScreen(try await controls.visibleFrame("layout.option.workstation"))
            try pickerClick(NSPoint(x: row.midX, y: row.maxY + 14), in: window)
            try pickerClick(NSPoint(x: row.minX - 3, y: row.midY), in: window)
            let outside = NSPoint(x: window.frame.width - 110, y: 125)
            try pickerClick(outside, in: window, drag: true)
            try require(model.showLayoutPopover || model.siloPopover != nil, "Inside click or drag dismissed " + item)
            try pickerClick(outside, in: window)
            try await wait(for: "Outside click did not dismiss " + item) {
                !model.showLayoutPopover && model.siloPopover == nil
            }
            try await wait(for: "Terminal did not regain focus after " + item) { terminalHasFocusAgain }
            try await controls.press(item)
            try await controls.checkLayoutList()
            try await sendShortcut(String(UnicodeScalar(NSDownArrowFunctionKey)!), keyCode: kVK_DownArrow,
                                   modifiers: [.numericPad, .function])
            try capture("focus-" + layout.rawValue)
            try await sendShortcut("\r", keyCode: kVK_Return, modifiers: [])
            try await wait(for: "Down and Return did not switch and refocus " + item) {
                model.workspaceLayout == layouts[(index + 1) % layouts.count] && terminalHasFocusAgain
            }
            try require(model.activeSpace.terminalState === original, "Layout replaced the terminal")
        }
        try "Four pickers. Escape, header and gutter, drag, outside click, Down and Return, last option wraps, terminal focus and identity preserved.\n"
            .write(to: directory.appendingPathComponent("layout-picker-report.txt"), atomically: true, encoding: .utf8)
    }

    func checkCommandPalette(capture: (NSWindow, String) throws -> Void) async throws {
        let startLayout = model.workspaceLayout
        let startLook = model.look.preset
        let startFrame = window.frame
        if model.activeSpaceID != SpaceBar.permanentID {
            model.selectSpace(id: SpaceBar.permanentID)
            try await Task.sleep(for: .milliseconds(400))
        }
        var report = try paletteMatchesTheMenuBar()

        // Open with Command-K, capture with nothing typed and while searching, close with Escape.
        for size in ["desktop", "minimum"] {
            if size == "minimum" { window.setContentSize(WorkspaceView.minimumWindowSize) }
            for preset in LookPreset.allCases {
                model.selectLook(preset)
                for layout in WorkspaceLayout.allCases {
                    model.selectLayout(layout)
                    try await Task.sleep(for: .milliseconds(300))
                    let name = "palette-\(layout.rawValue)-\(preset.rawValue)-\(size)"
                    let editor = try await openPalette(in: name)
                    try await Task.sleep(for: .milliseconds(250))
                    try capture(window, name)
                    if preset == .midnightGlass && size == "desktop" {
                        // SwiftUI builds no accessibility tree for an app in the background (--probe-background).
                        report.append(NSApp.isActive ? try paletteRowsAreNamed(in: name)
                                      : "\(name) | names not read: the app ran in the background, where SwiftUI builds no accessibility tree")
                    }
                    editor.insertText("split", replacementRange: NSRange(location: NSNotFound, length: 0))
                    try await Task.sleep(for: .milliseconds(250))
                    try capture(window, name + "-search")
                    try await closePalette(in: name)
                    let before = (model.activeSpaceID, model.showSidebar, model.showInlineMeters)
                    _ = try await openPalette(in: name)
                    try await Task.sleep(for: .milliseconds(200))
                    guard let panel = ModalRegistry.frame(in: window), !panel.isEmpty else {
                        throw Failure("No palette bounds in " + name)
                    }
                    try pickerClick(NSPoint(x: panel.minX + 6, y: panel.midY), in: window)
                    try await Task.sleep(for: .milliseconds(100))
                    try require(model.workspaceSheet == .commandPalette, "Inside edge dismissed " + name)
                    let points = [NSPoint(x: panel.minX - 8, y: panel.midY),
                                  NSPoint(x: panel.maxX + 8, y: panel.midY),
                                  NSPoint(x: panel.midX, y: panel.minY - 8)]
                    let point = points[(LookPreset.allCases.firstIndex(of: preset) ?? 0) % points.count]
                    try pickerClick(point, in: window, drag: true)
                    try require(model.workspaceSheet == .commandPalette, "A drag dismissed " + name)
                    let hit = window.contentView?.superview?.hitTest(point).map { String(describing: type(of: $0)) } ?? "none"
                    try pickerClick(point, in: window)
                    do {
                        try await wait(for: "Outside click failed in " + name) { terminalHasFocusAgain }
                    } catch {
                        let responder = window.firstResponder.map { String(describing: type(of: $0)) } ?? "none"
                        throw Failure("Dismiss \(name) at \(point) around \(panel) hit=\(hit) now=\(String(describing: ModalRegistry.frame(in: window))) sheet=\(model.workspaceSheet != nil) key=\(window.isKeyWindow) responder=\(responder)")
                    }
                    try require((model.activeSpaceID, model.showSidebar, model.showInlineMeters) == before,
                                "Click activated a covered control in " + name)
                    report.append(name + " | inside edge retained, outside click dismissed and restored focus")
                }
            }
        }
        window.setFrame(startFrame, display: true)
        model.selectLook(.midnightGlass)
        report.append("Opened by Command-K with the search focused, captured, and closed by Escape with the terminal "
                      + "focused again: 4 layouts x 3 Looks x 1440 by 900 and the minimum")

        // A command run from the keyboard alone in every layout: Toggle Instruments, and again to put it back.
        for layout in WorkspaceLayout.allCases {
            model.selectLayout(layout)
            try await Task.sleep(for: .milliseconds(300))
            for _ in 0..<2 {
                let before = (model.showSidebar, model.showInlineMeters)
                try await runFromPalette("toggle instr", in: layout.name)
                try require((model.showSidebar, model.showInlineMeters) != before,
                            "Toggle Instruments from the palette changed nothing in \(layout.name)")
            }
            report.append("\(layout.name) | typed 'toggle instr', Return: Instruments toggled, twice; each time the "
                          + "palette closed and the terminal had focus")
        }

        // Arrows: "layout" lists the four layouts in order; Down twice reaches the third, Silo.
        model.selectLayout(.workstation)
        try await Task.sleep(for: .milliseconds(300))
        try await runFromPalette("silo", in: "Workstation")
        try require(model.workspaceLayout == .silo, "'silo', Return did not choose Silo (\(model.workspaceLayout))")
        report.append("Workstation | typed 'silo', Return: Silo")
        try await runFromPalette("roadster", in: "Silo")
        try require(model.workspaceLayout == .roadster, "'roadster', Return did not choose Roadster")
        try await runFromPalette("paper", in: "Roadster")
        try require(model.look.preset == .paperStudio, "'paper', Return did not choose Paper Studio")
        try await runFromPalette("midnight", in: "Roadster")
        try require(model.look.preset == .midnightGlass, "'midnight', Return did not choose Midnight Glass")
        report.append("Roadster | 'roadster', 'paper' and 'midnight', each with Return, chose the layout and both Looks")

        // Settings now opens over the workspace and owns focus until closed.
        try await submitPaletteQuery("settings", in: "Roadster")
        try await wait(for: "Settings did not open above the workspace") {
            model.workspaceSheet == nil && model.openWindows.last == .settings && model.showSettingsWindow
        }
        try await sendShortcut(",", keyCode: kVK_ANSI_Comma, modifiers: .command)
        try await wait(for: "Closing Settings did not refocus the terminal") {
            model.openWindows.isEmpty && terminalHasFocusAgain
        }
        report.append("Roadster | Settings opened in the workspace and Command-Comma returned focus")

        model.selectLayout(startLayout)
        model.selectLook(startLook)
        report.append("Passed.")
        try (report.joined(separator: "\n") + "\n")
            .write(to: directory.appendingPathComponent("command-palette-report.txt"), atomically: true, encoding: .utf8)
    }

    /// Every enabled item of the Spaces, Layout, Terminal and Workspace menus, and the Looks, Settings, Find and
    /// Diagnostics items elsewhere, has a row with its title (a Space's "Switch to" left off), and every command row's
    /// second line names the menu its item is in.
    private func paletteMatchesTheMenuBar() throws -> [String] {
        guard let menu = NSApp.mainMenu else { throw Failure("The menu bar was unavailable") }
        let entries = PaletteCatalog.entries(for: model)
        let rows = entries.map(\.item)
        let preferences = BuildVariant.preferences
        let before = preferences.bool(forKey: "sessions.visible")
        guard let sessions = entries.first(where: { $0.item.id == "command.Sessions Sidebar" }) else {
            throw Failure("No Sessions Sidebar command")
        }
        sessions.run()
        let toggled = preferences.bool(forKey: "sessions.visible")
        sessions.run()
        try require(toggled != before && preferences.bool(forKey: "sessions.visible") == before, "Sessions toggle failed")
        let available = model.canChangeSpacePair
        entries.first(where: { $0.item.id == "command.Remote Hosts" })?.run()
        try require((model.workspaceSheet == .remoteHosts) == available, "Remote Hosts command disagreed with menu availability")
        if available { model.closeSheet() }
        let titles = Set(rows.map(\.title))
        func leaves(_ menu: NSMenu) -> [NSMenuItem] {
            menu.items.flatMap { item -> [NSMenuItem] in
                if item.isSeparatorItem || item.isHidden { return [] }
                return item.submenu.map(leaves) ?? [item]
            }
        }
        let own = ["Spaces", "Layout", "Terminal", "Workspace"]
        let elsewhere = ["Looks…", "Settings…", "Find in Terminal…", "Find Next", "Find Previous", "Foreloop Diagnostics…"]
        var placed: [(item: NSMenuItem, menu: String)] = []
        for (index, top) in menu.items.enumerated() {
            guard let submenu = top.submenu else { continue }
            let items = own.contains(top.title) ? leaves(submenu) : leaves(submenu).filter { elsewhere.contains($0.title) }
            // The first menu is the app's, titled by the bundle's name (Foreloop Test in a test build).
            placed += items.map { ($0, index == 0 ? "Foreloop" : top.title) }
        }
        let checked = placed.map(\.item)
        let found = Set(checked.map(\.title))
        try require(elsewhere.allSatisfy(found.contains), "Missing from the menu bar: \(elsewhere.filter { !found.contains($0) })")
        try require(checked.count > 40, "Only \(checked.count) menu items were found")
        var missing: [String] = []
        for item in checked where item.isEnabled {
            var title = item.title.replacingOccurrences(of: "…", with: "")
            if title == "Switch Space" || title == WorkspaceCommand.commandPalette.title { continue }
            if title.hasPrefix("Switch to ") { title = String(title.dropFirst("Switch to ".count)) }
            if titles.contains(title) { continue }
            // Their menu items are disabled in this state too; AppKit may not have revalidated them yet.
            if title == "Refresh Usage", !model.canRefreshUsage { continue }
            if title.hasPrefix("Remove"), title.hasSuffix("from Bar"), model.activeSpaceID == SpaceBar.permanentID { continue }
            missing.append(item.title)
        }
        try require(missing.isEmpty, "Menu items with no palette row: \(missing.joined(separator: ", "))")
        let commandDetails = Dictionary(rows.filter { $0.kind == .command }.map { ($0.title, $0.detail) },
                                        uniquingKeysWith: { first, _ in first })
        var named = 0
        var misplaced: [String] = []
        for (item, menuName) in placed {
            guard let detail = commandDetails[item.title.replacingOccurrences(of: "…", with: "")] else { continue }
            named += 1
            if !detail.hasSuffix("\(menuName) menu") { misplaced.append("\(item.title) reads '\(detail)', in \(menuName)") }
        }
        try require(misplaced.isEmpty, "Command rows naming the wrong menu: \(misplaced.joined(separator: "; "))")
        try require(named > 40, "Only \(named) command rows were matched to their menus")
        return ["Menu bar | \(checked.count) items checked; every enabled one has a palette row (\(rows.count) rows), "
            + "and all \(named) command rows name their menu"]
    }

    /// The open palette's rows, read as VoiceOver reads them: every control named, and the rows named by title and kind.
    func paletteRowsAreNamed(in place: String) throws -> String {
        var controls = 0
        var unnamed: [String] = []
        var rows: [String] = []
        func ask(_ object: NSObject, _ name: String) -> Any? {
            let selector = NSSelectorFromString(name)
            guard object.responds(to: selector) else { return nil }
            return object.perform(selector)?.takeUnretainedValue()
        }
        func walk(_ element: Any, depth: Int, inScrollBar: Bool = false) {
            guard depth < 80, let object = element as? NSObject else { return }
            let role = ask(object, "accessibilityRole") as? String ?? ""
            let label = ask(object, "accessibilityLabel") as? String ?? ""
            let name = label.isEmpty ? ask(object, "accessibilityTitle") as? String ?? "" : label
            if !inScrollBar, ["AXButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton", "AXMenuButton"].contains(role) {
                controls += 1
                if name.isEmpty { unnamed.append(role) }
                if PaletteItem.Kind.allCases.contains(where: { name.hasSuffix(", \($0.noun)") }) { rows.append(name) }
            }
            for child in ask(object, "accessibilityChildren") as? [Any] ?? [] {
                walk(child, depth: depth + 1, inScrollBar: role == "AXScrollBar")
            }
        }
        if let content = window.contentView { walk(content, depth: 0) }
        try require(unnamed.isEmpty, "Unnamed controls with the palette open in \(place): \(unnamed)")
        try require(rows.contains("Shell, Space") && rows.contains("New Tab, command"),
                    "The palette's rows were not named by title and kind in \(place): \(rows.prefix(6))")
        return "\(place) | \(controls) controls named, \(rows.count) of them palette rows (\"Shell, Space\", \"New Tab, command\")"
    }

    private func openPalette(in place: String) async throws -> NSTextView {
        try await sendShortcut("k", keyCode: kVK_ANSI_K, modifiers: .command)
        try await wait(for: "Command-K did not open the palette with its search focused in \(place)") {
            model.workspaceSheet == .commandPalette && (window.firstResponder as? NSTextView)?.isFieldEditor == true
        }
        guard let editor = window.firstResponder as? NSTextView else { throw Failure("The palette had no search field") }
        return editor
    }

    private func closePalette(in place: String) async throws {
        try await sendShortcut("\u{1B}", keyCode: kVK_Escape, modifiers: [])
        try await wait(for: "Escape did not close the palette and give the terminal its focus back in \(place)") {
            terminalHasFocusAgain
        }
    }

    /// Types `query`, presses Down `moves` times and Return, and waits for the palette to close and the terminal to
    /// have its focus back.
    func runFromPalette(_ query: String, moves: Int = 0, in place: String) async throws {
        try await submitPaletteQuery(query, moves: moves, in: place)
        do {
            try await wait(for: "'\(query)' did not restore terminal focus in \(place)") { terminalHasFocusAgain }
            try await Task.sleep(for: .milliseconds(300))
            try require(terminalHasFocusAgain, "Focus moved again")
        } catch {
            let space = model.activeSpace
            let selected = space.tabs.firstIndex { $0.id == space.activeTabID } ?? -1
            let responder = window.firstResponder.map { String(describing: type(of: $0)) } ?? "none"
            let owner = space.tabs.firstIndex { tab in
                space.panes.contains { tab.layout.paneIDs.contains($0.id) && $0.state.attachedPlatformView === window.firstResponder }
            } ?? -1
            throw Failure("\(query) key=\(window.isKeyWindow) app=\(NSApp.isActive) visible=\(space.terminalState?.isSurfaceVisible == true) modal=\(window.openModal != nil) sheet=\(model.workspaceSheet != nil) responder=\(responder) owner=\(owner) selected=\(selected)")
        }
    }

    private func submitPaletteQuery(_ query: String, moves: Int = 0, in place: String) async throws {
        let editor = try await openPalette(in: place)
        editor.insertText(query, replacementRange: NSRange(location: NSNotFound, length: 0))
        try await Task.sleep(for: .milliseconds(200))
        for _ in 0..<moves {
            try await sendShortcut(String(UnicodeScalar(NSDownArrowFunctionKey)!), keyCode: kVK_DownArrow,
                                   modifiers: [.numericPad, .function])
        }
        try await sendShortcut("\r", keyCode: kVK_Return, modifiers: [])
    }

    private var terminalHasFocusAgain: Bool {
        model.workspaceSheet == nil && window.openModal == nil
            && model.activeSpace.terminalState?.attachedPlatformView.map { window.firstResponder === $0 } == true
    }
}
