import AppKit
import ForeloopCore
import GhosttyTerminal
import SwiftUI

/// `--probe-silo` (#33, #38, #99): captures the one Silo (D-058) at `1440 x 900` and `1024 x 680` with two tabs,
/// Codex's usage meters, the layout popover, the Looks drawer, Explore Agents and a confirmation.
@MainActor
struct SiloProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    func run(capture: (NSWindow, String) async throws -> Void) async throws {
        var report = ["Silo probe"]
        model.selectSpace(id: "shell")
        model.showSidebar = true
        model.showThemeInspector = false
        model.selectLook(.midnightGlass)
        model.selectLayout(.silo)
        window.setContentSize(NSSize(width: 1440, height: 900))
        try await settle(500)
        guard let terminal = model.activeSpace.terminalState,
              let firstTab = model.activeSpace.activeTabID else { throw failure("The Shell Space has no terminal.") }
        // Ghostty owns the indexed palette. The composited terminal probe checks true color.
        if let issue = model.controller.lastConfigurationIssue {
            throw failure("Ghostty rejected Silo terminal configuration: \(issue)")
        }
        let fixture = directory.appendingPathComponent("silo-preview.ansi")
        let esc = "\u{1b}["
        let scene = [
            esc + "2J" + esc + "H" + esc + "1mShell" + esc + "0m",
            "", "$ git diff --stat", " Terminal.swift  |  2 +-", " 1 file changed, 1 insertion(+), 1 deletion(-)", "",
            esc + "31m- let foreground = previous" + esc + "0m",
            esc + "32m+ let foreground = selected" + esc + "0m", "",
            esc + "48;2;58;97;123;38;2;230;246;242m  Review the terminal changes                         " + esc + "0m"
        ].joined(separator: "\n") + "\n"
        try scene.write(to: fixture, atomically: true, encoding: .utf8)
        // Keep the fixture onscreen when the terminal reflows at minimum width.
        let sampleCmd = " /bin/cat '" + fixture.path.replacingOccurrences(of: "'", with: "'\\''") + "' -"
        guard terminal.paste(text: sampleCmd), terminal.sendKey(.enter) else {
            throw failure("Could not send terminal colour verification fixture.")
        }
        try await settle(550)
        model.newTab()
        try await settle(600)
        guard model.activeSpace.tabs.count == 2, let secondTab = model.activeSpace.activeTabID else {
            throw failure("A second tab did not open.")
        }
        model.selectTab(firstTab)
        try await settle(400)

        let originalBar = model.barSpaceIDs
        let fixtureSpaces = SpaceDefinition.defaultEight.map(\.id)
        let sixSpaces = fixtureSpaces.filter { $0 != "mistral" && $0 != "openclaw" }
        func setFixtureBar(_ ids: [String]) {
            for id in model.barSpaceIDs where !ids.contains(id) { model.removeSpace(id: id) }
            for id in ids where !model.isInBar(id) { model.addSpace(id: id) }
        }
        // Capture the six-key arrangement and a full bank at the same two native sizes.
        setFixtureBar(sixSpaces)
        for (size, label) in [(NSSize(width: 1440, height: 900), "desktop"), (WorkspaceView.minimumWindowSize, "minimum")] {
            window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
            try await settle(500)
            let name = "silo-\(label)"
            guard window.frame.size == size, model.barSpaces.count == 6 else { throw failure("Wrong size or slot count in \(name)") }
            try await capture(window, name)
            let more = model.agentCatalogue.filter { !model.isInBar($0.id) }.count
            report.append("\(name) | \(grid) | 6 Spaces | Explore \(more) more")
            setFixtureBar(fixtureSpaces)
            model.selectSlot(8)
            try await settle(400)
            guard model.barSpaces.count == 8, model.activeSpaceID == fixtureSpaces[7] else {
                throw failure("The eighth Space was not selected through its normal keyboard command.")
            }
            try await capture(window, name + "-eight")
            let remaining = model.agentCatalogue.filter { !model.isInBar($0.id) }.count
            guard more == remaining + 2 else { throw failure("Explore did not update after two Spaces were added") }
            report.append("\(name)-eight | 8 Spaces | Explore \(remaining) more | slot 8 selected")
            model.selectSlot(1)
            setFixtureBar(sixSpaces)
        }
        setFixtureBar(originalBar)

