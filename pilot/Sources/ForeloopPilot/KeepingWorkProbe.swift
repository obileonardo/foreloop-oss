import AppKit
import ForeloopCore
import GhosttyTerminal

extension WorkspacePagesProbe {
    /// Ended programs, closing, and text that is not saved yet, driven in the real window with local stand-ins only.
    func checkKeepingWork(capture: (String) throws -> Void) async throws {
        let root = directory.appendingPathComponent("Orchard")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        window.setContentSize(NSSize(width: 1440, height: 900))
        model.selectLayout(.workstation)
        model.openProject(root, in: "shell")
        var notes: [String] = []
        try await checkEnded(root, capture: capture, notes: &notes)
        try await checkClosing(root, capture: capture, notes: &notes)
        if !CommandLine.arguments.contains("--probe-stress-close") {
            try await checkDrafts(capture: capture, notes: &notes)
            try await checkPortraits(capture: capture, notes: &notes)
        }
        try notes.joined(separator: "\n").appending("\n")
            .write(to: directory.appendingPathComponent("keeping-work.txt"), atomically: true, encoding: .utf8)
    }

    private func until(_ problem: String, _ ready: () -> Bool) async throws {
        for _ in 0..<160 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw Failure(problem)
    }

    private func standIn(_ id: String) throws -> SpaceRuntime {
        guard let index = model.spaces.firstIndex(where: { $0.id == id }) else { throw Failure("Missing Space " + id) }
        let space = SpaceRuntime(definition: model.spaces[index].definition, resolution: CLIResolution(binaryPath: "/bin/sh"))
        model.spaces[index] = space
        model.selectSpace(id: id)
        return space
    }

    private func checkEnded(_ root: URL, capture: (String) throws -> Void, notes: inout [String]) async throws {
        let codex = try standIn("codex")
        model.launchPane(in: codex, overrideArguments: ["-c", "printf 'Waiting for you.\\n'; read -r line; exit 0"], directory: root.path)
        try await until("A running agent did not read Running") { codex.terminalStatus == .open && model.quitInventory().agents.count == 1 }
        guard let running = codex.terminalState, running.paste(text: "done"), running.sendKey(.enter) else { throw Failure("No stand-in input") }
        try await until("An agent that ended still reads " + codex.terminalStatus.label) { codex.terminalStatus == .finished }
        guard !codex.isRunning, model.quitInventory().agents.isEmpty else { throw Failure("An ended agent still counts as live work") }
        try await Task.sleep(for: .milliseconds(500))
        try capture("agent-finished")
        model.launchPane(in: codex, overrideArguments: ["-c", "printf 'Cannot reach the service.\\n'; exit 3"], directory: root.path)
        try await until("An agent that failed reads " + codex.terminalStatus.label) { codex.terminalStatus == .failed }
        try await Task.sleep(for: .milliseconds(500))
        try capture("agent-failed")

        // Port 1 on this Mac refuses at once, so nothing leaves it.
        guard let host = SSHHost("127.0.0.1:1"), model.connectSSH(host) else { throw Failure("SSH did not start") }
        let shell = model.activeSpace
        try await until("A refused SSH session reads " + shell.terminalStatus.label) { shell.terminalStatus == .failed }
        try await Task.sleep(for: .milliseconds(500))
        try capture("ssh-refused")
        notes.append("An ended agent read Finished, one with status 3 and a refused SSH session read Failed, and none counted as live work.")
        guard let refused = shell.activeTabID else { throw Failure("No SSH tab") }
        model.closeTab(refused)
        guard model.confirmation == nil, !shell.tabs.contains(where: { $0.id == refused }) else { throw Failure("An ended SSH tab asked before closing") }
    }

