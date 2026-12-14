import AppKit
import ForeloopCore
import Foundation

/// Checks the Space bar, Explore Agents and the install confirmation without installing anything:
/// the bar is saved and restored, the confirmation is captured and cancelled, and the only commands that run are
/// local fixtures that exit at once. Needs an agent whose CLI isn't installed (Mistral on the reference Mac).
@MainActor
struct AgentBarProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    func run(capture: (NSWindow, String) throws -> Void) async throws {
        var notes: [String] = []
        let missing = "mistral"
        guard let mistral = model.spaces.first(where: { $0.id == missing }), !mistral.resolution.isInstalled else {
            throw Failure("The agent probe needs Mistral Vibe to be missing")
        }
        model.selectSpace(id: SpaceBar.permanentID)
        model.selectLayout(.workstation)
        let initial = model.barSpaceIDs
        try require(initial.first == SpaceBar.permanentID && !initial.contains(missing),
                    "The default bar should hold Shell and installed agents only: \(initial)")
        notes.append("Default bar: " + initial.joined(separator: ", "))

        // Removing an idle agent saves the bar and moves the Space keys up; adding it back restores the order.
        guard let removable = initial.dropFirst().first(where: { id in model.spaces.first { $0.id == id }?.isRunning == false }) else {
            throw Failure("No idle agent to remove")
        }
        model.removeSpace(id: removable)
        let saved = try savedBar()
        try require(saved == initial.filter { $0 != removable }, "Removing \(removable) saved \(saved ?? [])")
        model.selectSlot(2)
        try require(model.activeSpaceID == saved?[1], "Control-2 did not follow the bar after a removal")
        model.addSpace(id: removable)
        try require(try savedBar() == initial, "Adding \(removable) back did not restore its place")
        model.selectSlot(2)
        try require(model.activeSpaceID == initial[1], "Control-2 did not follow the restored bar")
        model.selectSpace(id: SpaceBar.permanentID)
        notes.append("Removed and added back \(removable); Terminal.json and Control-2 followed the bar both times.")

        // Explore Agents and the install confirmation inside it, in each Look. Install is never chosen.
        for preset in [LookPreset.midnightGlass, .paperStudio, .monoGrid] {
            model.selectLook(preset)
            model.showExploreAgents()
            try await wait("Explore Agents did not open") { model.openWindows.contains(.exploreAgents) }
            try await settle()
            try capture(window, "explore-agents-\(preset.rawValue)")
            model.requestInstall(spaceID: missing)
            try await settle()
            try require(model.pendingInstall?.spaceID == missing && model.openWindows.contains(.exploreAgents),
                        "The install confirmation did not open inside Explore Agents")
            try capture(window, "install-confirmation-\(preset.rawValue)")
            model.cancelInstall()
            try await settle()
            try require(model.pendingInstall == nil && model.openWindows.contains(.exploreAgents),
                        "Cancelling the confirmation did not return to the list")
            model.closeWindowOrSheet(.exploreAgents)
            try await wait("Explore Agents did not close") { !model.openWindows.contains(.exploreAgents) }
            try await settle()
        }
        try require(!model.approvals.contains { if case .install = $0.action { true } else { false } },
                    "Viewing and cancelling an install recorded an approval")
        notes.append("Explore Agents and the install confirmation captured in three Looks; cancelling ran nothing.")

        // The not-installed card in every layout and Look; its Install opens the confirmation as its own sheet.
        model.addSpace(id: missing)
        for preset in [LookPreset.midnightGlass, .paperStudio, .monoGrid] {
            model.selectLook(preset)
            for layout in [WorkspaceLayout.workstation, .silo, .roadster, .severance] {
                model.selectLayout(layout)
                model.selectSpace(id: missing)
                try await settle(300)
                try capture(window, "missing-cli-\(layout.rawValue)-\(preset.rawValue)")
            }
        }
        model.selectLayout(.workstation)
        model.selectLook(.midnightGlass)
        model.requestInstall(spaceID: missing)
        let confirmation = try await attachedSheet("The card's Install did not open the confirmation")
        try require(model.workspaceSheet == .installCLI, "The card's confirmation is not its own sheet")
        try capture(confirmation, "install-confirmation-sheet")
        model.cancelInstall()
        try await noSheet()