        // 2. Codex's usage fixture at 1440 x 900 (with 80% warning threshold active to verify tiered ladder cap)
        window.setContentSize(NSSize(width: 1440, height: 900))
        if model.spaces.contains(where: { $0.id == "codex" }) {
            let previousThreshold = model.usageWarningPercent
            if previousThreshold == nil { model.setQuotaWarning(80) }
            model.selectSpace(id: "codex")
            model.refreshUsage()
            try await settle(600)
            try await settle(450)
            try await capture(window, "silo-codex-usage")
            report.append("silo-codex-usage | usage \(model.activeUsage.map { "\(Int($0.quotaPercent))%" } ?? "none") | \(grid)")
            if previousThreshold == nil { model.setQuotaWarning(nil) }
            model.selectSpace(id: "shell")
            try await settle(450)
        }

        // 3. The layout popover
        model.siloPopover = .layout
        try await settle(350)
        try await capture(window, "silo-layout-popover")
        report.append("silo-layout-popover | shown")
        model.siloPopover = nil
        try await settle(200)

        // 4. The Looks floating window (Presets + Icons tabs) and Settings floating window
        model.openFloatingWindow(.looks)
        model.lookCategory = .presets
        try await settle(450)
        try await capture(window, "silo-looks")
        report.append("silo-looks | shown")
        model.lookCategory = .icons
        try await settle(350)
        try await capture(window, "silo-looks-icons")
        report.append("silo-looks-icons | shown")
        model.closeFloatingWindow(.looks)
        try await settle(200)

        model.openFloatingWindow(.settings)
        try await settle(400)
        try await capture(window, "silo-settings")
        report.append("silo-settings | shown")
        model.closeFloatingWindow(.settings)
        try await settle(200)

        // 4b. Instruments hidden fallback check
        model.showSidebar = false
        try await settle(350)
        try await capture(window, "silo-instruments-off")
        report.append("silo-instruments-off | \(grid)")
        model.showSidebar = true
        try await settle(300)

        // 5. Explore Agents and a confirmation
        model.showExploreAgents()
        try await settle(450)
        guard model.openWindows.contains(.exploreAgents) else { throw failure("Explore Agents did not open.") }
        try await capture(window, "silo-explore-agents")
        report.append("silo-explore-agents | shown")
        model.closeFloatingWindow(.exploreAgents)
        model.workspaceSheet = nil
        try await settle(250)

        // An idle Shell closes without a question, so give this one something to end.
        model.selectTab(secondTab)
        try await settle(300)
        guard let shell = model.activeSpace.terminalState, shell.paste(text: "/bin/sleep 90"), shell.sendKey(.enter) else {
            throw failure("Cannot start a command in the second tab.")
        }
        try await settle(500)
        for name in ["silo-confirmation"] {
            model.closeTab(secondTab)
            try await settle(400)
            guard let question = model.confirmation else { throw failure("Closing a tab asked nothing.") }
            try await capture(window, name)
            model.answerConfirmation(question.id, allow: false)
            try await settle(250)
            guard model.activeSpace.tabs.count == 2 else { throw failure("Cancel closed the tab.") }
            report.append("\(name) | Cancel kept both tabs")
        }
        model.closeTab(secondTab)
        try await settle(300)
        if let question = model.confirmation { model.answerConfirmation(question.id, allow: true) }
        try await settle(300)

        // Reset to clean state
        model.selectLayout(.workstation)
        try await settle(300)
        try report.joined(separator: "\n").appending("\n")
            .write(to: directory.appendingPathComponent("silo-probe-report.txt"), atomically: true, encoding: .utf8)
    }

    private var grid: String {
        guard let size = model.activeSpace.terminalState?.surfaceSize else { return "no grid" }
        return "\(size.columns) by \(size.rows) characters"
    }

    private func settle(_ milliseconds: Int) async throws { try await Task.sleep(for: .milliseconds(milliseconds)) }

    private func failure(_ message: String) -> CocoaError {
        CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