    private func checkClosing(_ root: URL, capture: (String) throws -> Void, notes: inout [String]) async throws {
        model.selectSpace(id: "shell")
        let shell = model.activeSpace
        func open() async throws -> (tab: UUID, pane: TerminalPane) {
            model.launchPane(in: shell, directory: root.path)
            guard let tab = shell.activeTabID, let pane = shell.activePane else { throw Failure("No Shell tab") }
            try await until("The Shell did not reach its prompt") { pane.atPrompt }
            return (tab, pane)
        }
        func requestClose(_ id: UUID, _ description: String) async throws {
            let start = ContinuousClock.now
            model.closeTab(id)
            try await until("Close never resolved for " + description) {
                model.confirmation != nil || !shell.tabs.contains { $0.id == id }
            }
            notes.append(description + " close resolved in " + String(describing: start.duration(to: .now)))
        }
        if CommandLine.arguments.contains("--probe-stress-close") {
            func series() async throws {
                for _ in 0..<12 {
                    let next = try await open()
                    try await requestClose(next.tab, "Immediate")
                    guard model.confirmation == nil else { throw Failure("Unexpected idle close warning") }
                }
            }
            try await series()
            let active = try await open()
            guard active.pane.state.paste(text: "/bin/sleep 90"), active.pane.state.sendKey(.enter) else { throw Failure("No Shell input") }
            try await until("Missing foreground sleep") { model.runningWork(in: [active.pane], of: shell).first?.name == "“sleep 90”" }
            try await series()
            try await requestClose(active.tab, "Foreground job")
            guard let question = model.confirmation, question.message == "Closing will end “sleep 90”." else { throw Failure("Lost running job") }
            model.answerConfirmation(question.id, allow: false)
            try await until("Cancel lost the running command") {
                model.runningWork(in: [active.pane], of: shell).first?.name == "“sleep 90”"
            }
            notes.append("24 idle closes passed and Cancel retained the running job.")
            return
        }
        let idle = try await open()
        try await requestClose(idle.tab, "First prompt")
        guard model.confirmation == nil, !shell.tabs.contains(where: { $0.id == idle.tab }) else { throw Failure("An idle Shell tab asked before closing") }

        let settled = try await open()
        try await Task.sleep(for: .milliseconds(400))
        try await requestClose(settled.tab, "Settled prompt")
        guard model.confirmation == nil else { throw Failure("A settled idle Shell asked before closing") }

        let busy = try await open()
        guard busy.pane.state.paste(text: "/bin/sleep 90"), busy.pane.state.sendKey(.enter) else { throw Failure("No Shell input") }
        try await until("The running command was not seen") { !model.runningWork(in: [busy.pane], of: shell).isEmpty }
        let second = try await open()
        try await requestClose(second.tab, "Idle beside foreground job")
        guard model.confirmation == nil, !shell.tabs.contains(where: { $0.id == second.tab }) else {
            throw Failure("An idle Shell tab asked because another one is busy")
        }
        try await requestClose(busy.tab, "Foreground job")
        guard let question = model.confirmation, question.message == "Closing will end “sleep 90”." else {
            throw Failure("The question did not name the command: " + (model.confirmation?.message ?? "none"))
        }
        try await Task.sleep(for: .milliseconds(500))
        try capture("close-running")
        model.answerConfirmation(question.id, allow: false)
        guard shell.tabs.contains(where: { $0.id == busy.tab }) else { throw Failure("Cancel closed the tab") }
        guard busy.pane.state.sendKey(.c, modifiers: .ctrl) else { throw Failure("No Control-C") }
        try await until("The stopped command still counts") { model.runningWork(in: [busy.pane], of: shell).isEmpty }
        guard busy.pane.state.paste(text: "/bin/sleep 91 &"), busy.pane.state.sendKey(.enter) else { throw Failure("No Shell input") }
        try await until("A background job at the prompt was not seen") {
            busy.pane.atPrompt && model.runningWork(in: [busy.pane], of: shell).first?.name == "“sleep 91”"
        }
        notes.append("Idle Shell tabs closed without asking, also beside a busy one. The question named sleep 90, then the background sleep 91.")

        // macOS's own bash has no prompt marks, so the engine can never say that it is at its prompt.
        var bash = ShellProfile()
        bash.shell = "/bin/bash"
        func openBash() async throws -> UUID {
            let before = QuitProcessCensus().idleShells.values.count { $0 == "bash" }
            model.launchPane(in: shell, directory: root.path, profile: bash)
            try await until("Bash did not reach its prompt") { QuitProcessCensus().idleShells.values.count { $0 == "bash" } > before }
            guard let tab = shell.activeTabID else { throw Failure("No bash tab") }
            return tab
        }
        let jobs = model.quitInventory().jobs
        let beside = try await openBash()
        guard jobs == 1, model.quitInventory().jobs == 1 else { throw Failure("Quitting counts \(model.quitInventory().jobs) Shell jobs instead of the one background sleep") }
        guard busy.pane.state.paste(text: "kill %1"), busy.pane.state.sendKey(.enter) else { throw Failure("No Shell input") }
        try await until("The background job did not end") { model.quitInventory().jobs == 0 }
        try await requestClose(beside, "Idle bash")
        guard model.confirmation == nil, !shell.tabs.contains(where: { $0.id == beside }) else { throw Failure("An idle bash tab asked before closing") }

        // exec replaces the Shell, so nothing runs under it.
        let replaced = try await open()
        guard replaced.pane.state.paste(text: "exec /usr/bin/vim -u NONE"), replaced.pane.state.sendKey(.enter) else { throw Failure("No Shell input") }
        try await until("A program that replaced its Shell was not seen") { !model.runningWork(in: [replaced.pane], of: shell).isEmpty }
        guard model.quitInventory().jobs == 1 else { throw Failure("Quitting does not count a program that replaced its Shell") }
        try await requestClose(replaced.tab, "Exec replacement")
        guard let warning = model.confirmation, warning.message == "Closing will end “vim -u NONE”." else {
            throw Failure("Closing a Shell replaced by vim says: " + (model.confirmation?.message ?? "nothing"))
        }
        try await Task.sleep(for: .milliseconds(500))
        try capture("close-exec")
        model.answerConfirmation(warning.id, allow: true)
        try await until("Close did not end vim") { model.quitInventory().jobs == 0 && !shell.tabs.contains { $0.id == replaced.tab } }
        notes.append("An idle /bin/bash tab closed without asking. A Shell replaced by exec vim asked and named it, and quitting counted the same one job.")

        let claude = try standIn("claude")
        model.launchPane(in: claude, overrideArguments: ["-c", "printf 'Waiting for you.\\n'; exec /bin/sleep 90"], directory: root.path)
        try await until("No stand-in agent") { claude.terminalStatus == .open && model.quitInventory().agents.count == 1 }
        guard let tab = claude.activeTabID, model.sessionSummaryMode == .ask else { throw Failure("No agent tab, or summaries are not set to ask") }
        model.closeTab(tab)
        guard model.confirmation == nil, model.workspaceSheet == .sessionSummary else { throw Failure("Closing an agent did not go straight to its one question") }
        try await Task.sleep(for: .milliseconds(500))
        await ProbeControls.exposeNativeHierarchy()
        try capture("close-agent")
        let ui = ProbeControls(window: window)
        try await ui.press("Keep Session")
        guard claude.tabs.contains(where: { $0.id == tab }) else { throw Failure("Keep Session closed the agent") }
        model.closeTab(tab)
        try await ui.press("Skip")
        try await until("Skip did not close the agent") { !claude.tabs.contains(where: { $0.id == tab }) && model.workspaceSheet == nil }
        notes.append("Closing an agent asked once: Keep Session kept it and Skip closed it.")
    }

