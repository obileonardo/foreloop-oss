import AppKit
import ForeloopCore
import GhosttyTerminal
import SwiftUI

/// Captures Roadster (the Pilot HUD) for review against study B: the window in each Look at 1440 by 900 and at the
/// minimum, with a zsh session in the Claude Space and a status-line fixture feeding its tapes; the context warning
/// and a Space with no sample; Instruments off; every surface it dresses; and a sheet of every drawn state. It
/// measures the terminal grid each time, checks that the rulers' cell size matches the engine's, reads the window's
/// accessibility tree in process for unnamed controls and the readings it names, and writes `pilot-probe-report.txt`.
/// Captures hold real paths: they stay in the probe folder.
@MainActor
struct PilotProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    func checkTitleBandGlyphs(capture: (NSWindow, String) throws -> Void) async throws {
        let controls: [(String, WorkspaceIcon)] = [("Project", .folder), ("Layout", .presets), ("Approvals", .shield), ("Instruments", .sidebar)]
        var report = [String]()
        model.selectLook(.paperStudio)
        model.selectLayout(.roadster)
        model.selectSpace(id: "shell")
        let workspace = model.workspaceStyle
        let treatments: [WorkspaceLook.IconStyle] = [.solid, .line]
        for treatment in treatments {
            for icon in WorkspaceIcon.allCases {
                let variant = CapsaGlyph.Variant(treatment)
                guard let image = CapsaGlyph.images(.roadster, variant)[icon],
                      let standard = CapsaGlyph.images(.capsa, variant)[icon] else { throw Failure("Missing \(icon.rawValue) glyph") }
                try require(image !== standard && image.isTemplate && CapsaGlyph.template(icon, style: treatment, pack: .roadster) === image,
                            "Roadster used its fallback for \(icon.rawValue)")
            }
            model.look.icons = treatment
            for size in [NSSize(width: 1440, height: 900), WorkspaceView.minimumWindowSize] {
                window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
                try await settle(350)
                try require(window.frame.size == size, "Title-band capture is not the requested window size")
                try capture(window, "roadster-\(treatment.rawValue)-\(Int(size.width))")
                report.append("\(treatment.rawValue), \(Int(size.width)) × \(Int(size.height)): four distinct templates, 13 pt.")
            }
        }
        report.append("All \(WorkspaceIcon.allCases.count) Roadster names loaded dedicated templates in Solid and Line.")
        if !ProcessInfo.processInfo.arguments.contains("--probe-background") {
            report.append(contentsOf: try accessibilityAudit(place: "Roadster title band"))
            try await pressBandControl("Project: \(model.activeProjectName)") { model.showProjects }
            model.closeProjects()
            try await pressBandControl("Layout: Roadster") { model.showLayoutPopover }
            model.showLayoutPopover = false
            try await pressBandControl("Approvals: \(model.channelPolicy.displayName)") { model.openWindows.contains(.approvals) }
            model.closeFloatingWindow(.approvals)
            let previous = model.showSidebar
            try await pressBandControl("Instruments") { model.showSidebar != previous }
            report.append("Each named title control accepted an AppKit accessibility press and opened or toggled its intended surface.")
        }
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 280),
                             styleMask: .borderless, backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false
        sheet.contentView = NSHostingView(rootView:
            Grid(alignment: .center, horizontalSpacing: 28, verticalSpacing: 12) {
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    ForEach(controls, id: \.1) { item in Text(item.0) }
                }
                ForEach(treatments, id: \.self) { treatment in
                    ForEach([CGFloat(13), 16, 20], id: \.self) { size in
                        GridRow {
                            Text("\(treatment.rawValue.capitalized) · \(Int(size)) pt").gridColumnAlignment(.leading)
                            ForEach(controls, id: \.1) { item in
                                CapsaGlyph(icon: item.1, style: treatment, size: size, layout: .roadster)
                                    .foregroundStyle(workspace.secondary)
                            }
                        }
                    }
                }
            }
            .font(PilotType.reading(11.5)).foregroundStyle(workspace.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(workspace.terminal))
        sheet.order(.below, relativeTo: window.windowNumber)
        defer { sheet.orderOut(nil) }
        try await settle(250)
        try capture(sheet, "roadster-band-specimen")
        sheet.setContentSize(NSSize(width: 1176, height: 540))
        sheet.appearance = NSAppearance(named: .aqua)
        sheet.contentView = NSHostingView(rootView: RoadsterIconSpecimen())
        try await settle(250)
        try capture(sheet, "roadster-interface-icon-specimen")
        window.setContentSize(NSSize(width: 1440, height: 900))
        model.lookCategory = .icons
        model.showThemeInspector = true
        for treatment in treatments {
            model.look.icons = treatment
            try await settle(260)
            try capture(window, "roadster-looks-icons-" + treatment.rawValue)
        }
        model.showThemeInspector = false
        try (report.joined(separator: "\n") + "\n").write(to: directory.appendingPathComponent("roadster-band-report.txt"), atomically: true, encoding: .utf8)
    }

    private func pressBandControl(_ label: String, opened: () -> Bool) async throws {
        try await settle(200)
        var target: NSObject?
        _ = try accessibilityAudit(place: label) { name, object in
            if name == label { target = object }
        }
        guard let target, target.responds(to: NSSelectorFromString("accessibilityPerformPress")) else {
            throw Failure("Missing actionable title control: \(label)")
        }
        _ = target.value(forKey: "accessibilityPerformPress")
        try await wait("The title control did not open its surface: \(label)", until: opened)
    }

    func run(capture: (NSWindow, String) throws -> Void) async throws {
        let foreground = !ProcessInfo.processInfo.arguments.contains("--probe-background")
        var report = ["Roadster probe", foreground ? "Foreground accessibility and visual checks." : "Background visual checks. Keyboard and VoiceOver use the foreground probe."]
        let startLayout = model.workspaceLayout
        window.setContentSize(NSSize(width: 1440, height: 900))
        model.showSidebar = true
        model.showThemeInspector = false
        model.showInlineMeters = false
        model.selectLook(.midnightGlass)
        model.selectLayout(.roadster)
        model.setQuotaWarning(80)

        // A zsh session in the Claude Space, so the rulers have a live grid and the tapes a status line to read.
        guard let index = model.spaces.firstIndex(where: { $0.id == "claude" }) else { throw Failure("No Claude Space") }
        model.spaces[index] = SpaceRuntime(definition: model.spaces[index].definition,
                                           resolution: CLIResolution(binaryPath: "/bin/zsh"))
        model.selectSpace(id: "claude")
        model.startSpace(id: "claude", overrideArguments: ["-f"])
        let space = model.activeSpace
        try await wait("The Claude Space's zsh did not open") { space.terminalStatus == .open }
        guard let terminal = space.terminalState else { throw Failure("No terminal in the Claude Space") }
        // A line of digits 150 wide, so each ruler number can be checked against the column it names; then the 16 ANSI
        // foreground colours by code, to show how a program's own colours read on Roadster's black.
        _ = terminal.paste(text: "clear; printf '%.0s1234567890' {1..15}; echo; for i in {2..12}; do echo row $i; done; "
                           + "for c in 30 31 32 33 34 35 36 37 90 91 92 93 94 95 96 97; do printf '\\e[%sm %s' $c $c; done; "
                           + "printf '\\e[0m\\n'")
        _ = terminal.sendKey(.enter)
        guard space.sessionStartedAt != nil else { throw Failure("The session start was not recorded") }

        model.useClaudeContext = true
        let settings = try model.prepareClaudeContext()
        defer { model.clearClaudeContext() }
        let flags = try JSONDecoder().decode([String: [String: String]].self, from: Data(settings.utf8))
        guard let command = flags["statusLine"]?["command"] else { throw Failure("No status line command") }
        try await feed(command, context: 62, fiveHour: 42, week: 86)
        try require(model.activeUsage?.quotaPercent == 42 && model.activeContext?.usedPercent == 62
                    && model.activeContext?.windowTokens == 200_000,
                    "The quota, context or capacity from the status line did not reach the tapes")
        try await settle(1_200)

        for preset in [LookPreset.midnightGlass, .paperStudio, .monoGrid] {
            model.selectLook(preset)
            try await settle(500)
            let name = "roadster-\(preset.rawValue)-desktop"
            try capture(window, name)
            report.append("\(name) | \(grid(terminal)) | rulers \(try rulerCheck(terminal))")
        }

        model.selectLook(.midnightGlass)
        if foreground {
            try report.append(contentsOf: accessibilityAudit(place: "Midnight Glass, Roadster, 1440 by 900"))
        }

        // Instruments off: the tapes go, the terminal widens, and the meters fold under it.
        let wide = terminal.surfaceSize?.columns ?? 0
        model.toggleInstruments()
        try await wait("The terminal did not widen with Instruments off") { (terminal.surfaceSize?.columns ?? 0) > wide }
        try await settle(300)
        try capture(window, "roadster-instruments-off")
        report.append("roadster-instruments-off | \(grid(terminal))")
        model.toggleInstruments()

        // Context under 10 percent left, and a window with no sample.
        try await feed(command, context: 93, fiveHour: 42, week: 86)
        try await settle(400)
        try capture(window, "roadster-context-warning")
        if ProcessInfo.processInfo.arguments.contains("--probe-meter-motion") {
            try report.append(contentsOf: await captureMeterMotion(command))
            try await feed(command, context: 62, fiveHour: 61, week: 62)
            try await settle(420)
            try capture(window, "roadster-close-indices")
        }
        // One window reported, then neither: each tape stands on its own reading.
        for (name, fiveHour, week) in [("roadster-weekly-only", nil, 86.0), ("roadster-five-hour-only", 42.0, nil),
                                       ("roadster-no-windows", nil, nil)] as [(String, Double?, Double?)] {
            try await feed(command, context: 62, fiveHour: fiveHour, week: week)
            try await settle(400)
            try capture(window, name)
            report.append("\(name) | quota \(model.activeUsage.map { "\(Int($0.quotaPercent))% of \($0.windowMinutes ?? 0) min" } ?? "none")")
        }
        // Two coincident readings must remain distinct even at the top of the shared scale.
        try await feed(command, context: 62, fiveHour: 100, week: 100)
        try await settle(400)
        try capture(window, "roadster-tapes-at-100")
        try await feed(command, context: 62, fiveHour: 42, week: 86)
        model.selectSpace(id: "shell")
        try await settle(500)
        try capture(window, "roadster-shell-memory")
        model.selectSpace(id: "claude")

        // The minimum window in each Look.
        let previous = window.frame
        let minimum = WorkspaceView.minimumWindowSize
        window.setFrame(NSRect(x: previous.minX, y: previous.maxY - minimum.height, width: minimum.width,
                               height: minimum.height), display: true)
        for preset in [LookPreset.midnightGlass, .paperStudio, .monoGrid] {
            model.selectLook(preset)
            try await settle(500)
            let name = "roadster-\(preset.rawValue)-minimum"
            try capture(window, name)
            report.append("\(name) | \(grid(terminal)) | rulers \(try rulerCheck(terminal))")
        }
        try report.append(contentsOf: await checkScrollingSpaceBar(capture: capture))
        if ProcessInfo.processInfo.arguments.contains("--probe-wheel-only") {
            try report.joined(separator: "\n").write(to: directory.appendingPathComponent("pilot-probe-report.txt"),
                                                      atomically: true, encoding: .utf8)
            return
        }
        window.setContentSize(NSSize(width: 1440, height: 900))
        model.selectLook(.midnightGlass)
        try await settle(400)

        // The same audit in the Workstation, as a baseline for anything that is not Roadster's.
        model.selectLayout(.workstation)
        model.showExploreAgents()
        try await settle(600)
        if foreground {
            report.append("Baseline: " + ((try? accessibilityAudit(place: "Midnight Glass, Workstation, explore-agents open")
                .first) ?? "Workstation with Explore agents open has unnamed controls; see pilot-ax-unnamed.txt"))
        }
        model.closeFloatingWindow(.exploreAgents)
        try await settle(300)

        // Capture the glass edge and meter fills during the 240 ms Roadster entrance.
        let chosen = Date()
        model.selectLayout(.roadster)
        for target in [20, 80, 140, 200, 320] {
            let ahead = target - Int(Date().timeIntervalSince(chosen) * 1000)
            if ahead > 0 { try await settle(ahead) }
            // A behind-window probe gets no display-link frames, so ask SwiftUI for one at this moment.
            model.objectWillChange.send()
            try await settle(8)
            let elapsed = Int(Date().timeIntervalSince(chosen) * 1000)
            try capture(window, "roadster-entrance-\(target)ms")
            report.append("roadster-entrance-\(target)ms | captured \(elapsed) ms after the switch")
        }
        try await settle(300)

        // The surfaces Roadster dresses, including the drawn Layout popover.
        let surfaces: [(String, () -> Void, () -> Void)] = [
            ("layout-popover", { model.showLayoutPopover = true }, { model.showLayoutPopover = false }),
            ("explore-agents", model.showExploreAgents, { model.closeFloatingWindow(.exploreAgents) }),
            ("command-palette", model.openCommandPalette, { model.workspaceSheet = nil }),
            ("workspace-search", model.openWorkspaceSearch, { model.workspaceSheet = nil }),
            ("skills", model.openSkillLibrary, { model.workspaceSheet = nil }),
            ("looks", { model.showThemeInspector = true }, { model.showThemeInspector = false }),
            ("projects", model.openProjects, { model.closeProjects() }),
            ("settings", { model.openFloatingWindow(.settings) }, { model.closeFloatingWindow(.settings) }),
            ("approvals", model.showApprovals, { model.closeFloatingWindow(.approvals) }),
        ]
        for preset in [LookPreset.midnightGlass, .paperStudio] {
            model.selectLook(preset)
            for (name, open, close) in surfaces {
                open()
                try await settle(600)
                try capture(window, "roadster-\(preset.rawValue)-\(name)")
                if foreground, preset == .midnightGlass, ["layout-popover", "explore-agents", "looks"].contains(name) {
                    try report.append(contentsOf: accessibilityAudit(place: "Midnight Glass, Roadster, \(name) open"))
                }
                close()
                try await settle(350)
                try require(model.openWindows.isEmpty && model.workspaceSheet == nil,
                            "A window or sheet stayed open after closing \(name)")
            }
        }
        model.selectLook(.midnightGlass)
        try await settle(300)

        // The states render: every state of a tab, a tape, a button and the field, drawn by the views the app uses.
        for preset in [LookPreset.midnightGlass, .paperStudio] {
            model.selectLook(preset)
            try await settle(300)
            try await captureStates(as: "roadster-\(preset.rawValue)-states", capture: capture)
            try await captureStates(as: "roadster-\(preset.rawValue)-worst-case", worst: true, capture: capture)
        }
        model.selectLook(.midnightGlass)
        try await captureAnswerKeys(capture: capture)

        model.setQuotaWarning(nil)
        model.useClaudeContext = false
        model.selectLayout(startLayout)
        report.append("Passed.")
        try (report.joined(separator: "\n") + "\n")
            .write(to: directory.appendingPathComponent("pilot-probe-report.txt"), atomically: true, encoding: .utf8)
    }

    /// Exercise the rolling bank through the same commands used by the keyboard shortcuts.
    func checkSpaceWidths(capture: (NSWindow, String) throws -> Void) async throws {
        let agents = ["codex", "antigravity", "grok", "claude"]
        for id in model.barSpaceIDs where id != "shell" && !agents.contains(id) { model.removeSpace(id: id) }
        for id in agents {
            guard let index = model.spaces.firstIndex(where: { $0.id == id }) else { throw Failure("Missing \(id)") }
            model.spaces[index] = SpaceRuntime(definition: model.spaces[index].definition,
                                               resolution: CLIResolution(binaryPath: "/bin/zsh"))
            model.selectSpace(id: id)
            model.startSpace(id: id, overrideArguments: ["-f"])
            try await wait("Local shell did not open for \(id)") { model.activeSpace.terminalStatus == .open }
        }
        model.useClaudeContext = true
        let settings = try model.prepareClaudeContext()
        defer { model.clearClaudeContext() }
        let flags = try JSONDecoder().decode([String: [String: String]].self, from: Data(settings.utf8))
        guard let command = flags["statusLine"]?["command"] else { throw Failure("Missing status line") }
        try await feed(command, context: 62, fiveHour: 99, week: 9)
        try require(model.barSpaces.count == 5 && agents.allSatisfy { model.spaceMeter(for: $0) != nil },
                    "Expected five Spaces with usage readings")
        for layout in WorkspaceLayout.allCases {
            model.selectLayout(layout)
            window.setFrame(NSRect(origin: window.frame.origin, size: NSSize(width: 1440, height: 900)), display: true)
            for look in [LookPreset.midnightGlass, .paperStudio] {
                model.selectLook(look)
                try await settle(450)
                try capture(window, "spaces-\(layout.rawValue)-\(look.rawValue)")
            }
            model.selectLook(.monoGrid)
            for size in [NSSize(width: 2304, height: 960), NSSize(width: 1440, height: 900), WorkspaceView.minimumWindowSize] {
                window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
                try await settle(500)
                try capture(window, "spaces-\(layout.rawValue)-\(Int(window.frame.width))")
            }
            if layout == .roadster {
                _ = try await checkScrollingSpaceBar(capture: capture)
            } else {
                _ = try await checkFlatBar(capture: capture)
            }
        }
    }

    /// Exercise the overflow row through the same commands used by the keyboard shortcuts.
    private func checkFlatBar(capture: (NSWindow, String) throws -> Void) async throws -> [String] {
        let previous = model.activeSpaceID
        let fixtures = ["Northwind Research and Development", "Release Engineering and Verification",
                        "Infrastructure", "Design Systems", "Quality Engineering"].enumerated().map { i, name in
            SpaceRuntime(definition: SpaceDefinition(id: "custom-probe-scroll-\(i)", slot: 20 + i, name: name,
                                                     shortLabel: "QA", binaryCandidates: [], usageHint: "", installHint: ""),
                         resolution: CLIResolution(binaryPath: "/bin/true"))
        }
        model.spaces.append(contentsOf: fixtures)
        defer {
            model.selectSpace(id: previous)
            for fixture in fixtures { model.removeSpace(id: fixture.id) }
            model.spaces.removeAll { space in fixtures.contains { $0.id == space.id } }
        }
        for fixture in fixtures { model.addSpace(id: fixture.id) }
        model.selectSlot(1)
        fixtures.first?.attention = .question
        try await settle(300)
        guard let content = window.contentView, horizontalBar(in: content) != nil else {
            throw Failure("Crowded Space bar did not expose a horizontal scrolling viewport")
        }
        func lastTabVisible() -> Bool {
            guard let bar = horizontalBar(in: content), let document = bar.documentView else { return false }
            return abs(document.bounds.maxX - bar.documentVisibleRect.maxX) <= 3
        }
        func firstTabVisible() -> Bool {
            guard let bar = horizontalBar(in: content) else { return false }
            return abs(bar.documentVisibleRect.minX) <= 3
        }
        for pass in 1...4 {
            model.stepSpace(delta: -1)
            try require(model.activeSpaceID == fixtures.last?.id, "Previous Space did not wrap to the last Space")
            try await wait("\(model.workspaceLayout) last Space stayed outside the viewport on switch \(pass)", until: lastTabVisible)
            try await settle(160)
            try require(lastTabVisible(), "The last Space scrolled away after selection")
            if pass == 4 { try capture(window, "\(model.workspaceLayout.rawValue)-crowded-last") }

            model.selectSlot(1)
            try await wait("\(model.workspaceLayout) Shell stayed outside the viewport on switch \(pass)", until: firstTabVisible)
            try await settle(160)
            try require(firstTabVisible(), "The Shell tab scrolled away after Control-1")
            if pass == 4 { try capture(window, "\(model.workspaceLayout.rawValue)-crowded-first") }
        }
        return ["Crowded Space bar | Previous Space and Control-1 revealed both ends four times."]
    }

    private func horizontalBar(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView, let document = scroll.documentView,
           scroll.bounds.height > 0, scroll.bounds.height < 64, document.bounds.width > scroll.bounds.width + 100 {
            return scroll
        }
        return view.subviews.lazy.compactMap { horizontalBar(in: $0) }.first
    }

    /// Sends a Claude status-line sample through the relay the app reads.
    /// A window left out is missing from the sample, as when a plan reports only one of them.
    private func checkScrollingSpaceBar(capture: (NSWindow, String) throws -> Void) async throws -> [String] {
        let previous = model.activeSpaceID
        let fixtures = ["Northwind Research and Development", "Release Engineering and Verification"].enumerated().map { i, name in
            SpaceRuntime(definition: SpaceDefinition(id: "custom-probe-scroll-\(i)", slot: 20 + i, name: name,
                                                     shortLabel: "QA", binaryCandidates: [], usageHint: "", installHint: ""),
                         resolution: CLIResolution(binaryPath: "/bin/true"))
        }
        model.spaces.append(contentsOf: fixtures)
        defer {
            model.selectSpace(id: previous)
            for fixture in fixtures { model.removeSpace(id: fixture.id) }
            model.spaces.removeAll { space in fixtures.contains { $0.id == space.id } }
        }
        for fixture in fixtures { model.addSpace(id: fixture.id) }
        model.selectSlot(1)
        fixtures.first?.attention = .question
        try await settle(300)
        guard let content = window.contentView else { throw Failure("Missing Roadster content") }
        func centred() -> Bool {
            guard let input = wheel(in: content), let slot = model.barSpaceIDs.firstIndex(of: model.activeSpaceID) else { return false }
            return abs(input.position - Double(slot)) < 0.001
        }
        for pass in 1...4 {
            model.stepSpace(delta: -1)
            try require(model.activeSpaceID == fixtures.last?.id, "Previous Space did not wrap to the last Space")
            try await wait("Last Space did not settle in the centre on switch \(pass)", until: centred)
            if pass == 4 { try capture(window, "roadster-crowded-last") }
            model.selectSlot(1)
            try await wait("Shell did not settle in the centre on switch \(pass)", until: centred)
            if pass == 4 { try capture(window, "roadster-crowded-first") }
        }

        func scroll(vertical: Int32 = 0, horizontal: Int32 = 0) throws {
            guard let input = wheel(in: content),
                  let cg = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
                                   wheel1: vertical, wheel2: horizontal, wheel3: 0),
                  let event = NSEvent(cgEvent: cg) else { throw Failure("Could not create wheel event") }
            input.scrollWheel(with: event)
        }
        try scroll(vertical: 1)
        try require(model.activeSpaceID == fixtures.last?.id, "Vertical wheel did not wrap to last")
        try await wait("Last key did not settle after vertical scroll", until: centred)
        try scroll(horizontal: -1)
        try require(model.activeSpaceID == "shell", "Horizontal wheel did not wrap to Shell")
        try await wait("First key did not settle after horizontal scroll", until: centred)
        model.selectSpace(id: previous)
        try await wait("Could not return to a metered Space", until: centred)

        guard let input = wheel(in: content) else { throw Failure("Missing wheel surface") }
        let ids = model.barSpaceIDs
        guard let index = ids.firstIndex(of: previous) else { throw Failure("Missing active key") }
        let next = ids[(index + 1) % ids.count]
        let click = input.convert(CGPoint(x: input.bounds.width * 5 / 6, y: input.bounds.midY), to: nil)
        func clickKey(at click: NSPoint) throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(with: type, location: click, modifierFlags: [],
                                                     timestamp: ProcessInfo.processInfo.systemUptime,
                                                     windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                     clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) else {
                    throw Failure("Could not create wheel click")
                }
                window.sendEvent(event)
            }
        }
        let rect = content.convert(input.bounds, from: input).insetBy(dx: 0, dy: -1)
        let start = ProcessInfo.processInfo.systemUptime
        func elapsed() -> Int { Int((ProcessInfo.processInfo.systemUptime - start) * 1_000) }
        var frames: [(Int, NSBitmapImageRep)] = []
        for target in stride(from: 0, through: 450, by: 50) {
            let delay = target - elapsed()
            if delay > 0 { try await settle(delay) }
            model.objectWillChange.send()
            try await settle(3)
            guard let image = content.bitmapImageRepForCachingDisplay(in: rect) else { throw Failure("Missing wheel image") }
            content.cacheDisplay(in: rect, to: image)
            frames.append((elapsed(), image))
            if target == 0 { try clickKey(at: click) }
        }
        try require(model.activeSpaceID == next, "Click on the right key did not select the next Space")
        try await wait("The centre changed after the wheel stopped", until: centred)
        for (index, frame) in frames.enumerated() {
            guard let data = frame.1.representation(using: .png, properties: [:]) else { throw Failure("Missing wheel PNG") }
            try data.write(to: directory.appendingPathComponent("wheel-\(index).png"))
        }
        try capture(window, "wheel-settled")
        // Verify actual hit locations. A correct selection index can hide an overlapping row of keys.
        window.setContentSize(NSSize(width: 1440, height: 900))
        try await settle(480)
        try capture(window, "roadster-wide-idle")
        func clickWide(_ fraction: CGFloat) throws {
            guard let input = wheel(in: content), input.bounds.width >= 850 else {
                throw Failure("Missing five-key wheel")
            }
            try clickKey(at: input.convert(NSPoint(x: input.bounds.width * fraction, y: input.bounds.midY), to: nil))
        }
        try clickWide(0.28)
        try await wait("Left key did not return to the original Space at full width") {
            model.activeSpaceID == previous && centred()
        }
        try clickWide(0.72)
        try await wait("Right key did not select the next Space at full width") {
            model.activeSpaceID == next && centred()
        }
        if model.activeSpace.resolution.isInstalled && model.activeSpace.terminalState == nil {
            // The left card returns to the existing shell without launching the idle Space.
            let idle = model.activeSpace
            try await settle(140)
            try clickKey(at: content.convert(NSPoint(x: content.bounds.midX - 212, y: content.bounds.midY), to: nil))
            try await wait("The adjacent launch card did not switch to the existing session") {
                model.activeSpaceID == previous && centred()
            }
            try require(idle.terminalState == nil, "The idle Space launched while switching")
        }
        return ["Roadster wheel | compact click, wide left and right clicks, both scroll axes, four keyboard wraps | samples (ms) " +
                frames.map { String($0.0) }.joined(separator: ", ")]
    }

    private func wheel(in view: NSView) -> PilotWheelInput.Receiver? {
        if let receiver = view as? PilotWheelInput.Receiver { return receiver }
        return view.subviews.lazy.compactMap { wheel(in: $0) }.first
    }

    /// Capture the live left scale while a new reading arrives. Defer PNG compression until
    /// the end of the sequence so it does not consume the interval between frames.
    private func captureMeterMotion(_ command: String) async throws -> [String] {
        guard let view = window.contentView else { throw Failure("Missing meter window") }
        let strip = CGRect(x: view.bounds.minX, y: view.bounds.minY, width: 126, height: view.bounds.height)
        var frames: [(Int, NSBitmapImageRep)] = []
        try await feed(command, context: 28, fiveHour: 22, week: 66)
        let start = ProcessInfo.processInfo.systemUptime
        func elapsed() -> Int { Int((ProcessInfo.processInfo.systemUptime - start) * 1_000) }
        for target in stride(from: 0, through: 400, by: 50) {
            let delay = target - elapsed()
            if delay > 0 { try await settle(delay) }
            // The test window can be behind Stage Manager, with no automatic display ticks.
            model.objectWillChange.send()
            try await settle(4)
            guard let image = view.bitmapImageRepForCachingDisplay(in: strip) else {
                throw Failure("Missing flight scale")
            }
            let time = elapsed()
            view.cacheDisplay(in: strip, to: image)
            frames.append((time, image))
        }
        for (index, frame) in frames.enumerated() {
            guard let data = frame.1.representation(using: .png, properties: [:]) else {
                throw Failure("Could not encode meter frame")
            }
            try data.write(to: directory.appendingPathComponent("roadster-meter-\(index).png"))
        }
        return ["Flight scale samples (ms) " + frames.map { String($0.0) }.joined(separator: ", ")]
    }

    /// Sends a Claude status-line sample through the relay the app reads.
    /// A window left out is missing from the sample, as when a plan reports only one of them.
    private func feed(_ command: String, context: Double, fiveHour: Double?, week: Double?) async throws {
        let now = Date.now.timeIntervalSince1970
        let windows = [
            fiveHour.map { "\"five_hour\":{\"used_percentage\":\($0),\"resets_at\":\(now + 7_200)}" },
            week.map { "\"seven_day\":{\"used_percentage\":\($0),\"resets_at\":\(now + 259_200)}" },
        ].compactMap { $0 }.joined(separator: ",")
        let fixture = """
        {"context_window":{"used_percentage":\(context),"context_window_size":200000},"session_id":"local-fixture","rate_limits":{\(windows)}}
        """
        try await ForeloopPilotApp.sendContextFixture(fixture, to: command)
        model.refreshClaudeContext()
        try await wait("The status-line sample was not read") { model.activeContext?.usedPercent == context }
    }

    private func grid(_ terminal: TerminalViewState) -> String {
        guard let size = terminal.surfaceSize else { return "no grid" }
        return "\(size.columns) by \(size.rows) characters, window \(Int(window.frame.width)) by \(Int(window.frame.height))"
    }

    /// The rulers' geometry from the same numbers the view uses, checked against the terminal view's own frame: the
    /// last column's right edge must fall inside the terminal view, and a cell must be a whole number of pixels.
    private func rulerCheck(_ terminal: TerminalViewState) throws -> String {
        guard let view = terminal.attachedPlatformView else { throw Failure("No terminal view") }
        let scale = window.backingScaleFactor
        let well = view.bounds.size
        guard let geometry = PilotGridGeometry(metrics: terminal.surfaceSize, scale: scale,
                                               padding: CGFloat(model.look.padding), well: well) else {
            throw Failure("No grid geometry for the rulers")
        }
        let right = geometry.originX + CGFloat(geometry.columns) * geometry.cellWidth
        let bottom = geometry.originY + CGFloat(geometry.rows) * geometry.cellHeight
        try require(right <= well.width + 0.5 && bottom <= well.height + 0.5,
                    "The ruled grid overruns the terminal view: \(right) by \(bottom) in \(well)")
        return String(format: "cell %.2f by %.2f pt, grid ends %.1f of %.1f pt wide and %.1f of %.1f pt tall",
                      geometry.cellWidth, geometry.cellHeight, right, well.width, bottom, well.height)
    }

    /// Draws `PilotStatesSheet` in a window of its own behind the main one, at the study's 1440 by 300, and captures it.
    private func captureStates(as name: String, worst: Bool = false,
                               capture: (NSWindow, String) throws -> Void) async throws {
        let style = model.workspaceStyle
        let labels = ["gemini", "codex", "claude", "mistral"].reduce(into: [String: String]()) {
            $0[$1] = model.spaceShortcut(for: $1)?.label ?? ""
        }
        let sheet = NSWindow(contentRect: NSRect(origin: window.frame.origin, size: NSSize(width: 1440, height: 300)),
                             styleMask: [.borderless], backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false
        sheet.appearance = NSAppearance(named: style.isDark ? .darkAqua : .aqua)
        sheet.contentView = worst ? NSHostingView(rootView: AnyView(PilotWorstCaseSheet(style: style)))
            : NSHostingView(rootView: AnyView(PilotStatesSheet(style: style, keys: labels)))
        sheet.order(.below, relativeTo: window.windowNumber)
        defer { sheet.orderOut(nil) }
        try await settle(500)
        try capture(sheet, name)
    }

    /// Exercise the real naming and safety surfaces without submitting text or issuing a terminal command.
    private func captureAnswerKeys(capture: (NSWindow, String) throws -> Void) async throws {
        let style = model.workspaceStyle
        let panel = NSWindow(contentRect: NSRect(origin: window.frame.origin, size: NSSize(width: 960, height: 390)),
                             styleMask: .borderless, backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.contentView = NSHostingView(rootView:
            VStack(spacing: 24) {
                HStack(alignment: .top, spacing: 24) {
                    ConfirmationSheet(title: "New Channel", message: "Name the channel. Its agents and people post under it.",
                                      confirmTitle: "Create", returnCancels: false, field: ("Channel name", .constant("Roadster")),
                                      style: style, onConfirm: {}, onCancel: {})
                        .surfaceChrome(style).modalFrame(style)
                    ConfirmationSheet(title: "Confirm Paste",
                                      message: "The first line of this paste would run as soon as it lands in Shell. Paste it?",
                                      confirmTitle: "Paste", rememberPaste: .constant(true), style: style, onConfirm: {}, onCancel: {})
                        .surfaceChrome(style).modalFrame(style)
                }
                HStack(spacing: 16) {
                    ForEach(["Idle", "Hover", "Pressed", "Focus", "Disabled"], id: \.self) { state in
                        WorkspaceButton(state, icon: .plus) {}
                            .environment(\.controlPreview, ControlState(enabled: state != "Disabled", hovered: state == "Hover",
                                                                        pressed: state == "Pressed", focused: state == "Focus"))
                    }
                }
            }
            .environment(\.workspaceLayout, .roadster)
            .environment(\.workspaceStyle, style)
            .frame(width: 960, height: 390)
            .background(style.rail))
        panel.order(.below, relativeTo: window.windowNumber)
        defer { panel.orderOut(nil) }
        try await settle(400)
        try capture(panel, "roadster-answer-keys")
    }

    // MARK: Accessibility, read in process

    /// Walks the window's accessibility tree as the app exposes it, fails on any control without a name, and lists
    /// the readings it found by name. SwiftUI's elements answer the informal accessibility methods rather than the
    /// Swift protocol, so they are asked by selector. In process SwiftUI leaves values unfilled until an assistive
    /// client asks, so the tapes' spoken values are checked in `PilotQuotaTests` instead.
    private func accessibilityAudit(place: String, visitControl: ((String, NSObject) -> Void)? = nil) throws -> [String] {
        var unnamed: [String] = []
        var readings: [String] = []
        var controls = 0
        func ask(_ object: NSObject, _ name: String) -> Any? {
            let selector = NSSelectorFromString(name)
            guard object.responds(to: selector) else { return nil }
            return object.perform(selector)?.takeUnretainedValue()
        }
        // A scroll bar's page and arrow parts are AppKit's, read by their role.
        func walk(_ element: Any, depth: Int, inScrollBar: Bool = false) {
            guard depth < 80, let object = element as? NSObject else { return }
            let role = ask(object, "accessibilityRole") as? String ?? ""
            let label = ask(object, "accessibilityLabel") as? String ?? ""
            let title = ask(object, "accessibilityTitle") as? String ?? ""
            let name = label.isEmpty ? title : label
            if !inScrollBar, ["AXButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton", "AXMenuButton"].contains(role) {
                controls += 1
                visitControl?(name, object)
                if name.isEmpty {
                    let help = ask(object, "accessibilityHelp") as? String ?? ""
                    let siblings = ((ask(object, "accessibilityParent") as? NSObject).flatMap {
                        ask($0, "accessibilityChildren") as? [Any] } ?? []).compactMap { sibling -> String? in
                        guard let sibling = sibling as? NSObject else { return nil }
                        return "\(ask(sibling, "accessibilityRole") as? String ?? ""):\(ask(sibling, "accessibilityLabel") as? String ?? "")"
                    }
                    unnamed.append("\(role) help '\(help)' beside \(siblings)")
                }
            }
            if ["5-hour window", "7-day window", "Weekly window", "Context left", "Terminal grid", "Terminal status",
                "Session time", "Branch", "Project", "Path", "Launch path", "Instruments"].contains(name) {
                readings.append(name)
            }
            for child in ask(object, "accessibilityChildren") as? [Any] ?? [] {
                walk(child, depth: depth + 1, inScrollBar: role == "AXScrollBar")
            }
        }
        if let content = window.contentView { walk(content, depth: 0) }
        try require(controls > 10, "The accessibility walk reached only \(controls) controls in \(place)")
        try require(unnamed.isEmpty, "Unnamed controls in \(place): \(unnamed.joined(separator: "; "))")
        return ["Accessibility, \(place): \(controls) controls, none unnamed; readings named: "
                + readings.joined(separator: ", ") + "."]
    }

    // MARK: Helpers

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
        if !condition { throw Failure(message) }
    }
}

