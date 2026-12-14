import ForeloopCore
import Foundation

extension PilotModel {
    func loadQuitRecovery() {
        guard let quitRecoveryURL else { return }
        do {
            savedRecovery = try QuitRecovery.read(from: quitRecoveryURL)
            pendingQuitRecovery = savedRecovery
        } catch {
            recoveryWriteBlocked = true
            recordRecoveryReadError()
        }
    }

    /// Keep live state separate from the notice that still needs an answer.
    /// Clean termination replaces the live markers only after quit is confirmed.
    func refreshAgentCheckpoint() {
        guard terminalSettings.restoresWorkspace, !endingRecovery, !recoveryWriteBlocked else { return }
        let agents = liveAgentInventory(includingStarting: true).0
        do { try storeRecovery(agents, interrupted: true) }
        catch { recordQuitRecoveryWriteError() }
    }

    func saveQuitRecovery(_ ended: [QuitRecovery.Session]) throws {
        if terminalSettings.restoresWorkspace { try storeRecovery(ended, interrupted: false) }
        endingRecovery = true
    }

    private func storeRecovery(_ live: [QuitRecovery.Session], interrupted: Bool) throws {
        guard let quitRecoveryURL else { return }
        guard !recoveryWriteBlocked else { throw CocoaError(.fileReadCorruptFile) }
        let waiting = pendingQuitRecovery ?? QuitRecovery(sessions: [])
        var layouts: [String: RecoveryLayout] = [:]
        if terminalSettings.restoresWorkspace {
            for space in spaces where space.id != "shell" && !space.tabs.isEmpty {
                layouts[space.id] = RecoveryLayout(tabs: space.tabs, selectedTabID: space.activeTabID)
            }
        }
        let record = waiting.checkpoint(live, layouts: layouts, interrupted: interrupted)
        let next = record.sessions.isEmpty ? nil : record
        guard savedRecovery != next else { return }
        try record.write(to: quitRecoveryURL)
        savedRecovery = next
    }

    @discardableResult
    func presentQuitRecovery() -> Bool { presentQuitRecovery(problem: nil) }

    @discardableResult
    private func presentQuitRecovery(problem: String?) -> Bool {
        guard let recovery = pendingQuitRecovery, !recovery.sessions.isEmpty else { return false }
        let names = Dictionary(grouping: recovery.sessions, by: \.name).sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
            .map { name, panes in panes.count == 1 ? name : "\(name) (\(panes.count))" }
        let summary = ListFormatter.localizedString(byJoining: names)
        let shell: String = switch restoredShellPaneCount {
        case 0: "No Shell panes were restored."
        case 1: "One Shell pane reopened."
        default: "\(restoredShellPaneCount) Shell panes reopened."
        }
        let interrupted = recovery.sessions.contains { $0.interrupted == true }
        let status = interrupted ? "Foreloop closed unexpectedly. Saved sessions include \(summary)." : "\(summary) ended when Foreloop quit."
        let continuation = recovery.sessions.contains { !$0.mayContinue }
            ? "Panes that shared an agent and folder start fresh."
            : "Supported agents can continue the last conversation."
        let message = problem ?? "\(status) \(shell) Restart opens the agents in their previous folders. \(continuation)"
        var question = WorkspaceConfirmation(title: "Previous sessions", message: message,
                                             confirmTitle: problem == nil ? "Restart Sessions" : "Retry",
                                             confirm: { [weak self] in self?.restartQuitRecovery() },
                                             cancel: { [weak self] in self?.dismissQuitRecovery() })
        question.cancelTitle = "Dismiss"
        return ask(question)
    }

    func dismissQuitRecovery() {
        let previous = pendingQuitRecovery
        pendingQuitRecovery = nil
        do {
            try storeRecovery(terminalSettings.restoresWorkspace ? liveAgentInventory(includingStarting: true).0 : [], interrupted: true)
        } catch {
            pendingQuitRecovery = previous
            var question = WorkspaceConfirmation(title: "Previous sessions",
                                                 message: "Foreloop couldn’t clear the saved notice. It will appear the next time Foreloop opens.",
                                                 confirmTitle: "Try Dismissing Again",
                                                 confirm: { [weak self] in self?.dismissQuitRecovery() })
            question.cancelTitle = "Close"
            ask(question)
        }
    }

    func restartQuitRecovery() {
        guard let recovery = pendingQuitRecovery else { return }
        var folders: [UUID: URL] = [:]
        for session in recovery.sessions {
            folders[session.id] = ProjectRegistry.existingFolder(URL(fileURLWithPath: session.directory, isDirectory: true))
        }
        var deferred = Set<UUID>()
        if terminalSettings.restoresWorkspace {
            let available = Set(folders.keys)
            for layout in (recovery.layouts ?? [:]).values {
                deferred.formUnion(layout.deferredPanes(available: available))
            }
        }
        var remaining = recovery.sessions
        var opened = Set<UUID>()
        for session in recovery.sessions {
            guard let runtime = spaces.first(where: { $0.id == session.spaceID }) else { continue }
            if !runtime.panes.contains(where: { $0.id == session.id }) {
                guard !deferred.contains(session.id), let folder = folders[session.id] else { continue }
                if runtime.resolution.binaryPath.map({ FileManager.default.isExecutableFile(atPath: $0) }) != true {
                    runtime.updateResolution(CLIResolver.resolve(candidates: runtime.definition.binaryCandidates,
                                                                 searchPaths: CLIResolver.defaultSearchPaths()))
                }
                guard runtime.resolution.isInstalled else { continue }
                let occupied = runtime.panes.contains { pane in
                    session.sharesDirectory(with: pane.directory) || pane.state.workingDirectory.map(session.sharesDirectory(with:)) == true
                }
                launchPane(in: runtime, directory: folder.path, restoredID: session.id,
                           extraArguments: occupied ? [] : session.continuationArguments)
                guard runtime.panes.contains(where: { $0.id == session.id }) else { continue }
            }
            remaining.removeAll { $0.id == session.id }
            opened.insert(session.id)
        }
        if terminalSettings.restoresWorkspace {
            for runtime in spaces {
                if let layout = recovery.layouts?[runtime.id] {
                    runtime.restoreAgentTabs(layout, opened: opened)
                }
            }
            finishAgentRestore()
        }
        pendingQuitRecovery = remaining.isEmpty ? nil : recovery.retaining(Set(remaining.map(\.id)))
        do {
            let live = terminalSettings.restoresWorkspace ? liveAgentInventory(includingStarting: true).0 : []
            try storeRecovery(live, interrupted: true)
        } catch {
            pendingQuitRecovery = recovery
            presentQuitRecovery(problem: "Foreloop couldn’t save restart progress. Retry will keep panes that already opened.")
            return
        }
        if !remaining.isEmpty {
            let names = Set(remaining.map(\.name)).sorted()
            let summary = ListFormatter.localizedString(byJoining: names)
            presentQuitRecovery(problem: "\(summary) couldn’t restart. Check that each CLI is installed and its previous folder is available, then retry.")
        }
    }
}
