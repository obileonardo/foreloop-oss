import AppKit
import ForeloopCore

extension TerminalInteractionProbe {
    /// Reuses the throwaway project, signed test app and simulated provider from the managed run probe.
    func checkChannelCommandFeatures(project: RegisteredProject, channel: ChannelStore.Channel, store: ChannelStore,
                                     root: URL, agent: AgentProfile, capture: (NSWindow) throws -> Void) async throws {
        var operatorProfile = agent
        operatorProfile.permissions.shell = true
        guard try model.saveAgent(operatorProfile) != nil else { throw Failure("Could not set the fixture shell policy") }
        defer { _ = try? model.saveAgent(agent) }
        let input = "@\(ChannelStore.handle(agent)) !/bin/pwd; /usr/bin/printf '@Builder !echo inert\\n'"
        let initial = try store.commands(in: channel).count
        let initialTickets = try store.tickets(in: channel).count

        let controls = ProbeControls(window: window)
        func review(_ text: String, label: String = "Shell command") async throws -> WorkspaceApproval {
            let before = Set(model.approvals.map(\.id))
            model.inspectProject(.channels, for: project)
            try await controls.press("Tasks")
            let field = try await controls.element("channel.composer")
            if let editor = field as? NSTextView {
                window.makeFirstResponder(editor)
                editor.selectAll(nil)
                editor.insertText(text, replacementRange: editor.selectedRange())
            } else if field.responds(to: NSSelectorFromString("setAccessibilityValue:")) {
                field.setValue(text, forKey: "accessibilityValue")
            } else { throw Failure("The accessible Channel composer could not accept text") }
            try await controls.press(label == ChannelCommand.Kind.prompt.rawValue ? "Review in Terminal…" : "Review " + label + "…")
            try await wait(for: "The reviewed command did not reach the front window") {
                self.model.openWindows.last == .approvals && self.model.workspaceSheet == nil
                    && self.model.approvals.first.map { !before.contains($0.id) } == true
            }
            guard let receipt = model.approvals.first, case .channelCommand = receipt.action else {
                throw Failure("The Channel composer did not create a review")
            }
            return receipt
        }
        let declined = try await review(input)
        try require(declined.target.contains("/bin/pwd"), "The approved command was missing from the review")
        try await controls.press("Decline")
        try require(model.approvals.first(where: { $0.id == declined.id })?.state == .declined, "Decline selected another receipt")
        let afterDecline = try store.commands(in: channel)
        try require(afterDecline.count == initial, "Decline created a command receipt or command output")
        let approved = try await review(input)
        try await controls.press("Approve")
        model.resolveApproval(approved.id, allow: true)
        try await wait(for: "Bash did not complete") { model.approvals.first(where: { $0.id == approved.id })?.state == .approved }
        let commands = try store.commands(in: channel)
        let ticketCount = try store.tickets(in: channel).count
        guard let receipt = commands.first else { throw Failure("Approved Bash output was missing") }
        try require(commands.count == initial + 1 && receipt.id == approved.id && receipt.agentID == agent.id
                    && receipt.status == "Exit 0" && receipt.output.contains(receipt.directory + "\n")
                    && receipt.output.contains("@Builder !echo inert") && ticketCount == initialTickets,
                    "The shell used the wrong checkout, duplicated an action or parsed its output as a new command")

        let stale = try await review(input)
        _ = try model.saveAgent(agent)
        try await controls.press("Approve")
        try await wait(for: "Changed shell permission did not invalidate the review") {
            model.approvals.first(where: { $0.id == stale.id })?.state == .failed
        }
        let afterStale = try store.commands(in: channel)
        try require(afterStale.count == commands.count, "A stale decision dispatched a shell command")

        guard let slot = model.spaces.firstIndex(where: { $0.id == "claude" }) else { throw Failure("Missing fixture platform") }
        let previous = model.spaces[slot]
        let fakeCLI = root.appendingPathComponent("interactive-channel-fixture")
        let marker = root.appendingPathComponent("unexpected-provider-input")
        // This fixture only writes the marker if a complete line was submitted to the provider.
        let escaped = "'" + marker.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        try "#!/bin/bash\nprintf 'Ready for fixture input\\n'\nIFS= read -r -t 60 line && printf '%s' \"$line\" > \(escaped)\n".write(to: fakeCLI, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fakeCLI.path)
        model.spaces[slot] = SpaceRuntime(definition: previous.definition, resolution: CLIResolution(binaryPath: fakeCLI.path))
        defer { model.selectSpace(id: "shell"); model.spaces[slot] = previous }
        var designer = AgentProfile()
        designer.name = "Computer Reviewer"
        designer.platformID = "claude"
        designer.permissions.computerUse = true
        guard let reviewer = try model.saveAgent(designer) else { throw Failure("Could not save interactive fixture profile") }
        try store.setMember(reviewer.id, in: channel, included: true)
        for (source, kind) in [("/use @Computer-Reviewer Review the fixture window", ChannelCommand.Kind.computer),
                               ("@Computer-Reviewer Summarize the fixture", .prompt)] {
            let plan = try await review(source, label: kind.rawValue)
            try await controls.press("Approve")
            try await wait(for: "Interactive task did not open a draft in the correct agent pane") {
                model.activeSpaceID == "claude" && model.activeSpace.activePane?.directory == project.path
                    && model.activeChannelDraft?.id == plan.id && model.activeSpace.terminalStatus == .open
            }
            try require(model.activeChannelDraft?.command.kind == kind, "The wrong interactive route was selected")
            guard let draft = model.activeChannelDraft, let terminal = model.activeSpace.terminalState else {
                throw Failure("Missing provider draft or terminal")
            }
            func screenContains(_ text: String) -> Bool {
                guard let grid = terminal.surfaceSize else { return false }
                let count = Int(grid.rows) * Int(grid.columns)
                guard count > 0 else { return false }
                return terminal.surface?.readCells(0...(count - 1), columns: Int(grid.columns), viewport: true)?.text.contains(text) == true
            }
            try await wait(for: "The fixture CLI did not open its prompt") { screenContains("Ready for fixture input") }
            try await controls.press("channel.draft.insert." + draft.id.uuidString)
            try await wait(for: "The visible Insert Draft control did not transfer the text into the attached provider pane") {
                model.activeChannelDraft == nil && screenContains(draft.draftText)
            }
            try require(!FileManager.default.fileExists(atPath: marker.path), "Inserting the draft submitted the provider turn")
        }

        let historical = try store.dailyUsage(on: .now)
        guard let usage = historical.agents.first(where: { $0.agentID == agent.id && $0.project == project.path }) else {
            throw Failure("The reviewed run was missing from daily usage")
        }
        try require(usage.platform == "codex" && usage.input == 91 && usage.output == 17 && usage.unmeasuredRuns == 1,
                    "Provider tokens or failed attempts were misattributed")
        let sample = UsageSample(quotaPercent: 27, windowMinutes: 300, reset: nil, sampledAt: .now,
                                 secondary: UsageSample.Window(quotaPercent: 58, windowMinutes: 10_080, reset: nil))
        try store.recordAccountUsage(sample, platform: "codex")
        model.openUsageHistory()
        try await wait(for: "The Usage History entry point did not open") { model.workspaceSheet == .usageHistory && window.openModal != nil }
        _ = try await controls.element("91 input · 17 output tokens · 1 measured turn")
        _ = try await controls.element("5-hour 27% used · Weekly 58% used")
        try capture(window)
        model.workspaceSheet = nil
        try "Budget consent preceded the simulated provider spawn and declined consent started no process. Daily history retained 91 input and 17 output tokens for this agent and project, plus one unmeasured attempt. The human composer required approval for a targeted Bash command, saved its output once in the assigned checkout and rejected stale permission. A Claude computer task and a plain agent prompt each staged in a fresh fixture pane without submitting a turn.\n"
            .write(to: directory.appendingPathComponent("channel-commands-budget-usage-report.txt"), atomically: true, encoding: .utf8)
    }
    func checkMeasuredBudget(project: RegisteredProject, channel: ChannelStore.Channel, ticket: ChannelStore.Ticket,
                             tree: ChannelStore.Worktree, agent: AgentProfile, store: ChannelStore, invocation: URL) async throws {
        let file = directory.appendingPathComponent("fixture-agent-budget.json")
        defer { try? FileManager.default.removeItem(at: file) }
        func sample(_ percent: Double) throws {
            let reading = AgentBudget.Share(platform: agent.platformID, agentID: agent.id, percent: percent,
                                            sampledAt: .now.addingTimeInterval(-1), validUntil: .now.addingTimeInterval(120))
            try JSONEncoder().encode(reading).write(to: file, options: .atomic)
        }
        let controls = ProbeControls(window: window)
        try sample(10)
        model.inspectProject(.channels, for: project)
        try await model.reviewManagedRun(ticket, channel: channel, project: project, worktree: tree)
        guard let under = model.approvals.first, under.allowLabel == "Run Once", under.target.contains("used 10%") else {
            throw Failure("A below-budget fixture did not display its measured share and normal approval")
        }
        let stamp = try invocation.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        try sample(15)
        try await controls.press("Run Once")
        try await wait(for: "Crossing the budget did not request a fresh exception before launch") {
            model.approvals.first?.id != under.id && model.approvals.first?.state == .pending
                && model.approvals.first?.allowLabel == "Allow One Run"
        }
        let blocked = try store.runHistory(in: channel).runs
        let after = try invocation.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        try require(!blocked.contains(where: { $0.id == under.id }) && stamp == after && model.approvals.first?.target.contains("used 15%") == true,
                    "Crossing the threshold dispatched the old decision or hid the measured share")
        try await controls.press("Decline")
        try sample(18)
        model.inspectProject(.channels, for: project)
        try await model.reviewManagedRun(ticket, channel: channel, project: project, worktree: tree)
        guard let above = model.approvals.first, above.target.contains("used 18%") else { throw Failure("Missing over-budget review") }
        try await controls.press("Allow One Run")
        try await wait(for: "The approved measured exception did not finish the local fixture") {
            model.approvals.first(where: { $0.id == above.id })?.state == .approved
        }
        let history = try store.runHistory(in: channel).runs
        try require(history.filter { $0.id == above.id }.count == 1, "The measured exception did not apply exactly once")
        model.closeFloatingWindow(.approvals)
        try "A 10% provider-reported share against a 15% budget offered ordinary approval. Moving to 15% before admission created a fresh exception request and started no child. Declining ended it. A later 18% fixture displayed both values and ran one local child after explicit override. No provider service was contacted.\n"
            .write(to: directory.appendingPathComponent("measured-budget-report.txt"), atomically: true, encoding: .utf8)
    }

}
