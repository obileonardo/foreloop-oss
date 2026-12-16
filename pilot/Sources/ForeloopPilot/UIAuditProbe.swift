import AppKit
import ForeloopCore
import GhosttyTerminal
import SwiftUI

/// Draws a probe's windows at two pixels a point and at any size, whatever display is attached, so captures compare
/// with earlier ones.
@MainActor
enum ProbeDisplay {
    /// Someone may be using the Mac while a check runs. Every window of a background check, whatever opens it, goes
    /// under all the windows on screen and ignores the pointer, and nothing in it can bring the app forward.
    /// Captures are drawn from the view, so they need neither the front nor the screen.
    static func stayBehind() {
        let show: [Selector] = [#selector(NSWindow.orderFront(_:)), #selector(NSWindow.makeKeyAndOrderFront(_:)),
                                #selector(NSWindow.orderFrontRegardless)]
        for selector in show {
            guard let method = class_getInstanceMethod(NSWindow.self, selector) else { continue }
            let under: @convention(block) (NSWindow, Any?) -> Void = { window, _ in
                window.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)
                window.ignoresMouseEvents = true
                window.orderBack(nil)
            }
            method_setImplementation(method, imp_implementationWithBlock(under))
        }
        for name in ["activateIgnoringOtherApps:", "activate"] {
            guard let method = class_getInstanceMethod(NSApplication.self, NSSelectorFromString(name)) else { continue }
            let ignore: @convention(block) (AnyObject, Bool) -> Void = { _, _ in }
            method_setImplementation(method, imp_implementationWithBlock(ignore))
        }
    }

    static func drawAtTwoX() {
        for type in [NSWindow.self, NSScreen.self] as [AnyClass] {
            guard let method = class_getInstanceMethod(type, NSSelectorFromString("backingScaleFactor")) else { continue }
            let two: @convention(block) (AnyObject) -> CGFloat = { _ in 2 }
            method_setImplementation(method, imp_implementationWithBlock(two))
        }
        // A full-size window keeps its size on a smaller display.
        if let method = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.constrainFrameRect(_:to:))) {
            let free: @convention(block) (AnyObject, NSRect, NSScreen?) -> NSRect = { _, frame, _ in frame }
            method_setImplementation(method, imp_implementationWithBlock(free))
        }
    }
}

/// Photographs every main screen in every layout at the three sizes people use, with the terminal's grid and a list of
/// the controls VoiceOver can reach, so a change to the chrome can be compared before and after. Fixture data only.
/// `--probe-ui-audit` walks everything; `--ui-audit-terminal` stops at the terminal and the four pages' bars;
/// `--ui-audit-layout <name>` keeps to one layout. `--ui-audit-steps <page:control:control,…>` opens each page at the
/// default and smallest sizes and presses the named controls in turn, for a screen that is being worked on.
/// `--ui-audit-motion` photographs a menu, a window and a question several times as each opens and closes, at 1/24 speed.
/// `--ui-audit-agents <none|one|many>` changes how many agents are saved.
@MainActor
struct UIAuditProbe {
    typealias Failure = TerminalInteractionProbe.Failure
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    /// Elvis's window on a 2560 x 1440 desktop, the default window and the smallest one.
    static let sizes: [(name: String, size: NSSize)] = [
        ("full", NSSize(width: 2510, height: 1368)),
        ("desktop", NSSize(width: 1440, height: 900)),
        ("minimum", WorkspaceView.minimumWindowSize),
    ]