/// Roadster's states as the study's states render lays them out: the Space tab idle, hovered, active, focused and not
/// installed; a tape normal, past its warning, failed and without a sample; the four buttons; and the focused field.
/// Each is the face the app draws, given its state rather than waiting for a pointer or the keyboard.
private struct PilotStatesSheet: View {
    let style: WorkspaceStyle
    let keys: [String: String]

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                PilotKey(text: "Space selector", color: style.mist)
                HStack(spacing: 12) {
                    tab("gemini", "Gemini", caption: "Idle")
                    tab("gemini", "Gemini", hovered: true, caption: "Hover")
                    tab("codex", "Codex", selected: true, caption: "Active")
                }
                .padding(.top, 14)
                HStack(spacing: 12) {
                    tab("claude", "Claude", focused: true, caption: "Keyboard focus")
                    tab("mistral", "Mistral", installed: false, caption: "Not installed")
                }
                .padding(.top, 16)
            }
            .frame(width: 514, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                PilotKey(text: "Gauge", color: style.mist)
                HStack(alignment: .top, spacing: 14) {
                    gauge(normal, caption: "Normal")
                    gauge(warning, caption: "Warning")
                    gauge(normal, failed: true, caption: "Error")
                    gauge(nil, caption: "Unavailable")
                }
                .padding(.top, 10)
            }
            .frame(width: 470, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                PilotKey(text: "Buttons and field", color: style.mist)
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                    GridRow {
                        button("Remove", role: .secondary)
                        button("Install\u{2026}", icon: .download, role: .primary)
                    }
                    GridRow {
                        button("Close", role: .destructive)
                        button("Add to Bar", role: .secondary, enabled: false)
                    }
                }
                .padding(.top, 14)
                caption("Secondary \u{00B7} Primary \u{00B7} Destructive \u{00B7} Disabled").padding(.top, 10)
                PilotKey(text: "Command for a custom Space", color: style.mist).padding(.top, 22)
                Text(verbatim: "~/bin/my-agent --tui")
                    .font(PilotType.value(12))
                    .foregroundStyle(style.ink)
                    .padding(.horizontal, 10)
                    .frame(width: 300, height: 30, alignment: .leading)
                    .background { FieldFace(state: ControlState(focused: true)) }
                    .padding(.top, 10)
                caption("Text field, focused").frame(width: 300).padding(.top, 10)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 22)
        .padding(.top, 22)
        .frame(width: 1440, height: 300, alignment: .topLeading)
        .background(style.rail)
        .environment(\.workspaceStyle, style)
    }

    private var reset: (Date, Date) {
        let calendar = Calendar.current
        let reset = calendar.date(bySettingHour: 14, minute: 20, second: 0, of: .now) ?? .now
        return (reset, reset.addingTimeInterval(-7_200))
    }

    private var normal: PilotTapeReading {
        PilotQuota.reading(UsageSample.Window(quotaPercent: 42, windowMinutes: 300, reset: reset.0), limit: 80,
                           sampledAt: reset.1, at: reset.1)
    }

    private var warning: PilotTapeReading {
        PilotQuota.reading(UsageSample.Window(quotaPercent: 86, windowMinutes: 300, reset: reset.0), limit: 80,
                           sampledAt: reset.1, at: reset.1)
    }

    private func tab(_ id: String, _ name: String, selected: Bool = false, hovered: Bool = false, focused: Bool = false,
                     installed: Bool = true, caption text: String) -> some View {
        VStack(spacing: 0) {
            PilotSpaceTabFace(spaceID: id, name: name, selected: selected, hovered: hovered, focused: focused,
                              installed: installed, shortcutLabel: keys[id], style: style)
                .frame(width: 164, height: 62)
                .background {
                    if selected { PilotClusterSeat(style: style, count: 6, index: 1).frame(width: 178, height: 75) }
                }
            caption(text).padding(.top, 12)
        }
        .frame(width: 150)
    }

    private func gauge(_ reading: PilotTapeReading?, failed: Bool = false, caption text: String) -> some View {
        VStack(spacing: 14) {
            PilotTape(label: "5H", unit: "Used", reading: reading, failed: failed, style: style)
                .frame(width: PilotMetrics.tapeWidth, height: 200)
            caption(text)
        }
        .frame(width: 92)
    }

    private func button(_ title: String, icon: WorkspaceIcon? = nil, role: ControlRole, enabled: Bool = true) -> some View {
        WorkspaceButton(title, icon: icon, role: role) {}.disabled(!enabled)
    }

    private func caption(_ text: String) -> some View {
        Text(verbatim: text).font(PilotType.value(11, weight: .regular)).foregroundStyle(style.secondary)
    }
}

