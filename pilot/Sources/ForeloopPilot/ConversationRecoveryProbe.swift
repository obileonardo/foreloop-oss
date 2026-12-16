import AppKit
import ForeloopCore

/// Local stand-ins for Claude, Antigravity and Grok that print the arguments they were given and report their
/// conversation the way each agent documents. Nothing signs in and nothing leaves this Mac.
extension QuitRecoveryProbe {
    private struct Saved: Codable {
        var panes: [String: UUID]
        var tabs: [UUID]
    }

    private var savedPanes: URL { directory.appendingPathComponent("conversation-panes.json") }

    private func useStandIns(_ bin: URL) throws {
        for (space, name) in [("claude", "claude"), ("antigravity", "agy"), ("grok", "grok")] {
            guard model.spaces.first(where: { $0.id == space })?.resolution.binaryPath == bin.appendingPathComponent(name).path else {
                throw Failure("The \(name) program is not the stand-in")
            }
        }
        model.grokHooksDirectory = directory.appendingPathComponent("home/.grok/hooks")
    }

    private func runtime(_ id: String) throws -> SpaceRuntime {
        guard let runtime = model.spaces.first(where: { $0.id == id }) else { throw Failure("Missing Space \(id)") }
        return runtime
    }

    private func screen(_ pane: TerminalPane) -> String {
        guard let grid = pane.state.surfaceSize, grid.columns > 0, grid.rows > 0 else { return "" }
        return pane.state.surface?.readCells(0...(Int(grid.rows) * Int(grid.columns) - 1), columns: Int(grid.columns), viewport: true)?
            .text.replacingOccurrences(of: "\n", with: "") ?? ""
    }

    private func say(_ text: String, in pane: TerminalPane) async throws {
        guard pane.state.paste(text: text), pane.state.sendKey(.enter) else { throw Failure("No input for \(text)") }
        try await wait("The stand-in did not answer \(text)") { self.screen(pane).contains("DID " + text) }
    }

    /// Opens the panes, talks in them, and waits for the runner to end the app without warning.
    func prepareConversations(bin: URL) async throws {
        try useStandIns(bin)
        let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Sources").path
        var saved = Saved(panes: [:], tabs: [])
        func open(_ name: String, in space: String, split: TerminalSplit? = nil) async throws -> TerminalPane {
            let runtime = try runtime(space)
            model.selectSpace(id: space)
            model.launchPane(in: runtime, directory: folder, split: split)
            guard let pane = runtime.activePane else { throw Failure("No pane for \(name)") }
            try await wait("The stand-in for \(name) did not start") { self.screen(pane).contains("READY") }
            saved.panes[name] = pane.id
            return pane
        }
        // Seven Claude panes in one folder. Version 0.1.9 starts all of them fresh.
        try await say("say one", in: open("one", in: "claude"))
        let two = try await open("two", in: "claude", split: .right)
        try await say("say before-clear", in: two)
        try await say("/clear", in: two)
        try await say("say two", in: two)
        try await say("say gone", in: open("gone", in: "claude"))
        _ = try await open("unused", in: "claude", split: .right)
        let cleared = try await open("cleared", in: "claude")
        try await say("say old", in: cleared)
        try await say("/clear", in: cleared)
        try await say("/resume one", in: open("twin", in: "claude", split: .right))
        try await say("bad-id", in: open("bad", in: "claude"))
        try await say("say agy", in: open("agy", in: "antigravity"))
        try await say("say grok-one", in: open("grok-one", in: "grok"))
        try await say("say grok-two", in: open("grok-two", in: "grok", split: .below))
        let claude = try runtime("claude")
        saved.tabs = claude.tabs.map(\.id)
        try JSONEncoder().encode(saved).write(to: savedPanes)
        try await wait("The checkpoint never held the six conversations") {
            guard let record = try? QuitRecovery.read(from: directory.appendingPathComponent("QuitRecovery.json")) else { return false }
            return record.sessions.count == 10 && record.sessions.count { $0.conversation != nil } == 6
        }
        try write("Ready for the runner to interrupt this test process.", at: "ready.txt")
        try await Task.sleep(for: .seconds(30))
        throw Failure("Runner did not interrupt the app")
    }