    func run(capture: (String) throws -> Void) async throws {
        let arguments = ProcessInfo.processInfo.arguments
        let only = arguments.firstIndex(of: "--ui-audit-layout").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        let terminalOnly = arguments.contains("--ui-audit-terminal")
        let chosenLook = arguments.firstIndex(of: "--ui-audit-look").flatMap { arguments.indices.contains($0 + 1) ? LookPreset(rawValue: arguments[$0 + 1]) : nil }
        try await prepare()
        var grid = ["layout\tlook\tsize\tstate\tcolumns\trows\tterminal width\tterminal height"]
        func record(_ layout: WorkspaceLayout, _ size: String, _ state: String) async throws {
            try await Task.sleep(for: .milliseconds(420))
            let name = [layout.rawValue, size, state].joined(separator: "-")
            window.displayIfNeeded()
            try capture(name)
            try controls().write(to: directory.appendingPathComponent(name + ".tsv"), atomically: true, encoding: .utf8)
            if state.hasPrefix("terminal"), let pane = model.activeSpace.terminalState, let cells = pane.surfaceSize {
                let view = pane.attachedPlatformView?.bounds.size ?? .zero
                grid.append([layout.rawValue, model.look.preset.rawValue, size, state, "\(cells.columns)", "\(cells.rows)",
                             "\(Int(view.width))", "\(Int(view.height))"].joined(separator: "\t"))
                try grid.joined(separator: "\n").write(to: directory.appendingPathComponent("grid.tsv"), atomically: true, encoding: .utf8)
            }
        }
        if arguments.contains("--ui-audit-steps") { try await prepareDialogs() }
        if let steps = arguments.firstIndex(of: "--ui-audit-steps").flatMap({ arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }) {
            for layout in WorkspaceLayout.allCases where only == nil || only == layout.rawValue {
                model.selectLayout(layout)
                model.selectLook(chosenLook ?? (layout == .workstation ? .paperStudio : .midnightGlass))
                for (name, size) in Self.sizes.dropFirst(arguments.contains("--ui-audit-full") ? 0 : 1) {
                    window.setContentSize(size)
                    for step in steps.split(separator: ",") {
                        var parts = step.split(separator: ":").map(String.init)
                        if let sheet = WorkspaceSheet(rawValue: parts[0]) { open(sheet) }
                        else if parts[0] == "tools" { model.openTools() }
                        else if parts[0] == "overview" { model.toggleSpaceOverview() }
                        else if parts[0] == "confirm" {
                            _ = model.ask(WorkspaceConfirmation(title: "Quit Foreloop?", message: InterfaceLanguage.format("Quitting will end %@.", "Codex"), confirmTitle: "Quit", confirm: {}))
                        } else if let window = FloatingWindowKind(rawValue: parts[0]) {
                            if window == .settings { model.openSettings() } else if window == .files { model.browseProjectFiles() } else { model.openFloatingWindow(window) }
                            // A section shares its name with other controls, so it is chosen here and not pressed.
                            let place = parts.count > 1 ? parts[1] : ""
                            if window == .settings, let section = ForeloopSettings.SectionKind(rawValue: place) {
                                model.settingsSection = section
                                parts.remove(at: 1)
                            } else if window == .looks, let category = LooksInspector.Category(rawValue: place) {
                                model.lookCategory = category
                                parts.remove(at: 1)
                            }
                        }
                        try await Task.sleep(for: .milliseconds(350))
                        await ProbeControls.exposeNativeHierarchy()
                        for control in parts.dropFirst() {
                            try await ProbeControls(window: window).press(control)
                            try await Task.sleep(for: .milliseconds(250))
                        }
                        try await record(layout, name, step.replacingOccurrences(of: ":", with: "+"))
                        while model.sessionSummaries.current != nil { model.sessionSummaries.advance(cancel: false) }
                        if let question = model.confirmation { model.answerConfirmation(question.id, allow: false) }
                        model.workspaceSheet = nil
                        if model.showSpaceOverview { model.closeSpaceOverview() }
                        for kind in FloatingWindowKind.allCases { model.closeFloatingWindow(kind) }
                    }
                }
            }
            return
        }
        if arguments.contains("--ui-audit-motion") {
            try await recordMotion(only: only)
            return
        }
        if arguments.contains("--ui-audit-tabs") {
            // Tabs at their worst: three with a given name, then twelve, with the Sessions list and an empty Space.
            let space = model.activeSpace
            for count in [3, 12] {
                while space.tabs.count < count {
                    model.launchPane(in: space, overrideArguments: ["-c", space.tabs.count == 4 ? "printf '\\033]0;npm run dev\\007'; exec /bin/sleep 900" : "exec /bin/sleep 900"], directory: model.activeProjectPath)
                    try await Task.sleep(for: .milliseconds(250))
                }
                space.renameSession("Release notes for the spring harvest", tab: space.tabs[1].id, pane: nil)
                space.renameSession("Tests", tab: space.tabs[2].id, pane: nil)
                for layout in WorkspaceLayout.allCases where only == nil || only == layout.rawValue {
                    model.selectLayout(layout)
                    model.selectLook(chosenLook ?? (layout == .workstation ? .paperStudio : .midnightGlass))
                    for (name, size) in Self.sizes.dropFirst() {
                        window.setContentSize(size)
                        model.showSidebar = true
                        try await record(layout, name, "tabs-\(count)")
                        guard count == 12 else { continue }
                        BuildVariant.preferences.set(true, forKey: "sessions.visible")
                        try await record(layout, name, "sessions")
                        BuildVariant.preferences.set(false, forKey: "sessions.visible")
                        model.toggleSpaceOverview()
                        try await record(layout, name, "overview")
                        model.closeSpaceOverview()
                        model.selectSpace(id: "claude")
                        try await record(layout, name, "empty-space")
                        model.selectSpace(id: "shell")
                        try await record(layout, name, "shell")
                        model.selectSpace(id: "codex")
                    }
                }
            }
            return
        }
        for layout in WorkspaceLayout.allCases where only == nil || only == layout.rawValue {
            model.selectLayout(layout)
            model.selectLook(chosenLook ?? (layout == .workstation ? .paperStudio : .midnightGlass))
            for (name, size) in Self.sizes {
                window.setContentSize(size)
                window.setFrameOrigin(window.screen.map { NSPoint(x: $0.visibleFrame.minX, y: $0.visibleFrame.minY) } ?? .zero)
                model.showSidebar = true
                model.showInlineMeters = false
                try await Task.sleep(for: .milliseconds(500))
                guard window.contentView?.bounds.size == size else {
                    throw Failure("Window is \(String(describing: window.contentView?.bounds.size)), expected \(size)")
                }
                await ProbeControls.exposeNativeHierarchy()
                try await record(layout, name, "terminal")
                model.toggleInstruments()
                try await record(layout, name, "terminal-instruments-changed")
                model.toggleInstruments()
                model.showWorkspacePage(.agents)
                try await record(layout, name, "agents")
                if name == "desktop", !terminalOnly {
                    for page in [WorkspaceSheet.channels, .projectWork, .agentActivity] {
                        model.showWorkspacePage(page)
                        try await record(layout, name, page.rawValue)
                    }
                }
                model.workspaceSheet = nil
                guard name != "full", !terminalOnly else { continue }
                for kind in FloatingWindowKind.allCases where kind != .files && (name == "desktop" || kind != .approvals) {
                    if kind == .settings { model.openSettings() } else { model.openFloatingWindow(kind) }
                    try await record(layout, name, kind.rawValue)
                    model.closeFloatingWindow(kind)
                }
                model.openCommandPalette()
                try await record(layout, name, "palette")
                model.workspaceSheet = nil
                let question = WorkspaceConfirmation(title: "Quit Foreloop?", message: InterfaceLanguage.format("Quitting will end %@.", "Codex"),
                                                     confirmTitle: "Quit", confirm: {}, cancel: {})
                _ = model.ask(question)
                try await record(layout, name, "confirm")
                model.answerConfirmation(question.id, allow: false)
                guard name == "desktop" else { continue }
                model.toggleSpaceOverview()
                try await record(layout, name, "overview")
                model.toggleSpaceOverview()
                model.selectSpace(id: "claude")
                try await record(layout, name, "empty-space")
                model.selectSpace(id: "codex")
                for mode in [WorkspaceMode.classic, .focus] {
                    model.setWorkspaceMode(mode)
                    try await record(layout, name, "terminal-mode-" + mode.rawValue)
                }
                model.setWorkspaceMode(.studio)
            }
        }
        if only == nil, !terminalOnly {
            window.setContentSize(Self.sizes[1].size)
            for layout in WorkspaceLayout.allCases {
                model.selectLayout(layout)
                for look in LookPreset.allCases {
                    model.selectLook(look)
                    try await record(layout, "desktop", "look-" + look.rawValue)
                }
            }
        }
    }

