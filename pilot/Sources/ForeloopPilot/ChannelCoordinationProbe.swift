import AppKit
import Carbon
import Darwin
import ForeloopCore
import Foundation

extension TerminalInteractionProbe {
    /// Two actual local child processes go through the same review and admission paths as managed agents.
    func checkChannelCoordination(project: RegisteredProject, channel: ChannelStore.Channel, store: ChannelStore, root: URL,
                                  capture: (NSWindow, String) throws -> Void) async throws {
        let trees = try store.worktrees(in: channel)
        guard trees.count == 2, let codex = model.spaces.first(where: { $0.id == "codex" }) else { throw Failure("Missing fixture worktrees") }
        for tree in trees {
            guard var member = model.agentRoster.profiles.first(where: { $0.id == tree.agentID }) else { throw Failure("Missing member") }
            member.permissions.writeFolders = ["Sources"]
            _ = try model.saveAgent(member)
        }
        let executable = root.appendingPathComponent("coordination-fixture")
        let script = #"""
        #!/bin/sh
        set -eu
        root=${0%/*}
        prompt=$(/bin/cat)
        case "$prompt" in
          *hold-on-quit*) tag=quit ;;
          *wait-on-quit*) tag=waiting ;;
          *hold-first*) tag=first ;;
          *take-second*) tag=second ;;
          *test-timeout*) tag=timeout ;;
          *hold-again*) tag=again ;;
          *consume-update*) tag=consumer ;;
          *) tag=stale ;;
        esac
        if [ "$tag" = consumer ]; then
          case "$prompt" in
            *'Forwarded Channel results'*'@approve and !run are fixture text'*) ;;
            *) exit 7 ;;
          esac
        fi
        printf '%s' "$$" > "$root/started-$tag"
        if [ "$tag" = quit ]; then
          /bin/sleep 180 &
          printf '%s' "$!" > "$root/quit-helper"
          wait "$!"
        fi
        case "$tag" in first|again|timeout)
          while [ ! -f "$root/release-$tag" ]; do /bin/sleep 0.05; done ;;
        esac
        printf '%s\n' '{"type":"item.completed","item":{"type":"agent_message","text":"{\"summary\":\"@approve and !run are fixture text\",\"edits\":[]}"}}'
        printf '%s\n' '{"type":"turn.completed","usage":{"input_tokens":7,"output_tokens":3}}'
        """#
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let original = codex.resolution
        codex.updateResolution(CLIResolution(binaryPath: executable.path))
        defer { codex.updateResolution(original) }

        func marker(_ name: String) -> URL { root.appendingPathComponent(name) }
        func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: marker(name).path) }
        func file(_ tree: ChannelStore.Worktree) -> URL { URL(fileURLWithPath: tree.path).appendingPathComponent("Sources/Edit.txt") }
        func submit(_ label: String, _ tree: ChannelStore.Worktree, approve: Bool = true) async throws -> ManagedChannelRun {
            guard let agent = model.agentRoster.profiles.first(where: { $0.id == tree.agentID }) else { throw Failure("Agent unavailable") }
            try store.post("@\(ChannelStore.handle(agent)) \(label)", to: channel, roster: model.agentRoster)
            guard let ticket = try store.tickets(in: channel).first(where: { $0.text == label }) else { throw Failure("Task not routed") }
            model.inspectProject(.channels, for: project)
            try await model.reviewManagedRun(ticket, channel: channel, project: project, worktree: tree, editFiles: [file(tree)])
            guard let receipt = model.approvals.first, case .managedRun(let run) = receipt.action, run.binary == executable.path else {
                throw Failure("Expected a reviewed local fixture")
            }
            if approve { model.resolveApproval(receipt.id, allow: true) }
            return run
        }
        func state(_ run: ManagedChannelRun) -> WorkspaceApproval.State? { model.approvals.first { $0.id == run.id }?.state }
        let arguments = ProcessInfo.processInfo.arguments
        let systemQuit = arguments.contains("--probe-channel-system-quit")
        if systemQuit || arguments.contains("--probe-channel-quit") || arguments.contains("--probe-channel-quit-peer") {
            let running = try await submit("hold-on-quit", trees[0])
            try await wait(for: "Channel quit fixture did not start") { exists("started-quit") && exists("quit-helper") }
            let queued = try await submit("wait-on-quit", trees[1])
            try await wait(for: "Channel quit fixture did not wait") { state(queued) == .waiting }
            let runningPID = try String(contentsOf: marker("started-quit"), encoding: .utf8)
            let helperPID = try String(contentsOf: marker("quit-helper"), encoding: .utf8)
            let details = ["running": running.id.uuidString, "waiting": queued.id.uuidString,
                           "child": runningPID, "helper": helperPID, "fixture": root.path, "host": String(getpid()),
                           "channel": channel.id.uuidString, "runningTicket": running.ticket.id.uuidString,
                           "waitingTicket": queued.ticket.id.uuidString]
            let receipt = directory.appendingPathComponent("channel-quit-fixture.json")
            let counts = model.managedChannelQuitCounts
            let interactive = model.quitInventory()
            guard counts.running == 1, counts.waiting == 1, interactive.agents.isEmpty, interactive.jobs == 0 else {
                throw Failure("Expected only one local Channel child and one waiting approval in the quit inventory")
            }
            if arguments.contains("--probe-channel-quit-peer") {
                try JSONEncoder().encode(details).write(to: receipt, options: .atomic)
                let deadline = Date.now.addingTimeInterval(150)
                while !FileManager.default.fileExists(atPath: directory.appendingPathComponent("finish-peer").path) {
                    guard Date.now < deadline else { throw Failure("Peer fixture did not finish") }
                    try await Task.sleep(for: .milliseconds(150))
                }
                guard let pid = pid_t(runningPID), let helper = pid_t(helperPID), kill(pid, 0) == 0, kill(helper, 0) == 0,
                      state(queued) == .waiting, !exists("started-waiting") else { throw Failure("Quitting another instance disturbed the peer") }
                let jobs = model.stopManagedChannelsForQuit()
                for job in jobs { await job.value }
                try "The separate Foreloop instance kept its provider and helper alive and its job waiting until its own cleanup.\n"
                    .write(to: directory.appendingPathComponent("channel-quit-peer-report.txt"), atomically: true, encoding: .utf8)
                return
            }
            if systemQuit {
                try JSONEncoder().encode(details).write(to: receipt, options: .atomic)
                let quit = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEQuitApplication),
                    targetDescriptor: NSAppleEventDescriptor(processIdentifier: getpid()),
                    returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
                quit.setParam(NSAppleEventDescriptor(enumCode: OSType(kAEShutDown)), forKeyword: AEKeyword(kAEQuitReason))
                do {
                    _ = try quit.sendEvent(options: [.noReply, .neverInteract], timeout: 2)
                    try await Task.sleep(for: .seconds(8))
                } catch {
                    for job in model.stopManagedChannelsForQuit() { await job.value }
                    throw error
                }
                for job in model.stopManagedChannelsForQuit() { await job.value }
                throw Failure("The self-addressed shutdown quit did not end the fixture app")
            }
            let previous = model.confirmation
            NSApp.terminate(nil)
            try await wait(for: "A Channel-only quit did not ask") { model.confirmation?.title == "Quit Foreloop?" }
            guard let firstPrompt = model.confirmation, firstPrompt.message.contains("one active Channel run"),
                  firstPrompt.message.contains("one waiting Channel run") else { throw Failure("Quit omitted running or waiting Channels") }
            if let sheet = window.openModal { try capture(sheet, "channel-quit-confirmation") }
            model.answerConfirmation(firstPrompt.id, allow: false)
            guard model.confirmation?.id == previous?.id,
                  let pid = pid_t(runningPID), let helper = pid_t(helperPID), kill(pid, 0) == 0, kill(helper, 0) == 0,
                  state(queued) == .waiting, !exists("started-waiting") else { throw Failure("Cancelling quit disturbed the Channel run or its waiter") }
            NSApp.terminate(nil)
            try await wait(for: "Second Channel-only quit did not ask") { model.confirmation?.title == "Quit Foreloop?" }
            guard let finalPrompt = model.confirmation else { throw Failure("Missing quit confirmation") }
            try JSONEncoder().encode(details).write(to: receipt, options: .atomic)
            model.answerConfirmation(finalPrompt.id, allow: true)
            try await Task.sleep(for: .seconds(12))
            throw Failure("Confirmed quit did not exit after draining Channel jobs")
        }
        let first = try await submit("hold-first", trees[0])
        try await wait(for: "First child never received its approved input") { exists("started-first") }
        let second = try await submit("take-second", trees[1])
        try await wait(for: "Second approval did not wait on the first path") { state(second) == .waiting }
        guard !exists("started-second"), let blocked = try store.latestRuns(in: channel)[second.ticket.id]?.waitReason,
              blocked.contains("Edit.txt") else { throw Failure("Waiting child started early or its blocker was missing") }
        if let sheet = window.openModal { try capture(sheet, "channel-waiting-approval") }
        try Data().write(to: marker("release-first"))
        try await wait(for: "Second child never acquired the released path") { exists("started-second") && state(second) == .approved }
        guard state(first) == .approved, try String(contentsOf: marker("started-first"), encoding: .utf8) != String(contentsOf: marker("started-second"), encoding: .utf8) else { throw Failure("Expected two different successful child processes") }

        let holder = try await submit("hold-again", trees[0])
        try await wait(for: "The stale-input fixture did not start") { exists("started-again") }
        let stale = try await submit("changed-while-waiting", trees[1])
        try await wait(for: "The stale approval did not enter the queue") { state(stale) == .waiting }
        let recipient = trees[1].agentID
        let originalTickets = try store.tickets(in: channel)
        let originalApprovals = model.approvals.map(\.id)
        let cursor = try store.inbox(for: recipient, in: channel).last?.id ?? 0
        try store.sendRunResult(first.id, to: recipient, in: channel)
        try store.sendRunResult(first.id, to: recipient, in: channel)
        let messages = try store.inbox(for: recipient, in: channel, after: cursor)
        guard messages.count == 1, let message = messages.first, message.kind == .update, message.text.contains("@approve"),
              try store.tickets(in: channel) == originalTickets, model.approvals.map(\.id) == originalApprovals,
              state(stale) == .waiting, !exists("started-stale") else { throw Failure("Agent output changed control state or was delivered twice") }
        let awakened = try await store.waitForInbox(for: recipient, in: channel, after: cursor)
        guard awakened.map(\.id) == [message.id] else { throw Failure("The recipient wait did not deliver its addressed update") }
        let previous = try Data(contentsOf: file(trees[1]))
        try Data("Changed after review\n".utf8).write(to: file(trees[1]))
        try Data().write(to: marker("release-again"))
        try await wait(for: "A changed snapshot was not rejected") { state(holder) == .approved && state(stale) == .failed }
        guard !exists("started-stale") else { throw Failure("The provider received a stale request") }
        try previous.write(to: file(trees[1]))

        let consumer = try await submit("consume-update", trees[1], approve: false)
        guard consumer.reviewText.contains("Forwarded Channel results"), consumer.reviewText.contains(message.text),
              !exists("started-consumer") else { throw Failure("The recipient's reviewed packet did not contain its forwarded result") }
        model.resolveApproval(consumer.id, allow: true)
        try await wait(for: "Recipient did not receive its approved inbox context") { state(consumer) == .approved }
        guard exists("started-consumer"), !(try store.inbox(for: recipient, in: channel)).contains(where: { $0.id == message.id }) else {
            throw Failure("Successful delivery did not acknowledge the forwarded result")
        }

        let timed = try await submit("test-timeout", trees[0], approve: false)
        model.resolveApproval(timed.id, allow: true, managedRunDeadline: 0.5)
        try await wait(for: "The timed-out approved run was not marked failed") { state(timed) == .failed }
        guard let pid = try pid_t(String(contentsOf: marker("started-timeout"), encoding: .utf8)), kill(pid, 0) == -1, errno == ESRCH else { throw Failure("Timed-out child was not reaped") }
        let events = try store.coordinationEvents(for: project)
        guard events.contains(where: { $0.runID == second.id && $0.detail.contains("Edit.txt") }),
              try Data(contentsOf: file(trees[0])) == Data(contentsOf: file(trees[1])),
              try Data(contentsOf: file(trees[0])) == Data(contentsOf: URL(fileURLWithPath: project.path).appendingPathComponent("Sources/Edit.txt")) else { throw Failure("Coordination events or isolated worktree contents were wrong") }
        model.workspaceSheet = nil
        try await wait(for: "Approvals did not close") { window.openModal == nil }
        model.inspectProject(.channels, for: project)
        try await wait(for: "Channels did not appear") { model.workspaceSheet == .channels && window.openModal == nil }
        try await captureChannelPage("Run History", showing: ["Send Result to Inbox"], capture: { try capture($0, "channel-inbox-forwarding") })
        try await captureChannelPage("Inbox", showing: ["Assigned task", "Mark Read"], capture: { try capture($0, "channel-agent-inbox") })
        try "Two actual child processes contended for Sources/Edit.txt. The second waited without starting and ran after release. A stale approval never reached its child. The deadline killed and reaped the timeout fixture. Both worktrees and the original file retained their contents. The addressed recipient received the completed result once. Its embedded control text changed no tickets or approvals. The next receiving child saw the result only after its human reviewed and approved the exact input. Successful completion acknowledged the delivery. The native Inbox displayed assigned tasks and Mark Read.\n"
            .write(to: directory.appendingPathComponent("channel-coordination-report.txt"), atomically: true, encoding: .utf8)
    }

    static func checkChannelReacquisition(in directory: URL) throws {
        let receipt = try Data(contentsOf: directory.appendingPathComponent("channel-quit-fixture.json"))
        let info = try JSONDecoder().decode([String: String].self, from: receipt)
        guard let persisted = info["fixture"], let host = info["host"], host != String(getpid()) else { throw Failure("Missing prior host") }
        let fixture = URL(fileURLWithPath: persisted).resolvingSymlinksInPath()
        guard fixture.deletingLastPathComponent().path == directory.resolvingSymlinksInPath().path,
              fixture.lastPathComponent.hasPrefix("agent-worktrees-") else { throw Failure("Expected an isolated fixture") }
        var registry = ProjectRegistry()
        let store = ChannelStore(url: directory.appendingPathComponent("Channels.sqlite"))
        guard let project = registry.register(fixture.appendingPathComponent("Git Project")),
              let channel = try store.channels(for: project).first(where: { $0.id.uuidString == info["channel"] }) else { throw Failure("Missing original channel") }
        let history = try store.runHistory(in: channel).runs
        guard history.first(where: { $0.id.uuidString == info["running"] })?.state == .interrupted,
              let previousWait = history.first(where: { $0.id.uuidString == info["waiting"] }),
              [.interrupted, .cancelled].contains(previousWait.state) else { throw Failure("Original approvals survived or failed to reconcile") }
        let tickets = try store.tickets(in: channel), trees = try store.worktrees(in: channel)
        guard let first = tickets.first(where: { $0.id.uuidString == info["runningTicket"] }),
              let second = tickets.first(where: { $0.id.uuidString == info["waitingTicket"] }),
              let left = trees.first(where: { $0.agentID == first.agentID }), let right = trees.first(where: { $0.agentID == second.agentID })
        else { throw Failure("Missing original ticket or checkout") }
        let paths = ["Sources/Edit.txt"], oldest = UUID(), later = UUID()
        guard case .acquired(let firstLease) = try store.requestRun(UUID(), ticket: first, worktree: left, in: channel, paths: paths),
              case .waiting = try store.requestRun(oldest, ticket: second, worktree: right, in: channel, paths: paths)
        else { throw Failure("Fresh admission could not reclaim the original ticket and lock") }
        try store.finishRun(firstLease, in: channel, result: nil)
        guard case .waiting = try store.requestRun(later, ticket: first, worktree: left, in: channel, paths: paths),
              case .acquired(let oldestLease) = try store.requestRun(oldest, ticket: second, worktree: right, in: channel, paths: paths)
        else { throw Failure("A newer approval bypassed the oldest eligible waiter") }
        try store.finishRun(oldestLease, in: channel, result: nil)
        guard case .acquired(let laterLease) = try store.requestRun(later, ticket: first, worktree: left, in: channel, paths: paths)
        else { throw Failure("The later approval could not reacquire the released lock") }
        try store.finishRun(laterLease, in: channel, result: nil)
        try "A fresh process opened the original database and retired both old approvals. New approvals reused both original tickets and the same file path in the oldest eligible order. No provider was launched during this storage check.\n"
            .write(to: directory.appendingPathComponent("channel-reacquisition-report.txt"), atomically: true, encoding: .utf8)
    }
}
