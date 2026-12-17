import AppKit
import Carbon
import ForeloopCore

extension PilotModel {
    func quitInventory() -> (agents: [QuitRecovery.Session], jobs: Int) {
        let census = QuitProcessCensus()
        let (agents, livePIDs) = liveAgentInventory()
        return (agents, census.busyShells(excluding: livePIDs).count)
    }

    func liveAgentInventory(includingStarting: Bool = false) -> ([QuitRecovery.Session], Set<pid_t>) {
        var livePIDs = Set<pid_t>()
        var agents: [QuitRecovery.Session] = []
        for runtime in spaces {
            for pane in runtime.panes where pane.runsAgent && (includingStarting || pane.state.surface != nil) {
                if let pid = quitProcessTracker.pid(for: pane.id) {
                    guard quitProcessTracker.isLive(pid, paneID: pane.id) else { continue }
                    livePIDs.insert(pid)
                }
                let directory = pane.state.workingDirectory.flatMap { path in
                    path.hasPrefix("/") && !SafetyGuards.isExcludedPath(path)
                        && path.rangeOfCharacter(from: .controlCharacters) == nil ? path : nil
                } ?? pane.directory
                let conversation = conversations[pane.id]
                agents.append(.init(id: pane.id, spaceID: runtime.id, name: runtime.definition.name, directory: directory,
                                    conversation: conversation?.id, startsFresh: conversation?.isEmpty == true,
                                    resumeChoice: paneResumeChoices[pane.id] ?? .automatic))
            }
        }
        return (agents, livePIDs)
    }
}

extension PilotAppDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, !finishingProbe else { return .terminateNow }
        let reason = NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: AEKeyword(kAEQuitReason))?.enumCodeValue
        let systemQuit = reason.map { [kAERestart, kAEShutDown, kAEReallyLogOut, kAELogOut, kAEQuitAll].contains($0) } == true
        if !systemQuit, model.sessionSummaries.isFinishingQuit { return .terminateCancel }
        if !systemQuit, model.sessionSummaries.current != nil { showWorkspace?(); return .terminateCancel }
        if allowsQuit && !systemQuit { return finishUserQuit(model, sender: sender) }
        if systemQuit {
            model.sessionSummaries.stopAutomatic()
            model.saveWorkspaceSnapshot()
            do { try model.saveQuitRecovery(model.quitInventory().agents) } catch { model.recordQuitRecoveryWriteError() }
            _ = model.stopManagedChannelsForQuit()
            return .terminateNow
        }
        if quitQuestionOpen { return .terminateCancel }
        let inventory = model.quitInventory()
        let channels = model.managedChannelQuitCounts
        guard !inventory.agents.isEmpty || inventory.jobs > 0 || channels.running + channels.waiting > 0 else {
            // A finished process can still own readable scrollback when its window is closed.
            if model.sessionSummaries.isGenerating || model.spaces.contains(where: { $0.panes.contains(where: \.runsAgent) }) {
                return finishUserQuit(model, sender: sender)
            }
            do { try model.saveQuitRecovery([]) }
            catch { model.recordQuitRecoveryWriteError() }
            return .terminateNow
        }
        if model.terminalSettings.confirmQuitWithSessions == false {
            return finishUserQuit(model, sender: sender)
        }
        showWorkspace?()
        let groups = Dictionary(grouping: inventory.agents, by: \.name)
        var names = groups.keys.sorted().map { name in
            let count = groups[name]?.count ?? 1
            return count == 1 ? name : InterfaceLanguage.format("%@ (%@ sessions)", name, String(count))
        }
        if inventory.jobs > 0 { names.append(inventory.jobs == 1 ? InterfaceLanguage.text("one Shell job") : InterfaceLanguage.format("%@ Shell jobs", String(inventory.jobs))) }
        if channels.running > 0 { names.append(channels.running == 1 ? InterfaceLanguage.text("one active Channel run") : InterfaceLanguage.format("%@ active Channel runs", String(channels.running))) }
        if channels.waiting > 0 { names.append(channels.waiting == 1 ? InterfaceLanguage.text("one waiting Channel run") : InterfaceLanguage.format("%@ waiting Channel runs", String(channels.waiting))) }
        let list = ListFormatter.localizedString(byJoining: names)
        let previous = model.confirmation
        let question = WorkspaceConfirmation(title: "Quit Foreloop?", message: InterfaceLanguage.format("Quitting will end %@.", list), confirmTitle: "Quit",
                                             confirm: { [weak self] in
            guard let self else { return }
            quitQuestionOpen = false
            allowsQuit = true
            sender.terminate(nil)
        }, cancel: { [weak self] in
            self?.quitQuestionOpen = false
            if let previous { _ = model.ask(previous) }
        })
        model.showQuitConfirmation(question)
        quitQuestionOpen = true
        return .terminateCancel
    }

    private func finishUserQuit(_ model: PilotModel, sender: NSApplication) -> NSApplication.TerminateReply {
        if !reviewedQuitSummaries {
            let offers = model.spaces.flatMap { runtime in model.summaryOffers(runtime.panes, in: runtime) }
            if model.sessionSummaryMode != .ask {
                reviewedQuitSummaries = true
                model.queueSummaries(offers, finish: {}, cancel: nil)
            } else if !offers.isEmpty {
                showWorkspace?()
                let previous = model.workspaceSheet
                model.workspaceSheet = nil
                model.queueSummaries(offers, finish: { [weak self] in
                    self?.reviewedQuitSummaries = true
                    self?.allowsQuit = true
                    DispatchQueue.main.async { sender.terminate(nil) }
                }, cancel: { [weak self] in
                    self?.allowsQuit = false
                    if let previous { model.workspaceSheet = previous }
                })
                return .terminateCancel
            }
        }
        if model.sessionSummaries.isGenerating {
            model.sessionSummaries.finishForQuit { [weak self] in
                self?.allowsQuit = true
                DispatchQueue.main.async { sender.terminate(nil) }
            }
            return .terminateCancel
        }
        if !preparedQuitRecovery {
            model.saveWorkspaceSnapshot()
            do { try model.saveQuitRecovery(model.quitInventory().agents); preparedQuitRecovery = true }
            catch { return askToQuitWithoutSaving(model, sender: sender) }
        }
        let jobs = model.stopManagedChannelsForQuit()
        guard !jobs.isEmpty else { return .terminateNow }
        guard !quitQuestionOpen else { return .terminateCancel }
        quitQuestionOpen = true
        // Resume from the normal main run loop. AppKit's deferred-termination loop stalls MainActor work.
        Task { @MainActor in
            for job in jobs { await job.value }
            quitQuestionOpen = false
            allowsQuit = true
            sender.terminate(nil)
        }
        return .terminateCancel
    }

    private func askToQuitWithoutSaving(_ model: PilotModel, sender: NSApplication) -> NSApplication.TerminateReply {
        showWorkspace?()
        quitQuestionOpen = true
        model.showQuitConfirmation(WorkspaceConfirmation(title: "Quit without a recovery notice?",
            message: "Foreloop couldn’t save the list of sessions. If you quit now, you can reopen the agents yourself.",
            confirmTitle: "Quit Anyway", confirm: { [weak self] in
                self?.preparedQuitRecovery = true
                self?.allowsQuit = true
                self?.quitQuestionOpen = false
                sender.terminate(nil)
            }, cancel: { [weak self] in
                self?.allowsQuit = false
                self?.reviewedQuitSummaries = false
                self?.quitQuestionOpen = false
            }))
        return .terminateCancel
    }
}
