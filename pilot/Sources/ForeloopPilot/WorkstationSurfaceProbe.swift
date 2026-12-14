import AppKit
import ForeloopCore
import GhosttyTerminal

/// Opens the real Workstation drawers and sheets using an isolated local project.
@MainActor
struct WorkstationSurfaceProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    func run(capture: (String) throws -> Void) async throws {
        let folder = directory.appendingPathComponent("Flight Controls and Avionics Integration Test Platform", isDirectory: true)
        let git = folder.appendingPathComponent(".git", isDirectory: true)
        try FileManager.default.createDirectory(at: git, withIntermediateDirectories: true)
        let branch = "feature/cabin-pressure-actuator-calibration-and-controls-integration"
        try "ref: refs/heads/\(branch)\n".write(to: git.appendingPathComponent("HEAD"), atomically: true, encoding: .utf8)
        for name in ["Actuator Calibration.swift", "Controls Checklist.md", "Navigation Interface.swift", "Pressure Readout.swift"] {
            try "Fixture for the Workstation drawing.\n".write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        let siblings = ["Ground Systems", "Telemetry Archive", "Bench Verification"].map { directory.appendingPathComponent($0) }
        for sibling in siblings { try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true) }
        guard model.importProjects(siblings) else { throw TerminalInteractionProbe.Failure("Could not create the project register") }
        model.selectLayout(.workstation)
        model.openProject(folder, in: SpaceBar.permanentID)
        for space in SpaceDefinition.defaultEight { _ = model.addSpace(id: space.id) }
        guard let project = model.projects.entry(at: model.activeProjectPath),
              let file = try ProjectFiles(project: project).entry(at: "Controls Checklist.md") else {
            throw TerminalInteractionProbe.Failure("The registered fixture file is unavailable")
        }
        guard let terminal = model.activeSpace.terminalState, model.barSpaceIDs.count == 8 else {
            throw TerminalInteractionProbe.Failure("The fixture is missing its Shell or its eight Space keys")
        }
        // Avoid exposing the developer's host name in the reference screens.
        try await Task.sleep(for: .milliseconds(650))
        guard terminal.paste(text: " PS1='Controls > '; clear; printf 'Flight Controls\\n\\n  Inspect the calibration results.\\n\\n'"),
              terminal.sendKey(.enter) else { throw TerminalInteractionProbe.Failure("Missing fixture prompt") }
        try await Task.sleep(for: .milliseconds(350))
        // A request awaiting inspection. Only Decline is invoked.
        model.queueTrashApproval(file, project: project)
        model.closeFloatingWindow(.approvals)
        var report = [String]()
        func record(_ name: String) async throws {
            try await Task.sleep(for: .milliseconds(390))
            window.displayIfNeeded()
            try capture(name)
        }
        func sendKey(_ characters: String, code: UInt16) throws {
            guard let sheet = window.openModal, let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                  timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                  characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else {
                throw TerminalInteractionProbe.Failure("The Workstation sheet is missing its window")
            }
            if !sheet.performKeyEquivalent(with: key) { NSApp.sendEvent(key) }
        }
        for size in [CGSize(width: 1440, height: 900), WorkspaceView.minimumWindowSize] {
            window.setFrame(CGRect(origin: window.frame.origin, size: size), display: true)
            guard window.frame.size == size else { throw TerminalInteractionProbe.Failure("Wrong Workstation window size") }
            for preset in [LookPreset.midnightGlass, .paperStudio] {
                model.selectLook(preset)
                let prefix = "\(preset.rawValue)-\(Int(size.width))"
                model.openProjects()
                try await record(prefix + "-projects")
                model.browseProjectFiles(for: project)
                guard model.openWindows.suffix(2).elementsEqual([.projects, .files]) else {
                    throw TerminalInteractionProbe.Failure("The two actual drawers did not open together")
                }
                try await record(prefix + "-drawers")
                model.closeProjectFiles()
                model.closeProjects(restoreFocus: false)
                model.openSettings()
                try await record(prefix + "-settings")
                model.closeFloatingWindow(.settings, restoreFocus: false)
                model.lookCategory = .icons
                model.openFloatingWindow(.looks)
                try await record(prefix + "-looks")
                model.closeFloatingWindow(.looks, restoreFocus: false)
                model.openFloatingWindow(.exploreAgents)
                try await record(prefix + "-agents")
                model.closeFloatingWindow(.exploreAgents, restoreFocus: false)
                model.showApprovals()
                try await record(prefix + "-approvals")
                model.closeFloatingWindow(.approvals, restoreFocus: false)
                model.openCommandPalette()
                try await record(prefix + "-commands")
                guard (window.firstResponder as? NSTextView)?.isFieldEditor == true else {
                    throw TerminalInteractionProbe.Failure("The Workstation palette did not focus its search field")
                }
                try sendKey("\u{1b}", code: 53)
                try await Task.sleep(for: .milliseconds(120))
                guard model.workspaceSheet == nil else { throw TerminalInteractionProbe.Failure("Escape left the palette open") }
                var allowed: Bool?
                guard model.ask(WorkspaceConfirmation(
                    title: "Close calibration session?", message: "The running calibration session will end. Its saved project files stay on this Mac.",
                    confirmTitle: "Close Session", confirm: { allowed = true }, cancel: { allowed = false }))
                else { throw TerminalInteractionProbe.Failure("The Workstation confirmation did not open") }
                try await record(prefix + "-confirmation")
                try sendKey("\t", code: 48)
                guard window.firstResponder !== terminal.attachedPlatformView else {
                    throw TerminalInteractionProbe.Failure("Tab reached the Shell behind the confirmation")
                }
                try sendKey("\r", code: 36)
                for _ in 0..<20 where allowed == nil { try await Task.sleep(for: .milliseconds(50)) }
                guard allowed == false, model.activeSpace.terminalState === terminal else {
                    throw TerminalInteractionProbe.Failure("Default answer or Shell retention failed for \(prefix)")
                }
                report.append("\(prefix) | both drawers with long project and branch; eight Spaces; Settings, Looks, Explore Agents, Approvals, command palette, confirmation; palette search focused, Escape closed it, Tab stayed inside the confirmation, Return chose Cancel, Shell retained.")
            }
        }
        if let request = model.approvals.first { model.resolveApproval(request.id, allow: false) }
        guard FileManager.default.fileExists(atPath: file.url.path) else { throw TerminalInteractionProbe.Failure("The declined file action ran") }
        try (report.joined(separator: "\n") + "\n").write(to: directory.appendingPathComponent("workstation-surfaces-report.txt"),
            atomically: true, encoding: .utf8)
    }
}