/// The worst realistic data each Roadster instrument meets (break-ui): a tape empty, full and past its warning, one with
/// no warning set, a sample a week old with no reset, context run out and untouched, resets in a 12-hour locale, and a
/// custom Space with a long name. Each goes in through the same readings the app builds.
private struct PilotWorstCaseSheet: View {
    let style: WorkspaceStyle

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                PilotKey(text: "Worst case", color: style.mist)
                HStack(alignment: .top, spacing: 14) {
                    gauge(quota(0, limit: 80, resetHours: 100), caption: "Empty, 12-hour")
                    gauge(quota(100, limit: 80, resetHours: 150), caption: "Full, past 80")
                    gauge(quota(99.6, limit: nil, resetHours: 3), caption: "No warning set")
                    gauge(quota(57, limit: 80, resetHours: nil, sampledDaysAgo: 7), caption: "Week-old sample")
                    contextGauge(used: 100, caption: "Context out")
                    contextGauge(used: 0, caption: "Context full")
                }
                .padding(.top, 10)
            }
            .frame(width: 700, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                PilotKey(text: "Custom Space names", color: style.mist)
                VStack(alignment: .leading, spacing: 10) {
                    PilotSpaceTabFace(spaceID: "custom", name: "Northwind Research Agent", selected: true,
                                      hovered: false, focused: false, installed: true, shortcutLabel: "\u{2303}9",
                                      style: style).frame(width: 268, height: 65)
                    PilotSpaceTabFace(spaceID: "custom", name: "Jo", selected: false, hovered: false, focused: false,
                                      installed: true, shortcutLabel: "\u{2303}8", style: style)
                        .frame(width: 268, height: 65)
                }
                .padding(.top, 14)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 22)
        .padding(.top, 22)
        .frame(width: 1440, height: 300, alignment: .topLeading)
        .background(style.rail)
        .environment(\.workspaceStyle, style)
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func quota(_ percent: Double, limit: Double?, resetHours: Double?, sampledDaysAgo: Double = 0)
        -> PilotTapeReading {
        let now = Date.now
        let window = UsageSample.Window(quotaPercent: percent, windowMinutes: 10_080,
                                        reset: resetHours.map { now.addingTimeInterval($0 * 3_600) })
        return PilotQuota.reading(window, limit: limit, sampledAt: now.addingTimeInterval(-sampledDaysAgo * 86_400),
                                  at: now, calendar: calendar)
    }

    private func gauge(_ reading: PilotTapeReading, caption text: String) -> some View {
        VStack(spacing: 14) {
            PilotTape(label: "Week", unit: "Used", reading: reading, failed: false, style: style)
                .frame(width: PilotMetrics.tapeWidth, height: 200)
            caption(text)
        }
        .frame(width: 96)
    }

    private func contextGauge(used: Double, caption text: String) -> some View {
        VStack(spacing: 14) {
            PilotTape(label: "Context", unit: "Left", reading: PilotQuota.context(used: used, stale: false,
                                                                                  age: "Just now"),
                      failed: false, style: style, zone: PilotScale.contextZone)
                .frame(width: PilotMetrics.tapeWidth, height: 200)
            caption(text)
        }
        .frame(width: 96)
    }

    private func caption(_ text: String) -> some View {
        Text(verbatim: text).font(PilotType.label(10.5)).foregroundStyle(style.secondary).lineLimit(1).fixedSize()
    }
}
