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
        func names(_ sessions: [QuitRecovery.Session]) -> String {
            ListFormatter.localizedString(byJoining: Dictionary(grouping: sessions, by: \.name)
                .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
                .map { name, panes in panes.count == 1 ? name : "\(name) (\(panes.count))" })
        }
        let shell: String = switch restoredShellPaneCount {
        case 0: InterfaceLanguage.text("No Shell panes were restored.")
        case 1: InterfaceLanguage.text("One Shell pane reopened.")
        default: InterfaceLanguage.format("%@ Shell panes reopened.", String(restoredShellPaneCount))
        }
        let interrupted = recovery.sessions.contains { $0.interrupted == true }
        let status = InterfaceLanguage.format(interrupted ? "Foreloop closed unexpectedly. Saved sessions include %@."
                                                  : "%@ ended when Foreloop quit.", names(recovery.sessions))
        // Each agent is named beside what its panes will show, so only those that start fresh say so.
        let returns = Dictionary(grouping: recovery.sessions) { session in
            switch returnAfterRestart(session) {
            case .conversation: "Continue their own conversation: %@."
            case .latest: "Continue the latest conversation in the folder: %@."
            case .fresh: "Start fresh: %@."
            }
        }.sorted { $0.key < $1.key }.map { InterfaceLanguage.format($0, names($1)) }
        let restart = InterfaceLanguage.text("Restart opens the agents in their previous folders.")
        let message = problem ?? ([[status, shell, restart].joined(separator: " ")] + returns).joined(separator: "\n")
        var question = WorkspaceConfirmation(title: InterfaceLanguage.text("Previous sessions"), message: message,
                                             confirmTitle: InterfaceLanguage.text(problem == nil ? "Restart Sessions" : "Retry"),
                                             confirm: { [weak self] in self?.restartQuitRecovery() },
                                             cancel: { [weak self] in self?.dismissQuitRecovery() })
        question.cancelTitle = InterfaceLanguage.text("Dismiss")
        return ask(question)
    }

    /// What a saved pane will show, with the panes open now in mind. No conversation opens in two panes.
    private func returnAfterRestart(_ session: QuitRecovery.Session) -> QuitRecovery.Session.Return {
        let open = spaces.first { $0.id == session.spaceID }?.panes ?? []
        switch session.returns {
        case .conversation(let id):
            return open.contains { conversations[$0.id]?.id == id } ? .fresh : session.returns
        case .latest:
            let occupied = open.contains { pane in
                session.sharesDirectory(with: pane.directory) || pane.state.workingDirectory.map(session.sharesDirectory(with:)) == true
            }
            return occupied ? .fresh : .latest
        case .fresh: return .fresh
        }
    }

    func dismissQuitRecovery() {
        let previous = pendingQuitRecovery
        pendingQuitRecovery = nil
        do {
            try storeRecovery(terminalSettings.restoresWorkspace ? liveAgentInventory(includingStarting: true).0 : [], interrupted: true)
        } catch {
            pendingQuitRecovery = previous
            var question = WorkspaceConfirmation(title: InterfaceLanguage.text("Previous sessions"),
                                                 message: InterfaceLanguage.text("Foreloop couldn’t clear the saved notice. It will appear the next time Foreloop opens."),
                                                 confirmTitle: InterfaceLanguage.text("Try Dismissing Again"),
                                                 confirm: { [weak self] in self?.dismissQuitRecovery() })
            question.cancelTitle = InterfaceLanguage.text("Close")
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
                let returns = returnAfterRestart(session)
                launchPane(in: runtime, directory: folder.path, restoredID: session.id,
                           extraArguments: returns == .fresh ? [] : session.continuationArguments)
                guard runtime.panes.contains(where: { $0.id == session.id }) else { continue }
                paneResumeChoices[session.id] = session.resumeChoice
                if case .conversation(let id) = returns { expect(id, in: session.id) }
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
            presentQuitRecovery(problem: InterfaceLanguage.text("Foreloop couldn’t save restart progress. Retry will keep panes that already opened."))
            return
        }
        if !remaining.isEmpty {
            let names = Set(remaining.map(\.name)).sorted()
            let summary = ListFormatter.localizedString(byJoining: names)
            presentQuitRecovery(problem: InterfaceLanguage.format("%@ couldn’t restart. Check that each CLI is installed and its previous folder is available, then retry.", summary))
        }
    }
}