    /// Reopens them, and checks each pane against the arguments its own stand-in printed.
    func checkConversations(_ window: NSWindow, bin: URL) async throws {
        try useStandIns(bin)
        let saved = try JSONDecoder().decode(Saved.self, from: Data(contentsOf: savedPanes))
        try await wait("No notice") { model.confirmation != nil && window.openModal != nil }
        guard let question = model.confirmation?.message,
              question.contains("Continue their own conversation: Antigravity, Claude (3), and Grok (2)."),
              question.contains("Start fresh: Claude (4)."), question.contains("Continue the latest conversation in the folder") == false else {
            throw Failure("The notice reads: " + (model.confirmation?.message ?? "nothing"))
        }
        try await capture(window, name: "conversations-notice")
        try await press("Restart Sessions", in: window)
        try await wait("The panes did not reopen") { model.confirmation == nil && window.openModal == nil }
        func pane(_ name: String, _ space: String) async throws -> TerminalPane {
            let runtime = try runtime(space)
            guard let id = saved.panes[name], let pane = runtime.panes.first(where: { $0.id == id }),
                  let tab = runtime.tabs.first(where: { $0.layout.paneIDs.contains(id) }) else { throw Failure("Pane \(name) did not return") }
            model.selectSpace(id: space)
            model.selectTab(tab.id)
            try await wait("Pane \(name) is blank") { self.screen(pane).contains("ARGUMENTS") }
            return pane
        }
        var lines: [String] = []
        func expect(_ name: String, _ space: String, _ arguments: String) async throws {
            let shown = screen(try await pane(name, space))
            // A fresh pane was given nothing but Foreloop's own settings.
            let wanted = "ARGUMENTS [" + arguments + "]"
            guard shown.contains(wanted) else { throw Failure("Pane \(name) was given " + String(shown.prefix(160)) + " and not " + wanted) }
            lines.append("\(name): " + wanted)
        }
        func id(_ name: String) throws -> String {
            guard let id = contents(name + ".id") else { throw Failure("No conversation \(name)") }
            return id
        }
        try await expect("one", "claude", "--resume \(id("one"))")
        try await expect("two", "claude", "--resume \(id("two"))")
        for fresh in ["unused", "cleared", "twin", "bad"] { try await expect(fresh, "claude", "") }
        try await expect("agy", "antigravity", "--conversation \(id("agy"))")
        try await expect("grok-one", "grok", "--resume \(id("grok-one"))")
        try await expect("grok-two", "grok", "--resume \(id("grok-two"))")

        // The conversation that was deleted.
        let claude = try runtime("claude")
        let gone = try await pane("gone", "claude")
        guard screen(gone).contains("--resume \(try id("gone"))") else { throw Failure("The deleted conversation was not asked for") }
        try await wait("The pane did not offer a fresh start") { gone.selection.freshStart != nil }
        model.focusPane(gone.id)
        guard claude.terminalStatus == .finished else { throw Failure("The pane reads " + claude.terminalStatus.label) }
        try await Task.sleep(for: .milliseconds(400))
        try await capture(window, name: "conversation-gone")
        let before = claude.tabs.map(\.layout.paneIDs.count)
        try await press("Start Fresh", in: window)
        try await wait("Start Fresh did not replace the pane") { !claude.panes.contains { $0.id == gone.id } }
        guard claude.tabs.map(\.id) == saved.tabs, claude.tabs.map(\.layout.paneIDs.count) == before, let new = claude.activePane else {
            throw Failure("Start Fresh moved the panes")
        }
        try await wait("The fresh pane did not start") { self.screen(new).contains("READY") }
        guard screen(new).contains("ARGUMENTS []"), new.selection.freshStart == nil else { throw Failure("The new pane is not fresh: " + screen(new)) }
        try await wait("The fresh pane did not take the keyboard") { window.firstResponder === new.state.attachedPlatformView }
        lines.append("gone: asked for, not found, offered a fresh start, then ARGUMENTS []")
        try await Task.sleep(for: .milliseconds(400))
        try await capture(window, name: "conversation-fresh")

        // Nothing has been said since. The checkpoint still knows each one.
        try await wait("The new checkpoint lost a conversation") {
            guard let record = try? QuitRecovery.read(from: directory.appendingPathComponent("QuitRecovery.json")) else { return false }
            return record.sessions.count == 10 && record.sessions.count { $0.conversation != nil } == 5
        }
        lines.append("The checkpoint after the restart holds five conversations and no more.")
        try write(lines.joined(separator: "\n") + "\n", at: "conversations.txt")
        try quitForRestart()
    }
}
