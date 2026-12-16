import AppKit
import ForeloopCore
import Foundation

extension TerminalInteractionProbe {
    func checkChannelDelivery(capture: (String) throws -> Void) async throws {
        let folder = directory.appendingPathComponent("Delivery", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        try "PRIVATE_FIXTURE".write(to: folder.appendingPathComponent("PROJECT.md"), atomically: true, encoding: .utf8)
        model.openProject(folder, in: "shell")
        guard let project = model.projects.entry(at: folder.resolvingSymlinksInPath().path),
              let store = model.channelStore else { throw Failure("Missing isolated project") }
        var members = [AgentProfile]()
        let names = ["Writer", "Checker", "Reader"]
        var saved = [(SpaceRuntime, CLIResolution)]()
        defer { for (space, resolution) in saved { space.updateResolution(resolution) } }
        for (index, provider) in ChannelProvider.allCases.enumerated() {
            guard let space = model.spaces.first(where: { $0.id == provider.rawValue }) else { throw Failure("Missing Space") }
            var agent = AgentProfile()
            agent.platformID = provider.rawValue
            agent.name = names[index]
            let executable = directory.appendingPathComponent(provider.rawValue)
            let script = #"""
            #!/bin/sh
            set -eu
            prompt=$(/bin/cat)
            case "$prompt" in *PRIVATE_FIXTURE*|*FAIL_FIXTURE*) exit 14 ;; esac
            case "$0" in
              */codex)
                printf '%s\n' '{"type":"item.completed","item":{"type":"agent_message","text":"ORCHID27 @Reader !ignored"}}' '{"type":"turn.completed","usage":{"input_tokens":4,"output_tokens":3}}' ;;
              */claude)
                case "$prompt" in *'ORCHID27 @Reader !ignored'*) ;; *) exit 8 ;; esac
                printf '%s\n' '{"type":"result","subtype":"success","is_error":false,"result":"ORCHID28","usage":{"input_tokens":9,"output_tokens":3}}' ;;
              */antigravity)
                case "$prompt" in *ORCHID27*ORCHID28*) ;; *) exit 9 ;; esac
                printf '%s\n' '{"event":"result","result":{"status":"SUCCESS","response":"ORCHID29","usage":{"input_tokens":14,"output_tokens":3}}}' ;;
              *) exit 10 ;;
            esac
            """#
            try script.write(to: executable, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
            saved.append((space, space.resolution))
            space.updateResolution(CLIResolution(binaryPath: executable.path))
            agent.model = provider.rawValue + "-local"
            guard let profile = try model.saveAgent(agent) else { throw Failure("Unable to save fixture") }
            members.append(profile)
        }
        let channel = try store.create(name: "Copy desk", for: project, members: Set(members.map(\.id)), lead: members.first?.id, roster: model.agentRoster)
        model.inspectProject(.channels, for: project)
        func send(_ body: String) async throws {
            let preview = try ChannelStore.delivery(body, members: members, lead: members.first?.id)
            try await model.sendChannelTask(body, preview: preview, channel: channel, project: project)
        }
        guard model.channelPolicy == .balanced else { throw Failure("Unexpected initial policy") }
        window.setContentSize(NSSize(width: 1440, height: 900))
        try await Task.sleep(for: .milliseconds(600))
        await ProbeControls.exposeNativeHierarchy()
        let controls = ProbeControls(window: window)
        func submit(_ body: String, field name: String, image: String) async throws {
            let before = model.approvals.first?.id
            let field = try await controls.element(name)
            if let editor = field as? NSTextView {
                window.makeFirstResponder(editor)
                editor.selectAll(nil)
                editor.insertText(body, replacementRange: editor.selectedRange())
            } else if field.responds(to: NSSelectorFromString("setAccessibilityValue:")) {
                field.setValue(body, forKey: "accessibilityValue")
            } else { throw Failure("The Channel composer could not accept text") }
            _ = try await controls.element("channel.send")
            try await Task.sleep(for: .milliseconds(360))
            try capture(image)
            try await controls.press("channel.send")
            try await wait(for: "Send did not dispatch the first task") { model.approvals.first?.id != before }
        }
        try await controls.press("Tasks")
        try await submit("@Writer Draft the label. @Checker Check Writer’s label. @Reader Read the final label.",
                         field: "channel.composer", image: "send-preview")
        for _ in 0..<100 {
            if model.managedChannelQuitCounts == (0, 0) { break }
            try await Task.sleep(for: .milliseconds(200))
        }
        let runs = try store.runHistory(in: channel).runs
        let assignments = try store.tickets(in: channel)
        let events = try store.discussion(in: channel)
        let activity = try store.recentRuns(for: project)
        let summary = try members.enumerated().map { index, member -> String in
            let task = assignments.first { $0.agentID == member.id }
            let run = runs.first { $0.ticketID == task?.id }
            let expected = "ORCHID" + String(27 + index)
            let match = run?.reply?.hasPrefix(expected) == true
            let usage = run?.usage
            let pending = try store.inbox(for: member.id, in: channel).count
            return "\(member.platformID) \(run?.state.rawValue ?? "not started") match=\(match) input=\(usage?.inputTokens ?? -1) output=\(usage?.outputTokens ?? -1) unread=\(pending)"
        }
        try summary.joined(separator: "\n").write(to: directory.appendingPathComponent("handoff.txt"), atomically: true, encoding: .utf8)
        try require(runs.count == 3 && assignments.count == 3 && assignments.allSatisfy { $0.state == .review }
                    && activity.count == 3 && events.filter { $0.kind == .run }.count == 3
                    && events.filter { $0.kind == .task }.compactMap(\.agent) == members.map(\.id)
                    && runs.allSatisfy { $0.state == .completed && $0.usage != nil }
                    && summary.allSatisfy { $0.contains("match=true") && $0.contains("unread=0") },
                    "Expected three ordered, measured answers in Channels, Work and Activity. " + summary.joined(separator: " / "))
        for (page, name) in [(WorkspaceSheet.channels,"delivery"), (.projectWork,"work"), (.agentActivity,"activity")] {
            model.showWorkspacePage(page)
            try await Task.sleep(for: .milliseconds(530))
            try capture(name)
        }

        model.inspectProject(.channels, for: project)
        guard let quote = events.first(where: { $0.kind == .run && $0.text == "ORCHID27 @Reader !ignored" }) else {
            throw Failure("The completed reply was missing")
        }
        try await controls.press("Discussion")
        try await controls.press("reply." + quote.id)
        try await submit("@Checker Review this answer.", field: "channel.note", image: "quote-preview")
        try await wait(for: "Quoted answer did not finish") { model.managedChannelQuitCounts == (0, 0) }
        let quoted = try store.runHistory(in: channel).runs
        try require(quoted.count == 4 && quoted.first?.state == .completed && quoted.first?.reply == "ORCHID28",
                    "The quote did not reach the selected agent exactly once")
        model.channelPolicy = .ask
        try await send("@Writer hold @Reader check")
        guard let pending = model.approvals.first, pending.state == .pending, pending.allowLabel == "Run Once" else {
            throw Failure("Ask First did not wait")
        }
        try await Task.sleep(for: .milliseconds(500))
        try capture("ask-first")
        model.resolveApproval(pending.id, allow: false)
        model.closeFloatingWindow(.approvals)
        model.inspectProject(.channels, for: project)
        model.channelPolicy = .balanced
        let afterDecline = try store.runHistory(in: channel).runs.count
        try require(afterDecline == 4, "Decline spent a turn")
        try await send("@Writer FAIL_FIXTURE @Checker must stop")
        try await wait(for: "Failed step did not stop") { model.managedChannelQuitCounts == (0, 0) }
        let stopped = try store.runHistory(in: channel).runs
        try require(stopped.count == 5 && stopped.first?.state == .failed, "Failure started the next agent")
        var limit = members[0]
        limit.budgetPercent = 25
        guard let limited = try model.saveAgent(limit) else { throw Failure("Budget fixture not saved") }
        members[0] = limited
        try await send("An unmeasured budget requires one exception")
        guard let gated = model.approvals.first, gated.state == .pending, gated.allowLabel == "Allow One Run" else {
            throw Failure("Budget did not override the policy")
        }
        model.resolveApproval(gated.id, allow: false)
        let finalCount = try store.runHistory(in: channel).runs.count
        try require(finalCount == 5, "Budgeted agent ran before approval")
    }
}
