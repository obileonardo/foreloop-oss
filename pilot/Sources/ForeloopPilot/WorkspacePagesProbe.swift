import AppKit
import SwiftUI
import ForeloopCore
import GhosttyTerminal

/// Exercise native navigation and the real per-pane relay using disposable processes only.
@MainActor
struct WorkspacePagesProbe {
    typealias Failure = TerminalInteractionProbe.Failure
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    /// Reproducible reference screens with no personal project, terminal history or host name.
    func captureControls(_ capture: (String) throws -> Void) async throws {
        let folder = directory.appendingPathComponent("Orchard")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "Check keyboard focus after switching Spaces.".write(to: folder.appendingPathComponent("Review.md"), atomically: true, encoding: .utf8)
        model.openProject(folder, in: "shell")
        guard let index = model.spaces.firstIndex(where: { $0.id == "codex" }) else { throw Failure("Missing Space") }
        let space = SpaceRuntime(definition: model.spaces[index].definition, resolution: CLIResolution(binaryPath: "/bin/sh"))
        model.spaces[index] = space
        model.selectSpace(id: "codex")
        model.launchPane(in: space, overrideArguments: ["-c", #"printf '\033[2J\033[HOrchard   /   Review\n\n  Check the terminal at minimum width.\n\n› '; exec /bin/sleep 240"#], directory: folder.path)
        try await Task.sleep(for: .milliseconds(900))
        guard let terminal = space.terminalState else { throw Failure("Missing reference terminal") }
        terminal.terminalDidChangeWorkingDirectory("/Projects/Orchard")
        let original = terminal.surface
        for layout in WorkspaceLayout.allCases {
            model.selectLayout(layout)
            model.selectLook(layout == .workstation ? .paperStudio : .midnightGlass)
            window.setContentSize(NSSize(width: 1440, height: 900))
            try await Task.sleep(for: .milliseconds(560))
            func record(_ id: String) async throws {
                try await Task.sleep(for: .milliseconds(420))
                window.displayIfNeeded()
                guard original === space.terminalState?.surface, let content = window.contentView else {
                    throw Failure("Lost reference terminal")
                }
                if let frame = ModalRegistry.frame(in: window), !content.bounds.contains(frame) {
                    throw Failure("Dialog escaped \(layout.name) during \(id)")
                }
                try capture(layout.rawValue + "-" + id)
            }
            let hadInstruments = model.showSidebar
            model.showSidebar = false
            try await record("instruments-off")
            model.showSidebar = hadInstruments
            for section in ForeloopSettings.SectionKind.allCases where section != .profiles {
                model.openSettings(section: section)
                try await record("settings-" + section.rawValue.lowercased())
                model.closeFloatingWindow(.settings)
            }
            for section in LooksInspector.Category.allCases {
                model.lookCategory = section
                model.openFloatingWindow(.looks)
                try await record("looks-" + section.rawValue.lowercased())
                model.closeFloatingWindow(.looks)
            }
            for kind in [FloatingWindowKind.approvals, .exploreAgents] {
                model.openFloatingWindow(kind)
                try await record(kind.rawValue)
                model.closeFloatingWindow(kind)
            }
            model.openCommandPalette()
            try await record("spaces")
            model.workspaceSheet = nil
            window.setContentSize(WorkspaceView.minimumWindowSize)
            try await Task.sleep(for: .milliseconds(320))
            model.openCommandPalette()
            try await record("spaces-compact")
            model.workspaceSheet = nil
        }
    }

    func checkLaunchPreview(capture: (String) throws -> Void) async throws {
        let project = directory.appendingPathComponent("Orchard")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        model.openProject(project, in: "shell")
        var agent = AgentProfile()
        agent.name = "Aster"
        agent.role = "Design review"
        agent.model = "review-2"
        agent.budgetPercent = 20
        agent.instructions = "Review keyboard navigation."
        agent.contextFiles = ["Guide.md"]
        agent.permissions.writeFolders = ["Design"]
        guard let saved = try model.saveAgent(agent) else { throw Failure("Could not save fixture") }
        let ui = ProbeControls(window: window)
        let original = model.spaces.flatMap { $0.panes.map { $0.id } }
        for layout in WorkspaceLayout.allCases {
            model.selectLayout(layout)
            for look in [LookPreset.paperStudio, .midnightGlass] {
                model.selectLook(look)
                for size in [NSSize(width: 1440, height: 900), WorkspaceView.minimumWindowSize] {
                    window.setContentSize(size)
                    model.showWorkspacePage(.agents)
                    try await Task.sleep(for: .milliseconds(380))
                    await ProbeControls.exposeNativeHierarchy()
                    _ = try await ui.visibleFrame("agent.policy")
                    _ = try await ui.visibleFrame("agent.preview")
                    try await ui.press("agent.preview")
                    try await Task.sleep(for: .milliseconds(260))
                    try capture(layout.rawValue + "-" + look.rawValue + "-" + String(Int(size.width)))
                    _ = try await ui.visibleFrame("agent.preview.blocked")
                    _ = try await ui.visibleFrame("agent.preview.channels")
                    try await ui.press("agent.profile")
                    _ = try await ui.visibleFrame("agent.name")
                    model.workspaceSheet = nil
                    try await Task.sleep(for: .milliseconds(180))
                }
            }
        }
        model.showWorkspacePage(.agents)
        await ProbeControls.exposeNativeHierarchy()
        try await ui.press("agent.new")
        try await ui.press("agent.preview")
        _ = try await ui.visibleFrame("agent.preview.save")
        try await ui.press("agent.row.Aster")
        try await ui.press("agent.preview")
        try await ui.press("agent.preview.channels")
        guard model.workspaceSheet == .channels, model.agentRoster.profiles == [saved],
              model.spaces.flatMap({ $0.panes.map { $0.id } }) == original else {
            throw Failure("Preview changed the roster, launched a pane or missed Channels")
        }
        try await checkManagedSession(saved, at: project, capture: capture)
    }

    private func checkManagedSession(_ original: AgentProfile, at project: URL, capture: (String) throws -> Void) async throws {
        guard let space = model.spaces.first(where: { $0.id == original.platformID }),
              let store = model.channelStore else { throw Failure("Missing managed session fixture") }
        let prior = space.resolution
        defer { space.updateResolution(prior) }
        let provider = directory.appendingPathComponent("codex")
        let script = #"""
        #!/bin/sh
        input=$(/bin/cat)
        case "$input" in *"Read the fixture"*"Review keyboard navigation."*"Context check"*) ;; *) exit 9 ;; esac
        printf '%s\n' '{"type":"item.completed","item":{"type":"agent_message","text":"Review complete"}}' '{"type":"turn.completed","usage":{"input_tokens":4,"output_tokens":3}}'
        """#
        try script.write(to: provider, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: provider.path)
        space.updateResolution(.init(binaryPath: provider.path))
        try "Context check".write(to: project.appendingPathComponent("Guide.md"), atomically: true, encoding: .utf8)
        var candidate = original
        candidate.permissions = .init()
        candidate.budgetPercent = nil
        guard let agent = try model.saveAgent(candidate) else { throw Failure("Fixture profile was not saved") }
        let ui = ProbeControls(window: window)
        for allow in [false, true] {
            model.selectLayout(allow ? .roadster : .workstation)
            window.setContentSize(allow ? NSSize(width: 1440, height: 900) : WorkspaceView.minimumWindowSize)
            model.showWorkspacePage(.agents)
            try await Task.sleep(for: .milliseconds(420))
            await ProbeControls.exposeNativeHierarchy()
            try await ui.press("agent.preview")
            guard let editor = try await ui.element("agent.session.task") as? NSTextView else {
                throw Failure("No managed task editor")
            }
            window.makeFirstResponder(editor)
            editor.selectAll(nil)
            editor.insertText("Read the fixture", replacementRange: editor.selectedRange())
            try await Task.sleep(for: .milliseconds(250))
            _ = try await ui.visibleFrame("agent.session.review")
            try capture(allow ? "session-roadster" : "session-workstation")
            let before = model.approvals.first?.id
            try await ui.press("agent.session.review")
            for _ in 0..<80 {
                if model.approvals.first?.id != before { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            guard let item = model.approvals.first, item.id != before, item.state == .pending,
                  case .managedRun(let plan) = item.action, plan.binary == provider.path, plan.agent == agent,
                  plan.prompt.contains("Context check"), plan.prompt.contains("Design review"),
                  plan.arguments.contains("review-2"), try store.runHistory(in: plan.channel).runs.isEmpty else {
                throw Failure("Missing exact single-agent review or premature dispatch")
            }
            model.resolveApproval(item.id, allow: allow)
            if !allow {
                guard try store.runHistory(in: plan.channel).runs.isEmpty else { throw Failure("Decline ran a task") }
                model.closeFloatingWindow(.approvals)
            } else {
                for _ in 0..<100 {
                    if try store.runHistory(in: plan.channel).runs.first?.state == .completed { break }
                    try await Task.sleep(for: .milliseconds(120))
                }
                let runs = try store.runHistory(in: plan.channel).runs
                guard runs.count == 1, runs.first?.reply == "Review complete" else {
                    throw Failure("Expected one approved fixture reply")
                }
            }
        }
    }

    func run(capture: (String) throws -> Void) async throws {
        let root = directory.appendingPathComponent("Orchard")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let ui = ProbeControls(window: window)
        try await checkCoveredTerminal()
        model.openProject(root, in: "shell")
        guard let project = model.projects.entry(at: model.activeProjectPath), let store = model.channelStore else {
            throw Failure("Project is missing")
        }
        for (index, name) in ["Aster", "Iris", "Kit", "Rio"].enumerated() {
            var agent = AgentProfile()
            agent.name = name
            agent.platformID = ["codex", "claude", "antigravity", "codex"][index]
            agent.role = ["Product design", "Review", "Research", "Release"][index]
            if index == 0 {
                agent.instructions = "Review the compact and desktop layouts. Check the selected row, keyboard focus and empty states. Attach a screenshot of any control that clips."
                agent.contextFiles = ["Design/Guidelines.md"]
            }
            agent.portrait = .init(shape: [.diamond, .triangle, .circle, .square][index], eyes: [.bars, .arcs, .loops, .dots][index],
                                   tint: ["#D26FA5", "#8351E6", "#5DCAA1", "#63B9F2"][index])
            if index == 1 { agent.portrait?.person = .beanie }
            if index == 3 { agent.portrait?.person = .crop }
            guard try model.saveAgent(agent) != nil else { throw Failure("Cannot save agent") }
        }
        let members = model.agentRoster.profiles
        let team = try store.create(name: "Design review", for: project, members: Set(members.map(\.id)),
                                    lead: members[0].id, roster: model.agentRoster)
        try store.post("Compare the compact window against our reference.", to: team, roster: model.agentRoster)
        try store.post("@Iris Check keyboard navigation.", to: team, roster: model.agentRoster)
        try store.post("@Kit Find the latest accessibility notes.", to: team, roster: model.agentRoster)
        let tasks = try store.tickets(in: team)
        guard tasks.count == 3, let review = tasks.first(where: { $0.agentID == members[1].id }) else {
            throw Failure("Missing Channel assignment")
        }
        try store.setState(.done, for: review, in: team)
        let hooks = SelectionReplyProbe(model: model, window: window, directory: directory)
        var sources = [(String, TerminalPane)]()
        model.setSpaceAttention(true)
        for id in ["codex", "antigravity", "claude"] {
            guard let index = model.spaces.firstIndex(where: { $0.id == id }) else { throw Failure("Space is missing") }
            let space = SpaceRuntime(definition: model.spaces[index].definition, resolution: CLIResolution(binaryPath: "/bin/sh"))
            model.spaces[index] = space
            model.selectSpace(id: id)
            for number in 0..<(id == "codex" ? 3 : 1) {
                let sample = #"printf '\033[2J\033[H\033[1mOrchard   /   Design review\033[0m\n\n  Review the compact controls.\n  Check focus after changing Spaces.\n  Compare all four layouts at minimum width.\n\n  \033[2mLocal fixture   /   Waiting for input\033[0m\n\n> '; exec /bin/sleep 540"#
                model.launchPane(in: space, overrideArguments: ["-c", sample], directory: project.path, split: number == 1 ? .right : nil)
                try await Task.sleep(for: .milliseconds(220))
                guard let pane = space.activePane, let tab = space.activeTab else { throw Failure("Fixture did not start") }
                pane.state.terminalDidChangeWorkingDirectory("/Projects/Orchard")
                if number == 1 { space.renameSession("Tests", tab: tab.id, pane: pane.id) }
                if number == 0 { sources.append((id, pane)) }
            }
        }
        window.setContentSize(NSSize(width: 1440, height: 900))
        model.selectLayout(.severance)
        try await Task.sleep(for: .milliseconds(520))
        await ProbeControls.exposeNativeHierarchy()
        guard let original = model.activeSpace.terminalState, let surface = original.surface else { throw Failure("Missing surface") }
        let originalSize = original.attachedPlatformView?.bounds.size
        for (id, pane) in sources { try hooks.sendEvents(id, pane: pane, start: true) }
        try await Task.sleep(for: .milliseconds(450))
        model.refreshAttention()
        guard sources.allSatisfy({ $0.1.workers.activity.rows.count == 2 }),
              originalSize == original.attachedPlatformView?.bounds.size else { throw Failure("Duplicate worker strip or missing events") }
        try capture("no-strip")
        try await ui.press("workspace.activity")
        try await checkPage(.agentActivity)
        try capture("all-spaces")
        try await ui.press("activity.clear." + sources[1].1.id.uuidString)
        guard sources.map({ $0.1.workers.activity.rows.count }) == [2, 0, 2] else { throw Failure("Clear escaped its pane") }
        try await ui.press("activity.open." + sources[0].1.id.uuidString)
        guard model.workspaceSheet == nil, model.activeSpace.activePane?.id == sources[0].1.id,
              model.activeSpaceID == "codex" else { throw Failure("Wrong destination pane") }
        model.selectSpace(id: "claude")
        try await Task.sleep(for: .milliseconds(400))
        try await ui.press("workspace.agents")
        try await checkPage(.agents)
        try await ui.press("agent.new")
        try await ui.press("agent.starter.review")
        try await ui.press("portrait.Hexagon")
        try await ui.press(InterfaceLanguage.text("X-ray"))
        try await ui.press("portrait.Wave")
        try await ui.press("portrait.Arcs")
        try await ui.press("portrait.tint.#63B9F2")
        try await enter("Nova", in: "agent.name")
        try capture("new-agent")
        try await ui.press("workspace.channels")
        try await checkPage(.channels)
        try capture("members")
        try await ui.press("channel.new")
        try await enter("Development", in: "channel.name")
        for agent in members { try await ui.press("channel.member." + agent.id.uuidString) }
        try capture("new-channel")
        try await ui.press("workspace.agents")
        try await ui.press(InterfaceLanguage.text("Save Agent"))
        guard let saved = model.agentRoster.profiles.first(where: { $0.name == "Nova" }),
              saved.portrait?.shape == .hexagon, saved.portrait?.person == .wave,
              saved.portrait?.treatment(for: .severance) == .xray,
              saved.portrait?.eyes == .arcs, saved.portrait?.tint == "#63B9F2",
              !saved.role.isEmpty, try AgentRoster.read(from: directory.appendingPathComponent("Agents.json"))
                .profiles.first(where: { $0.id == saved.id }) == saved else {
            throw Failure("The agent draft did not survive switching pages and saving")
        }
        try await ui.press("workspace.channels")
        try await ui.press("channel.create")
        try await Task.sleep(for: .milliseconds(450))
        guard let channel = try store.channels(for: project).first(where: { $0.name == "Development" }),
              try store.members(in: channel).count == 4 else { throw Failure("Channel draft or team was lost") }
        try await ui.press("workspace.project")
        try await checkPage(.projectWork)
        try await enter("Review the split pane labels", in: "work.title")
        try await ui.press("work.save")
        guard let manual = try store.projectTasks(in: project).first, manual.title == "Review the split pane labels",
              manual.state == .pending else { throw Failure("Failed to create a manual project task") }
        try await ui.press("work.check." + manual.id.uuidString)
        guard try store.projectTasks(in: project).first?.state == .done else { throw Failure("Mark done failed") }
        try await ui.press("work.done")
        try capture("completed")
        try await ui.press("work.check." + manual.id.uuidString)
        guard try store.projectTasks(in: project).first?.state == .pending else { throw Failure("Reopen failed") }
        try await ui.press("work.open")
        try store.recordTasks(["Inspect the compact controls and verify keyboard navigation."], in: project, provider: "Codex", state: .review)
        try store.recordTasks(["Check focus after changing Spaces."], in: project, provider: "Claude", state: .working)
        try store.recordTasks(["Save the design review."], in: project, provider: "Antigravity", state: .done)
        try "Orchard".write(to: root.appendingPathComponent("Review.md"), atomically: true, encoding: .utf8)
        let versions = ProjectVersions(storage: directory.appendingPathComponent("Versions"))
        try versions.capture(project: project, reason: .manual)
        try await ui.press("workspace.terminal")
        guard model.workspaceSheet == nil, original.surface === surface else { throw Failure("Terminal was replaced") }
        for layout in WorkspaceLayout.allCases {
            model.selectLayout(layout)
            for look in LookPreset.allCases {
                model.selectLook(look)
                let small = look == .paperStudio
                let size = small ? WorkspaceView.minimumWindowSize : NSSize(width: 1440, height: 900)
                window.setContentSize(size)
                let label = layout.rawValue + "-" + look.rawValue
                try await Task.sleep(for: .milliseconds(390))
                try capture(label)
                try await ui.checkTerminalHeader(model: model, size: size)
                try await ui.press("Layout: " + layout.name)
                try await Task.sleep(for: .milliseconds(250))
                try await ui.checkLayoutList()
                try capture(label + "-picker")
                try await ui.press("layout.option." + layout.rawValue)
                guard !model.showLayoutPopover, model.siloPopover == nil, model.workspaceLayout == layout else {
                    throw Failure("Layout selection failed in " + label)
                }
                try await ui.press("workspace.agents")
                try await checkPage(.agents)
                if look == .midnightGlass {
                    for treatment in AgentProfile.Portrait.Treatment.choices(for: layout) {
                        try portraitProof(layout, treatment: treatment)
                    }
                }
                for shape in AgentProfile.Portrait.Shape.allCases {
                    _ = try await ui.visibleFrame("portrait." + shape.rawValue.capitalized)
                }
                _ = try await ui.visibleFrame("agent.save")
                _ = try await ui.visibleFrame("agent.name")
                try capture(label + "-agents")
                let choices = AgentProfile.Portrait.Treatment.choices(for: layout)
                for item in choices {
                    _ = try await ui.visibleFrame(InterfaceLanguage.text(item.title))
                    try await ui.press(InterfaceLanguage.text(item.title))
                    let first = item.isAnimal ? "portrait.Square" : "portrait.Wave"
                    _ = try await ui.visibleFrame(first)
                    if item.rotates { _ = try await ui.visibleFrame("portrait.turn") }
                }
                guard let dimensional = choices.first(where: { $0.rotates }) else { throw Failure("No rotating portrait") }
                try await ui.press(InterfaceLanguage.text(dimensional.title))
                try await dragPortrait(ui, capture: capture)
                for person in AgentProfile.Portrait.Person.allCases {
                    _ = try await ui.visibleFrame("portrait." + person.rawValue.capitalized)
                }
                try capture(label + "-people")
                if look == .midnightGlass { try await centrePortrait(ui) }
                try await ui.press(InterfaceLanguage.text("Animals"))
                try await ui.press("agent.policy")
                try capture(label + "-policy")
                try await ui.press("agent.profile")
                try await ui.press("workspace.channels")
                try await checkPage(.channels)
                try capture(label + "-channels")
                try await ui.checkTaskBoard(members: members, columns: small ? 2 : 4)
                let composer = try await ui.visibleFrame("channel.composer")
                for task in tasks {
                    let action = try await ui.visibleFrame("channel.state." + task.id.uuidString)
                    guard action.minY > composer.maxY else {
                        throw Failure("Hidden task state in " + label)
                    }
                }
                try await ui.press("workspace.activity")
                try await checkPage(.agentActivity)
                try capture(label + "-activity")
                try await ui.press("workspace.project")
                try await checkPage(.projectWork)
                try capture(label + "-work")
                try await ui.press("work.versions")
                try await Task.sleep(for: .milliseconds(420))
                try capture(label + "-versions")
                try await ui.press("work.tasks")
                try await ui.press("workspace.terminal")
                guard original.surface === surface, model.workspaceSheet == nil else { throw Failure("Surface lost in " + label) }
            }
            try await ui.press("workspace.settings")
            guard model.openWindows.contains(.settings) else { throw Failure("Settings did not open") }
            model.closeFloatingWindow(.settings)
            model.calls.show(model)
            guard model.openWindows.contains(.call) else { throw Failure("Local Call did not open") }
            model.closeFloatingWindow(.call)
        }
        model.selectLayout(.severance)
        window.setContentSize(NSSize(width: 1440, height: 900))
        try await Task.sleep(for: .milliseconds(350))
        try await checkProjectVersions(capture: capture)
        try "Four layouts and three Looks. Four in-window layout options with aligned, nonoverlapping hit targets. Project Work create, complete and reopen. Twenty portrait styles, eight subjects per style, a rotation gesture per layout and Look, a profile reloaded with its style, expression and tint, four-member Channel creation, retained drafts, live Space activity, pane jump, isolated clear, unchanged terminal size and surface, Settings and Local Call. Fixture events only.\n"
            .write(to: directory.appendingPathComponent("pages.txt"), atomically: true, encoding: .utf8)
    }

    /// Use the actual renderer, including small-size simplification. No live profiles.
    private func portraitProof(_ layout: WorkspaceLayout, treatment: AgentProfile.Portrait.Treatment) throws {
        let style = model.workspaceStyle
        let shapes = AgentProfile.Portrait.Shape.allCases
        let faces = shapes.enumerated().map { index, shape -> AgentProfile in
            var profile = AgentProfile()
            profile.portrait = .init(shape: shape, eyes: .dots, blinks: false)
            if !treatment.isAnimal { profile.portrait?.person = AgentProfile.Portrait.Person.allCases[index] }
            profile.portrait?.select(treatment, for: layout)
            return profile
        }
        let sheet = VStack(alignment: .leading, spacing: 26) {
            Text(verbatim: layout.name + "  /  " + InterfaceLanguage.text(treatment.title))
                .font(style.uiFont(size: 22, weight: .semibold))
            HStack(spacing: 14) {
                ForEach(faces) { agent in
                    VStack(spacing: 12) {
                        PortraitDial(agent: agent, style: style, animated: false, side: 140)
                        Text(InterfaceLanguage.text(agent.displayedPortrait.shown(in: layout).person?.subject ?? agent.displayedPortrait.shape.subject))
                            .font(style.uiFont(size: 15, weight: .semibold))
                        if treatment.rotates {
                            HStack(spacing: 4) {
                                ForEach([-1, 1], id: \.self) { direction in
                                    AgentPortrait(portrait: agent.displayedPortrait, style: style, size: 67, plate: false,
                                                  yaw: CGFloat(direction) * 0.76, pitch: CGFloat(direction) * 0.19)
                                }
                            }
                        }
                        ForEach(AgentProfile.Portrait.Eyes.allCases, id: \.self) { eyes in
                            HStack(spacing: 12) {
                                ForEach([44, 32, 24], id: \.self) { size in
                                    var sample: AgentProfile.Portrait {
                                        var copy = agent.displayedPortrait
                                        copy.eyes = eyes
                                        return copy
                                    }
                                    AgentPortrait(portrait: sample, style: style, size: CGFloat(size))
                                }
                            }
                        }
                    }
                }
            }
        }
        .foregroundStyle(style.ink).padding(34).background(style.terminal)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        guard let cg = renderer.cgImage, let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else {
            throw Failure("Missing portrait proof for " + layout.name)
        }
        try data.write(to: directory.appendingPathComponent(layout.rawValue + "-style-" + treatment.rawValue + ".png"))
    }

    private func portraitAngle(_ ui: ProbeControls) async throws -> String {
        let control = try await ui.element("portrait.turn")
        // AppKit exposes an adjustable control's formatted string as AXValueDescription.
        for key in ["accessibilityValueDescription", "accessibilityValue"] where control.responds(to: NSSelectorFromString(key)) {
            let value = control.value(forKey: key)
            if let text = value as? String ?? (value as? NSAttributedString)?.string, !text.isEmpty { return text }
        }
        return ""
    }

    private func centrePortrait(_ ui: ProbeControls) async throws {
        let frame = try await ui.visibleFrame("portrait.turn")
        let centre = window.convertPoint(fromScreen: CGPoint(x: frame.midX, y: frame.midY))
        for count in 1...2 {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(with: type, location: centre, modifierFlags: [],
                                                     timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                     context: nil, eventNumber: 0, clickCount: count, pressure: type == .leftMouseUp ? 0 : 1)
                else { throw Failure("Could not double-click the portrait") }
                window.sendEvent(event)
                try await Task.sleep(for: .milliseconds(40))
            }
        }
        for _ in 0..<10 {
            if try await portraitAngle(ui) == "0° / 0°" { return }
            try await Task.sleep(for: .milliseconds(70))
        }
        throw Failure("Double-click did not centre the portrait in " + model.workspaceLayout.name)
    }

    private func dragPortrait(_ ui: ProbeControls, capture: (String) throws -> Void) async throws {
        if !window.isKeyWindow || !NSApp.isActive {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            for _ in 0..<30 where !window.isKeyWindow || !NSApp.isActive {
                try await Task.sleep(for: .milliseconds(75))
            }
        }
        guard window.isKeyWindow, NSApp.isActive else { throw Failure("Portrait drag needs the key test window") }
        let frame = try await ui.visibleFrame("portrait.turn")
        let start = window.convertPoint(fromScreen: CGPoint(x: frame.midX, y: frame.midY))
        let initial = try await portraitAngle(ui)
        for (index, type) in [NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseDragged, .leftMouseUp].enumerated() {
            let step = CGFloat(min(index, 2))
            let end = CGPoint(x: start.x + step * 19, y: start.y - step * 5)
            guard let event = NSEvent.mouseEvent(with: type, location: end, modifierFlags: [],
                                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                context: nil, eventNumber: index, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) else {
                throw Failure("Could not create a drag event")
            }
            window.sendEvent(event)
            try await Task.sleep(for: .milliseconds(90))
        }
        var turned = try await portraitAngle(ui)
        for _ in 0..<10 where initial == turned {
            try await Task.sleep(for: .milliseconds(70))
            turned = try await portraitAngle(ui)
        }
        guard !initial.isEmpty, initial != turned else {
            try capture("turn-debug")
            throw Failure("Portrait did not turn in \(model.workspaceLayout) at \(start) [\(initial)] to [\(turned)]")
        }
    }

    /// A page rests the terminal it covers. What the terminal prints meanwhile is there when the page closes.
    private func checkCoveredTerminal() async throws {
        guard let pane = model.activeSpace.activePane, let view = pane.state.attachedPlatformView as? ForeloopTerminalView,
              pane.state.paste(text: "sleep 1; echo printed-under-the-page") else { throw Failure("Missing terminal") }
        _ = pane.state.sendKey(.enter)
        model.showWorkspacePage(.agents)
        try await Task.sleep(for: .seconds(2))
        func printed() -> Bool { view.screenRows?()?.rows.contains { $0.trimmingCharacters(in: .whitespaces) == "printed-under-the-page" } == true }
        guard !pane.state.isSurfaceVisible, printed() else { throw Failure("Covered terminal: drawing \(pane.state.isSurfaceVisible), output \(printed())") }
        model.workspaceSheet = nil
        guard pane.state.isSurfaceVisible, printed() else { throw Failure("The terminal stayed at rest after the page closed") }
    }

    func checkPage(_ page: WorkspaceSheet) async throws {
        try await Task.sleep(for: .milliseconds(240))
        guard model.workspaceSheet == page, window.openModal == nil else { throw Failure("Expected full workspace " + page.rawValue) }
    }

    func enter(_ text: String, in id: String) async throws {
        let field = try await ProbeControls(window: window).element(id)
        guard field.responds(to: NSSelectorFromString("accessibilityFrame")),
              let rect = (field.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue,
              !rect.isEmpty else { throw Failure("Missing field " + id) }
        let point = window.convertPoint(fromScreen: .init(x: rect.midX, y: rect.midY))
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else {
                throw Failure("Cannot click " + id)
            }
            window.sendEvent(event)
        }
        try await Task.sleep(for: .milliseconds(100))
        guard let editor = window.firstResponder as? NSTextView, editor.isFieldEditor else {
            throw Failure("Missing text editor " + id + " at \(point)")
        }
        editor.selectAll(nil)
        editor.insertText(text, replacementRange: editor.selectedRange())
        guard editor.string == text else { throw Failure("Could not type in " + id) }
        try await Task.sleep(for: .milliseconds(210))
    }
}
