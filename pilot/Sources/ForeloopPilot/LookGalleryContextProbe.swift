import AppKit
import ForeloopCore

@MainActor
struct LookGalleryContextProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    func run(capture: (String) throws -> Void) async throws {
        let controls = ProbeControls(window: window)
        let fixture = directory.appendingPathComponent("Sample Project", isDirectory: true)
        try FileManager.default.createDirectory(at: fixture, withIntermediateDirectories: true)
        try "Verify the context estimate.\n".write(to: fixture.appendingPathComponent("PROJECT.md"),
                                                   atomically: true, encoding: .utf8)
        let fixtureDocs = fixture.appendingPathComponent("docs", isDirectory: true)
        try FileManager.default.createDirectory(at: fixtureDocs, withIntermediateDirectories: true)
        try "The team is testing project handoffs.\n".write(to: fixtureDocs.appendingPathComponent("NOW.md"),
                                                             atomically: true, encoding: .utf8)
        try "Keep each change small and verifiable.\n".write(to: fixture.appendingPathComponent("AGENTS.md"),
                                                             atomically: true, encoding: .utf8)
        var registry = ProjectRegistry()
        guard let project = registry.register(fixture), let terminal = model.activeSpace.terminalState,
              let surface = terminal.surface else { throw failure("Missing fixture project or Shell surface") }

        // Keep incidental login and host details out of screenshots of the disposable Shell.
        terminal.paste(text: " PS1='%# '; RPS1=''; clear")
        terminal.sendKey(.enter)
        let settings = try model.prepareClaudeContext()
        defer { model.clearClaudeContext() }
        let status = try JSONDecoder().decode([String: [String: String]].self, from: Data(settings.utf8))
        guard let command = status["statusLine"]?["command"] else { throw failure("Missing context relay") }
        try await ForeloopPilotApp.sendContextFixture(#"{"context_window":{"used_percentage":12,"context_window_size":8000}}"#, to: command)
        model.refreshClaudeContext()
        model.lookCategory = .presets
        let scenes: [(WorkspaceLayout, LookPreset, NSSize)] = [
            (.workstation, .midnightGlass, NSSize(width: 1440, height: 900)),
            (.workstation, .paperStudio, NSSize(width: 1440, height: 900)),
            (.silo, .midnightGlass, NSSize(width: 1024, height: 680)),
            (.severance, .midnightGlass, NSSize(width: 1024, height: 680)),
            (.roadster, .midnightGlass, NSSize(width: 1440, height: 900))
        ]
        for (layout, look, size) in scenes {
            model.workspaceSheet = nil
            model.closeFloatingWindow(.looks)
            model.selectSpace(id: "shell")
            model.selectLayout(layout)
            model.selectLook(look)
            window.setContentSize(size)
            model.openFloatingWindow(.looks)
            let original = model.look
            try await settle()
            do { try await controls.press("Browse Built-in Looks…") }
            catch {
                try capture("gallery-controls-\(layout.rawValue)")
                throw error
            }
            try await controls.press("looks.gallery.monoGrid")
            guard model.look == original else { throw failure("Browsing modified the active Look") }
            try await settle()
            try capture("gallery-\(layout.rawValue)-\(look.rawValue)")
            try await controls.press("Back")
            guard model.look == original else { throw failure("Back modified the active Look") }
            try await controls.press("Browse Built-in Looks…")
            try await controls.press("looks.gallery.monoGrid")
            try await controls.press("Apply Look")
            guard model.look.preset == .monoGrid, model.workspaceLayout == layout,
                  model.activeSpace.terminalState?.surface === surface else {
                throw failure("Applying the gallery selection lost the Look, layout or Shell surface")
            }

            model.closeFloatingWindow(.looks)
            model.selectLook(look)
            let useReportedWindow = look == .paperStudio || layout == .severance
            if useReportedWindow { model.selectSpace(id: "claude") }
            model.inspectProject(.projectContext, for: project)
            try await controls.press("Context cost")
            let estimate = try ProjectContextCost(project: project, paths: ProjectHandoff.defaultContext)
            _ = try await controls.element("≈ \(estimate.estimatedTokens.formatted()) tokens")
            if useReportedWindow {
                _ = try await controls.element("Reported window · \(8_000.formatted()) tokens")
                guard let share = estimate.share(of: 8_000) else { throw failure("Missing estimated share") }
                _ = try await controls.element("Estimated share · \(share.formatted(.percent.precision(.fractionLength(0...2))))")
            } else {
                _ = try await controls.element("Comparison window in tokens")
            }
            try capture("context-\(layout.rawValue)-\(look.rawValue)")
        }
        let result = "Five native scenes checked. Preview and Back kept the active Look. Apply retained the running terminal and layout. The file-context estimate matched the redacted handoff. A simulated Claude status line supplied an 8,000-token window and the correct share. An unreported window offered manual comparison.\n"
        try result.write(to: directory.appendingPathComponent("look-gallery-context-report.txt"), atomically: true, encoding: .utf8)
    }

    private func failure(_ message: String) -> TerminalInteractionProbe.Failure { .init(message) }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(140)) }
}