        // A failing install, as a local fixture: it runs in Mistral's own terminal, keeps its output on screen,
        // and the card reports the exit status.
        let plan = CLIInstallPlan(platform: "Local Fixture", command: "/bin/sh -c 'exit 3'", spaceID: missing,
                                  binary: "vibe", source: "Local fixture")
        model.queueInstallApproval(plan)
        try await settle()
        guard let approval = model.approvals.first(where: { $0.target == plan.command }) else { throw Failure("Fixture approval missing") }
        model.resolveApproval(approval.id, allow: true)
        try await noSheet()
        try await wait("The failing fixture was not reported") {
            model.installNotices[missing]?.contains("status 3") == true && !model.installingSpaceIDs.contains(missing)
        }
        try require(model.activeSpaceID == missing && mistral.isRunning, "The fixture did not run in Mistral's terminal")
        try require(model.approvals.first { $0.id == approval.id }?.state == .failed, "The fixture's approval was not marked failed")
        try await settle(400)
        try capture(window, "install-fixture-failed")
        notes.append("A fixture install that exits 3 ran in Mistral's terminal, stayed on screen and was reported on the card.")

        // Removing a Space with a running session asks first; confirming ends the session and selects a neighbour.
        model.removeSpace(id: missing)
        let alert = try await attachedSheet("Removing a running Space did not ask first")
        try capture(alert, "remove-running-confirmation")
        guard let question = model.confirmation else { throw Failure("The removal's confirmation was not open") }
        let words = [question.title, question.message, "Cancel", question.confirmTitle].joined(separator: " | ")
        try require(question.title == "Remove Mistral from the bar?", "The confirmation reads: \(words)")
        notes.append("Confirmation text: " + words)
        model.answerConfirmation(question.id, allow: true)
        try await wait("Confirming the removal did not take Mistral out of the bar") {
            !model.isInBar(missing) && !mistral.isRunning && model.activeSpaceID != missing
        }
        try require(model.spaces.contains { $0.id == missing }, "Removing Mistral deleted its Space")
        try require(try savedBar() == initial, "The bar after the round trip is \(try savedBar() ?? [])")
        notes.append("Removing running Mistral asked first; confirming ended its session, selected \(model.activeSpaceID) and kept the Space in the catalogue.")
        model.selectSpace(id: SpaceBar.permanentID)
        try await settle()

        try (notes.joined(separator: "\n") + "\n")
            .write(to: directory.appendingPathComponent("agent-bar-report.txt"), atomically: true, encoding: .utf8)
    }

    private func savedBar() throws -> [String]? {
        guard let url = model.terminalSettingsURL else { throw Failure("No Terminal settings file") }
        return try TerminalSettings.read(from: url).spaceBar
    }

    private func attachedSheet(_ message: String) async throws -> NSWindow {
        for _ in 0..<40 {
            if let sheet = window.openModal {
                try await settle(450)
                return sheet
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw Failure(message)
    }

    private func noSheet() async throws {
        try await wait("A sheet did not close") { window.openModal == nil }
        try await settle(250)
    }

    private func settle(_ milliseconds: Int = 250) async throws {
        try await Task.sleep(for: .milliseconds(milliseconds))
    }

    private func wait(_ message: String, until ready: () -> Bool) async throws {
        for _ in 0..<60 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw Failure(message)
    }

    private func require(_ condition: @autoclosure () throws -> Bool, _ message: @autoclosure () throws -> String) throws {
        guard try condition() else { throw Failure(try message()) }
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