    private func find(_ label: String, in view: NSView? = nil) -> NSTextView? {
        guard let view = view ?? window.contentView else { return nil }
        if let text = view as? NSTextView, text.accessibilityLabel() == InterfaceLanguage.text(label) { return text }
        for child in view.subviews { if let text = find(label, in: child) { return text } }
        return nil
    }

    private func checkDrafts(capture: (String) throws -> Void, notes: inout [String]) async throws {
        let ui = ProbeControls(window: window)
        // The run is started with one entry in Agents.json that cannot be read, and one good agent after it.
        let damaged = model.agentRoster.damaged.map(\.name)
        guard damaged == ["Rowan"], model.agentRoster.profiles.map(\.name) == ["Sage"] else {
            throw Failure("Start this check with Rowan damaged and Sage good, not \(damaged)")
        }
        for name in ["Aster", "Iris"] {
            var agent = AgentProfile()
            agent.name = name
            agent.role = "Review"
            guard try model.saveAgent(agent) != nil else { throw Failure("Cannot save agent") }
        }
        func text(_ id: String) async throws -> String? {
            let field = try await ui.element(id)
            return field.value(forKey: "accessibilityValue") as? String
        }
        func expect(_ wanted: String, in id: String, after step: String) async throws {
            var found = try await text(id)
            for _ in 0..<20 where found != wanted {
                try await Task.sleep(for: .milliseconds(50))
                found = try await text(id)
            }
            guard found == wanted else { throw Failure("After \(step), \(id) says \(found ?? "nothing") instead of \(wanted)") }
        }
        model.showWorkspacePage(.agents)
        await ProbeControls.exposeNativeHierarchy()
        try await checkPage(.agents)
        _ = try await ui.element("Couldn’t read Rowan. Its entry is kept as it was in Agents.json.")
        _ = try await ui.element("agent.row.Sage")
        try capture("agent-damaged")
        try await ui.press("agent.row.Aster")
        try await enter("Aster the reviewer", in: "agent.name")
        try capture("draft-marked")
        try await ui.press("agent.row.Iris")
        try await expect("Iris", in: "agent.name", after: "choosing another agent")
        try await ui.press("agent.new")
        try await expect("", in: "agent.name", after: "New Agent")
        try await enter("Nova", in: "agent.name")
        try await ui.press("agent.row.Aster")
        try await expect("Aster the reviewer", in: "agent.name", after: "coming back")
        try await ui.press("Duplicate")
        try await expect("Aster Copy", in: "agent.name", after: "Duplicate")
        try await ui.press("agent.row.Aster")
        try await expect("Aster the reviewer", in: "agent.name", after: "Duplicate")
        model.workspaceSheet = nil
        try await Task.sleep(for: .milliseconds(400))
        model.showWorkspacePage(.agents)
        await ProbeControls.exposeNativeHierarchy()
        try await expect("Aster the reviewer", in: "agent.name", after: "Terminal and back")
        model.selectLayout(.silo)
        try await Task.sleep(for: .milliseconds(600))
        await ProbeControls.exposeNativeHierarchy()
        try await expect("Aster the reviewer", in: "agent.name", after: "a change of layout")
        try capture("draft-after-layout")
        guard model.agentRoster.profiles.contains(where: { $0.name == "Aster" }) else { throw Failure("A draft was saved without asking") }
        try await ui.press("agent.discard")
        try await expect("Aster", in: "agent.name", after: "Discard")
        try await ui.press("agent.new")
        try await expect("Nova", in: "agent.name", after: "returning to the new agent")

        try await ui.press("agent.row.Aster")
        try await enter(String(repeating: "設", count: 129), in: "agent.name")
        try await ui.press("agent.save")
        _ = try await ui.element(InterfaceLanguage.text("That name is too long. Use up to 128 letters."))
        try await enter("Aster", in: "agent.name")
        try await Task.sleep(for: .milliseconds(200))
        guard (try? await ui.element(InterfaceLanguage.text("That name is too long. Use up to 128 letters."))) == nil else {
            throw Failure("The message stayed after the name was made shorter")
        }
        try await ui.press("agent.policy")
        try await Task.sleep(for: .milliseconds(300))
        guard let files = find("Extra context files") else { throw Failure("No context editor") }
        files.window?.makeFirstResponder(files)
        files.insertText("Docs/Missing.md\nReview.md", replacementRange: NSRange(location: 0, length: files.string.utf16.count))
        try "Review".write(to: directory.appendingPathComponent("Orchard/Review.md"), atomically: true, encoding: .utf8)
        try await Task.sleep(for: .milliseconds(400))
        let missing = try await text("agent.context.missing")
        guard missing == "Not in this project: Docs/Missing.md" else { throw Failure("The missing file reads: \(missing ?? "nothing")") }
        try capture("context-missing")
        try await ui.press("agent.discard")
        notes.append("A name of 129 letters said it is too long. A context file that is not in the project was named, and one that is was not.")

        model.showWorkspacePage(.channels)
        await ProbeControls.exposeNativeHierarchy()
        try await ui.press("channel.new")
        try await enter("Development", in: "channel.name")
        guard let member = model.agentRoster.profiles.first(where: { $0.name == "Iris" }) else { throw Failure("No Iris") }
        try await ui.press("channel.member." + member.id.uuidString)
        model.workspaceSheet = nil
        try await Task.sleep(for: .milliseconds(400))
        model.selectLayout(.severance)
        model.showWorkspacePage(.channels)
        try await Task.sleep(for: .milliseconds(600))
        await ProbeControls.exposeNativeHierarchy()
        try await expect("Development", in: "channel.name", after: "Terminal and a change of layout")
        try capture("channel-draft-after-layout")
        try await ui.press("channel.create")
        try await Task.sleep(for: .milliseconds(450))
        guard let store = model.channelStore, let project = model.inspectedProject,
              let channel = try store.channels(for: project).first(where: { $0.name == "Development" }),
              try store.members(in: channel) == [member.id] else { throw Failure("The kept Channel form lost its name or member") }
        notes.append("Agent edits, a new agent and a New Channel form survived another agent, New Agent, Duplicate, Terminal and a change of layout.")
        guard let file = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("Agents.json"))) as? [String: Any],
              let saved = file["profiles"] as? [[String: Any]], saved.first?["name"] as? String == "Rowan",
              saved.first?["contextFiles"] as? Int == 7, saved.contains(where: { $0["name"] as? String == "Sage" }) else {
            throw Failure("Saving agents changed the damaged entry")
        }
        notes.append("A damaged entry was named while the good agent beside it loaded, and it was still in Agents.json as it was after three saves.")
    }

    private func checkPortraits(capture: (String) throws -> Void, notes: inout [String]) async throws {
        let ui = ProbeControls(window: window)
        func open(_ layout: WorkspaceLayout) async throws {
            model.selectLayout(layout)
            model.showWorkspacePage(.agents)
            try await Task.sleep(for: .milliseconds(600))
            await ProbeControls.exposeNativeHierarchy()
            try await ui.press("agent.row.Iris")
        }
        func portrait() throws -> AgentProfile.Portrait {
            guard let iris = model.agentRoster.profiles.first(where: { $0.name == "Iris" }) else { throw Failure("No Iris") }
            return iris.displayedPortrait
        }
        func choose(_ treatment: AgentProfile.Portrait.Treatment, then id: String) async throws {
            try await ui.press(InterfaceLanguage.text(treatment.title))
            try await ui.press(id)
            try await ui.press("agent.save")
        }
        try await open(.silo)
        try await choose(.cartoon, then: "portrait.Curls")
        try capture("portrait-silo-person")
        try await open(.workstation)
        try await choose(.animal, then: "portrait.Star")
        try capture("portrait-workstation-animal")
        guard try portrait().shown(in: .workstation).person == nil, try portrait().treatment(for: .silo) == .cartoon,
              try portrait().shown(in: .silo).person == .curls else { throw Failure("An animal in Workstation changed Silo") }
        try await open(.silo)
        try capture("portrait-silo-after")
        try await choose(.pixelAnimal, then: "portrait.Star")
        try await choose(.pixel, then: "agent.save")
        guard try portrait().shown(in: .silo).person == .curls else { throw Failure("The hair did not come back") }
        try capture("portrait-silo-hair-back")
        notes.append("An animal in Workstation left the person in Silo, and Curls came back after an animal in Silo.")
    }
}
