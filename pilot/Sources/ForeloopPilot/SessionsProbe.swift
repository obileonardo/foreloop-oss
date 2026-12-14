import AppKit
import ForeloopCore
import GhosttyTerminal

extension TerminalInteractionProbe {
    /// A real split and second tab, backed by a local process with no provider connection.
    /// Overview keeps the initial Shell visible too, so clear it before the first capture.
    func prepareSessionScreens() async throws -> SpaceRuntime {
        let initial = model.activeSpace
        guard initial.id == "shell", initial.panes.count == 1, let tab = initial.activeTabID,
              let index = model.spaces.firstIndex(where: { $0.id == "codex" }),
              model.spaces.allSatisfy({ $0 === initial || !$0.isRunning }) else {
            throw Failure("Sessions needs a fresh test workspace")
        }
        let files = FileManager.default
        let project = directory.appendingPathComponent("Orchard")
        let fixtures = directory.appendingPathComponent("providers-" + UUID().uuidString)
        try files.createDirectory(at: project, withIntermediateDirectories: true)
        try files.createDirectory(at: fixtures, withIntermediateDirectories: false)
        let cli = fixtures.appendingPathComponent("codex")
        let clear = #"printf '\033[H\033[2J\033[3J'; exec /bin/cat"#
        try "#!/bin/sh\n\(clear)\n".write(to: cli, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)

        let path = project.path.replacingOccurrences(of: "'", with: "'\\''")
        try require(shell.paste(text: " cd -- '\(path)' && \(clear)") && shell.sendKey(.enter),
                    "Cannot prepare the Overview terminal")
        try await wait(for: "The initial Shell still has visible content") { blankScreen(shell) }
        initial.renameSession("Orchard", tab: tab, pane: nil)

        let space = SpaceRuntime(definition: model.spaces[index].definition, resolution: CLIResolution(binaryPath: cli.path))
        model.spaces[index] = space
        model.openProject(project, in: space.id)
        try await wait(for: "Cannot open the disposable agent terminal") {
            space.terminalState?.attachedPlatformView?.window === window && space.hasTerminalGrid
        }
        return space
    }

    func checkSessionScreens(in space: SpaceRuntime) async throws {
        let states = [shell] + space.panes.map(\.state)
        try require(states.count == 4 && space.panes.allSatisfy(\.runsAgent), "Missing session fixture panes")
        try await wait(for: "Unexpected text in the Sessions fixture") { states.allSatisfy { blankScreen($0) } }
        // Silo shows the entire reported path. Keep the real files inside the probe
        // directory and use a neutral terminal directory event just for display.
        for state in states { state.terminalDidChangeWorkingDirectory("/Projects/Orchard") }
        try await wait(for: "The fixture directory did not reach all tabs") {
            states.allSatisfy { $0.workingDirectory == "/Projects/Orchard" }
        }
    }

    private func blankScreen(_ state: TerminalViewState) -> Bool {
        guard let view = state.attachedPlatformView as? ForeloopTerminalView,
              let read = view.screenRows?(), !read.rows.isEmpty else { return false }
        return read.rows.allSatisfy { $0.allSatisfy(\.isWhitespace) }
    }
}