    /// The milliseconds since the surface was asked for end each file's name.
    private func recordMotion(only: String?) async throws {
        guard let content = window.contentView else { throw Failure("No window") }
        let question = { WorkspaceConfirmation(title: "Quit Foreloop?", message: InterfaceLanguage.format("Quitting will end %@.", "Codex"), confirmTitle: "Quit", confirm: {}, cancel: {}) }
        for layout in WorkspaceLayout.allCases where only == nil || only == layout.rawValue {
            model.selectLayout(layout)
            model.selectLook(layout == .workstation ? .paperStudio : .midnightGlass)
            window.setContentSize(Self.sizes[1].size)
            let surfaces: [(String, () -> Void, () -> Void)] = [
                ("menu", { if layout == .silo { model.siloPopover = .layout } else { model.showLayoutPopover = true } },
                 { model.siloPopover = nil; model.showLayoutPopover = false }),
                ("window", { model.openFloatingWindow(.looks) }, { model.closeFloatingWindow(.looks) }),
                ("question", { _ = model.ask(question()) }, { if let id = model.confirmation?.id { model.answerConfirmation(id, allow: false) } }),
                ("palette", { model.openCommandPalette() }, { model.workspaceSheet = nil }),
            ]
            for (name, open, close) in surfaces {
                for (state, change) in [("open", open), ("close", close)] {
                    // Long enough for the slowed movement before this one to finish.
                    try await Task.sleep(for: .seconds(state == "close" ? 6 : 1))
                    var frames: [(Int, NSBitmapImageRep)] = []
                    let start = ContinuousClock.now
                    change()
                    for _ in 0..<9 {
                        try await Task.sleep(for: .milliseconds(18))
                        let elapsed = start.duration(to: .now)
                        guard let frame = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { throw Failure("No frame") }
                        content.cacheDisplay(in: content.bounds, to: frame)
                        frames.append((Int(elapsed / .milliseconds(1)), frame))
                    }
                    // A covered window may lose its terminal's drawing, which is not a fault of the surface above it.
                    print("motion \(layout.rawValue) \(name) \(state): \(window.occlusionState.contains(.visible) ? "visible" : "covered")")
                    // Written afterwards, so saving one frame never delays the next.
                    for (time, frame) in frames {
                        let file = "motion-\(layout.rawValue)-\(name)-\(state)-" + String(format: "%03d", time) + ".png"
                        try frame.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent(file))
                    }
                }
            }
        }
    }

    /// Opens a dialog the way its own command does, with what it needs to have something to show.
    private func open(_ sheet: WorkspaceSheet) {
        switch sheet {
        case let page where page.isPage: model.showWorkspacePage(page)
        case .projectContext, .projectMemory, .projectOverview, .projectTimeline, .projectTranscripts: model.inspectProject(sheet)
        case .handoff: model.showProjectHandoff()
        case .commandPalette: model.openCommandPalette()
        case .installCLI: if let missing = model.spaces.first(where: { !$0.resolution.isInstalled && model.installPlan(for: $0.id) != nil }) { model.requestInstall(spaceID: missing.id) }
        case .platformAccounts: model.showPlatformAccounts()
        case .mcpInventory: model.showMCPInventory()
        case .sessionSummary:
            model.sessionSummaries.enqueue(model.summaryOffers(model.activeSpace.panes, in: model.activeSpace), closed: nil, finish: {}, cancel: nil)
            model.presentNextSummary()
        case .commandCardDelivery:
            let folder = directory.appendingPathComponent("Orchard").path
            var parser = CommandOutputParser(nonce: "audit")
            func mark(_ text: String) -> String { "\u{1B}_FLCARD;audit;" + text + "\u{1B}\\" }
            let command = Data((folder + "\0swift test").utf8).base64EncodedString()
            let cards = parser.accept(Data((mark("B;" + command) + "Test run with 366 tests passed after 12.4 seconds.\n" + mark("D;0")).utf8))
            if let card = cards.first {
                model.reviewCommandCard(card, for: CommandCardTarget(spaceID: "codex", tabID: UUID(), id: UUID(), processID: 0, directory: folder, label: "Codex · Tab 1 · Pane 1"))
            }
        default: model.workspaceSheet = sheet
        }
    }

    /// Files for the dialogs to read, all inside the probe's own folder: nothing of the person's is shown or touched.
    private func prepareDialogs() async throws {
        let home = directory.appendingPathComponent("Home", isDirectory: true)
        let root = directory.appendingPathComponent("Orchard", isDirectory: true)
        let files = [
            (home, ".claude.json", #"{"mcpServers":{"design-docs":{"type":"http","url":"https://docs.example.test/mcp"},"tickets":{"type":"http","url":"https://tickets.example.test/mcp"}}}"#),
            (home, ".codex/config.toml", "[mcp_servers.design-docs]\nurl = \"https://docs.example.test/mcp\"\nenabled_tools = [\"read_documents\"]\n"),
            (home, ".gemini/settings.json", #"{"mcpServers":{"a-server-with-a-very-long-name-for-release-notes":{"httpUrl":"https://docs.example.test/mcp","enabled":false}}}"#),
            (home, ".agents/skills/interface-review/SKILL.md", "---\nname: interface-review\ndescription: Compare a screen with its reference, measure the gaps and list what differs.\n---\n\n# Interface review\n\nOpen both at the same size. Measure before you judge.\n"),
            (home, ".claude/skills/release-notes/SKILL.md", "---\nname: release-notes\ndescription: Write the notes for a release from its merged work.\n---\n\n# Release notes\n"),
            (root, "AGENTS.md", "# Orchard\n\nRun the tests before you say a change is done.\n"),
            (root, "README.md", "# Orchard\n\nA small project used to photograph Foreloop.\n"),
            (root, "docs/NOW.md", "# Now\n\nThe compact window is being checked against its reference.\n"),
        ]
        for (folder, path, text) in files {
            let file = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        model.skillHome = home
        _ = try ProjectMemory.add(title: "Use the compact grid below 1200 points", body: "One threshold, so a resize changes every part at once.", to: root)
        _ = try ProjectMemory.add(title: "Why the Space bar keeps its names", body: "Six marks without names were guessed wrong in the first test.", to: root)
        if let history = model.shellHistoryURL {
            for command in ["swift test", "git status --short", "make bundle VARIANT=test", "find . -name '*.swift' -newer build/last-run -print | xargs grep -n 'a very long command that does not fit on one line'"] {
                if let entry = ShellHistory.entry(command: command, project: root.path, directory: root.path) { try ShellHistory.append(entry, to: history) }
            }
        }
    }

    /// Orchard, one running Codex Space, four agents and a Channel with work in it.
    private func prepare() async throws {
        let root = directory.appendingPathComponent("Orchard")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        model.openProject(root, in: "shell")
        guard let project = model.projects.entry(at: model.activeProjectPath), let store = model.channelStore,
              let index = model.spaces.firstIndex(where: { $0.id == "codex" }) else { throw Failure("Fixture is missing") }
        let arguments = ProcessInfo.processInfo.arguments
        let crowd = arguments.firstIndex(of: "--ui-audit-agents").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        var names = ["Aster", "Iris", "Kit", "Rio"]
        if crowd == "none" { names = [] }
        if crowd == "one" { names = ["Aster"] }
        if crowd == "many" {
            names += ["Maximiliana von Hohenberg-Lichtenstein", "Q", "陈晓明", "Release and regression manager for every platform"]
                + (1...18).map { "Reviewer \($0)" }
        }
        for (index, name) in names.enumerated() {
            var agent = AgentProfile()
            agent.name = name
            agent.platformID = ["codex", "claude", "antigravity", "codex"][index % 4]
            agent.role = ["Product design", "Review", "Research", "Release"][index % 4]
            var face = AgentProfile.Portrait(shape: AgentProfile.Portrait.Shape.allCases[index % 8], eyes: AgentProfile.Portrait.Eyes.allCases[index % 4])
            if index < 4 { face = AgentProfile.Portrait(shape: [.square, .triangle, .star, .circle][index], eyes: [.dots, .bars, .loops, .arcs][index]) }
            if index % 2 == 1 { face.person = index < 4 ? [.bob, .beard][index / 2] : AgentProfile.Portrait.Person.allCases[index % 8] }
            agent.portrait = face
            if index == 0 { agent.instructions = "Review the compact and desktop layouts. Check the selected row, keyboard focus and empty states." }
            guard try model.saveAgent(agent) != nil else { throw Failure("Cannot save agent") }
        }
        let members = model.agentRoster.profiles
        if let first = members.first {
            let team = try store.create(name: "Design review", for: project, members: Set(members.map(\.id)), lead: first.id, roster: model.agentRoster)
            try store.post("Compare the compact window against our reference.", to: team, roster: model.agentRoster)
            if members.count > 1 { try store.post("@Iris Check keyboard navigation.", to: team, roster: model.agentRoster) }
            try store.recordTasks(["Inspect the compact controls and verify keyboard navigation."], in: project, provider: "Codex", state: .review)
            try store.recordTasks(["Check focus after changing Spaces."], in: project, provider: "Claude", state: .working)
            if arguments.contains("--ui-audit-busy") { try await work(in: team, members: members, store: store, project: project) }
        }
        let space = SpaceRuntime(definition: model.spaces[index].definition, resolution: CLIResolution(binaryPath: "/bin/sh"))
        model.spaces[index] = space
        model.selectSpace(id: "codex")
        let screen = #"printf '\033[2J\033[H\033[1mOrchard   /   Design review\033[0m\n\n  Review the compact controls.\n  Check focus after changing Spaces.\n  Compare all four layouts at minimum width.\n\n  \033[2mWaiting for input\033[0m\n\n> '; exec /bin/sleep 900"#
        model.launchPane(in: space, overrideArguments: ["-c", screen], directory: project.path)
        try await Task.sleep(for: .milliseconds(900))
        guard let terminal = space.terminalState else { throw Failure("Fixture did not start") }
        terminal.terminalDidChangeWorkingDirectory("/Projects/Orchard")
    }

    /// A Channel that has been used: one finished run with its answer and what it cost, one that failed, one running,
    /// claimed files, notes, a message waiting, and two checkpoints to go back to.
    private func work(in team: ChannelStore.Channel, members: [AgentProfile], store: ChannelStore, project: RegisteredProject) async throws {
        let root = URL(fileURLWithPath: project.path, isDirectory: true)
        try git(["init", "--quiet", "--template=", "--initial-branch=main"], in: root)
        try git(["commit", "--quiet", "--allow-empty", "--message=Start"], in: root)
        for (number, agent) in members.prefix(3).enumerated() {
            let checkout = directory.appendingPathComponent("Orchard-" + agent.name.lowercased(), isDirectory: true)
            let branch = ["compact-window", "keyboard-focus", "release/a-long-branch-name-for-the-compact-window"][number]
            try git(["worktree", "add", "--quiet", "-b", branch, checkout.path], in: root)
            try store.recordWorktree(for: agent.id, folder: checkout, branch: branch, in: team)
        }
        try store.post("@Kit Find out how other terminals keep the selected tab in view when twelve are open, and write down what each one does.", to: team, roster: model.agentRoster)
        try store.addNote("The compact window is done. Keyboard focus is next.", replyingTo: nil, in: team)
        for (path, agent) in [("Sources/Window/CompactLayout.swift", members[0]), ("Sources/Focus/a/very/long/path/that/does/not/fit/KeyboardNavigation.swift", members[1])] {
            try store.claim(path, for: agent.id, in: team)
        }
        let answer = #"{"type":"item.completed","item":{"id":"1","type":"agent_message","text":"The compact window matches the reference. Two gaps were 10 points where the reference has 12, and both are fixed."}}"# + "\n"
            + #"{"type":"turn.completed","usage":{"input_tokens":18240,"cached_input_tokens":12032,"output_tokens":942}}"# + "\n"
        for ticket in try store.tickets(in: team) {
            guard let worktree = try store.worktrees(in: team).first(where: { $0.agentID == ticket.agentID }) else { continue }
            let run = UUID()
            try store.beginRun(run, ticket: ticket, worktree: worktree, in: team)
            if ticket.agentID == members[0].id {
                try store.finishRun(run, in: team, result: ManagedChannelResult.decodeCodexEvents(Data(answer.utf8)))
                try store.setState(.done, for: ticket, in: team)
                if members.count > 1 { try? store.sendRunResult(run, to: members[1].id, in: team) }
            } else if ticket.agentID == members[1].id {
                try store.finishRun(run, in: team, result: nil)
            }
        }
        if let storage = model.terminalSettingsURL?.deletingLastPathComponent().appendingPathComponent("Versions", isDirectory: true) {
            let versions = ProjectVersions(storage: storage)
            for text in ["First draft.\n", "Second draft, with the compact window.\n"] {
                try text.write(to: root.appendingPathComponent("NOTES.md"), atomically: true, encoding: .utf8)
                _ = try versions.capture(project: project, reason: .manual)
            }
            try "Third draft.\n".write(to: root.appendingPathComponent("NOTES.md"), atomically: true, encoding: .utf8)
        }
    }

    /// Runs assigned to a worktree need a real one, so the fixture keeps its own small repository in the probe folder.
    private func git(_ arguments: [String], in folder: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", folder.path, "-c", "user.name=Foreloop", "-c", "user.email=probe@example.invalid", "-c", "commit.gpgsign=false"] + arguments
        process.environment = ["GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1", "PATH": "/usr/bin:/bin"]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure("Fixture repository: git " + (arguments.first ?? "")) }
    }

    // MARK: Accessibility

    /// One line per control: role, name, identifier, help, state and its frame measured from the window's top left.
    private func controls() -> String {
        var lines = ["role\tname\tid\thelp\tselected\tx\ty\twidth\theight"]
        var seen = Set<ObjectIdentifier>()
        func value(_ node: NSObject, _ key: String) -> Any? {
            node.responds(to: NSSelectorFromString(key)) ? node.value(forKey: key) : nil
        }
        func text(_ node: NSObject, _ key: String) -> String {
            let raw = value(node, key)
            return (raw as? String ?? (raw as? NSAttributedString)?.string ?? "")
                .replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ")
        }
        func walk(_ node: NSObject) {
            guard seen.count < 6_000, seen.insert(ObjectIdentifier(node)).inserted, !(node is ForeloopTerminalView) else { return }
            let role = text(node, "accessibilityRole")
            if ["AXButton", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton", "AXTextField", "AXSlider",
                "AXStaticText", "AXImage", "AXLink"].contains(role),
               let frame = (value(node, "accessibilityFrame") as? NSValue)?.rectValue {
                var name = text(node, "accessibilityLabel")
                if name.isEmpty { name = text(node, "accessibilityTitle") }
                if name.isEmpty { name = text(node, "accessibilityValue") }
                let selected = (value(node, "isAccessibilitySelected") as? Bool) == true
                lines.append([role, name, text(node, "accessibilityIdentifier"), text(node, "accessibilityHelp"), selected ? "yes" : "",
                              "\(Int((frame.minX - window.frame.minX).rounded()))", "\(Int((window.frame.maxY - frame.maxY).rounded()))",
                              "\(Int(frame.width.rounded()))", "\(Int(frame.height.rounded()))"].joined(separator: "\t"))
            }
            var children = value(node, "accessibilityChildren") as? [NSObject] ?? []
            if children.isEmpty { children = value(node, "accessibilityChildrenInNavigationOrder") as? [NSObject] ?? [] }
            if let view = node as? NSView { children += view.subviews }
            children.forEach(walk)
        }
        if let content = window.contentView { walk(content) }
        return lines.joined(separator: "\n")
    }
}
