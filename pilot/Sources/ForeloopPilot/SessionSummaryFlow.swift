import AppKit
import ForeloopCore
import Foundation

struct SessionSummaryOffer: Identifiable, Sendable {
    let id: UUID
    let pane: UUID
    let spaceID: String
    let summary: SessionSummary
    let project: URL?
    var excerpt: String

    @MainActor init(pane: TerminalPane, runtime: SpaceRuntime, project: URL?) {
        spaceID = runtime.id
        let summary = SessionSummary(agent: runtime.definition.name)
        self.id = summary.id
        self.summary = summary
        self.pane = pane.id
        self.project = project
        excerpt = Self.excerpt(for: pane)
    }

    @MainActor static func excerpt(for pane: TerminalPane) -> String {
        var text = ""
        if let size = pane.state.surfaceSize, let surface = pane.state.surface, size.columns > 0, size.rows > 0 {
            let columns = Int(size.columns)
            let total = Int(min(UInt64(Int32.max), pane.state.scrollbar?.total ?? UInt64(size.rows)))
            let start = max(0, total - 100)
            if total > start {
                text = surface.readCells((start * columns)...(total * columns - 1), columns: columns)?.text ?? ""
            }
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                text = surface.readCells(0...(Int(size.rows) * columns - 1), columns: columns, viewport: true)?.text ?? ""
            }
        }
        return String(CommandOutputParser.plainText(text).suffix(8_000))
    }
}

@MainActor
final class SessionSummaryFlow: ObservableObject {
    struct Batch {
        var offers: [SessionSummaryOffer]
        let panes: Set<UUID>
        let closed: ((UUID) -> Bool)?
        let finish: () -> Void
        let cancel: (() -> Void)?
    }
    @Published private(set) var batches: [Batch] = []
    var current: SessionSummaryOffer? { batches.first?.offers.first }
    var canCancel: Bool { batches.first?.cancel != nil }

    func contains(_ id: UUID) -> Bool {
        batches.contains { $0.panes.contains(id) } || automatic.contains { $0.offer.pane == id }
    }

    func enqueue(_ offers: [SessionSummaryOffer], closed: ((UUID) -> Bool)?, finish: @escaping () -> Void, cancel: (() -> Void)?) {
        guard !offers.isEmpty else { finish(); return }
        batches.append(Batch(offers: offers, panes: Set(offers.map(\.pane)), closed: closed, finish: finish, cancel: cancel))
    }

    func advance(cancel: Bool) {
        guard !batches.isEmpty else { return }
        if cancel, let action = batches[0].cancel {
            batches.removeFirst()
            action()
        } else {
            batches[0].offers.removeFirst()
            if batches[0].offers.isEmpty { batches.removeFirst().finish() }
        }
    }

    func finishPending() {
        let pending = batches
        batches.removeAll()
        for batch in pending { batch.finish() }
    }

    // An automatic job owns a snapshot, never a live terminal or a model selection.
    private struct Job {
        let offer: SessionSummaryOffer
        let provider: SessionSummaryProvider
        let binary: String?
        let archive: URL?
    }

    private var automatic: [Job] = []
    private var worker: Task<Void, Never>?
    private var quitDeadline: Task<Void, Never>?
    private var resumeQuit: (() -> Void)?
    @Published private(set) var isFinishingQuit = false
    @Published var notice: String?
    var isGenerating: Bool { worker != nil }

    func schedule(_ offer: SessionSummaryOffer, provider: SessionSummaryProvider, binary: String?, archive: URL?) {
        guard !offer.excerpt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !automatic.contains(where: { $0.offer.pane == offer.pane }) else { return }
        if provider == .local && !SessionSummaryGenerator.localAvailable {
            notice = InterfaceLanguage.text("No summary saved. Apple Intelligence is unavailable.")
            return
        }
        guard provider == .local || binary != nil else {
            notice = InterfaceLanguage.text("Couldn’t generate a session summary.")
            return
        }
        automatic.append(Job(offer: offer, provider: provider, binary: binary, archive: archive))
        guard worker == nil else { return }
        // Process one pane at a time so a multi-tab close never launches a burst of agent CLIs.
        worker = Task { [weak self] in
            guard !Task.isCancelled else { return }
            while let job = self?.automatic.first {
                await self?.generate(job)
                guard !Task.isCancelled else { return }
                self?.automatic.removeFirst()
            }
            self?.worker = nil
            self?.finishQuitIfNeeded()
        }
    }

    private func generate(_ job: Job) async {
        let text: String
        do {
            try Task.checkCancellation()
            text = try await SessionSummaryGenerator.generate(job.offer.excerpt, provider: job.provider,
                codex: job.provider == .codex ? job.binary : nil, claude: job.provider == .claude ? job.binary : nil)
            try Task.checkCancellation()
        } catch {
            if !Task.isCancelled { notice = InterfaceLanguage.text("Couldn’t generate a session summary.") }
            return
        }
        do {
            let offer = job.offer, archive = job.archive
            try await Task.detached(priority: .utility) {
                if let project = offer.project {
                    guard ProjectRegistry.existingFolder(project)?.path == project.path else { throw CocoaError(.fileWriteNoPermission) }
                    try offer.summary.saveAutomatically(text, to: project)
                } else if let archive {
                    try offer.summary.saveLocally(text, in: archive)
                } else { throw CocoaError(.fileWriteNoPermission) }
            }.value
        } catch {
            if !Task.isCancelled { notice = InterfaceLanguage.text("Couldn’t save a session summary.") }
        }
    }

    func stopAutomatic() {
        worker?.cancel()
        worker = nil
        automatic.removeAll()
        notice = nil
        finishQuitIfNeeded()
    }

    /// Return control to the normal AppKit run loop while the last writes drain.
    func finishForQuit(_ finish: @escaping () -> Void) {
        guard !isFinishingQuit else { return }
        guard isGenerating else { finish(); return }
        isFinishingQuit = true
        resumeQuit = finish
        quitDeadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(45)) } catch { return }
            self?.stopAutomatic()
        }
    }

    private func finishQuitIfNeeded() {
        guard let finish = resumeQuit else { return }
        quitDeadline?.cancel()
        quitDeadline = nil
        resumeQuit = nil
        isFinishingQuit = false
        finish()
    }
}

@MainActor
extension PilotModel {
    var summaryArchiveDirectory: URL? {
        terminalSettingsURL?.deletingLastPathComponent().appendingPathComponent("Session Summaries", isDirectory: true)
    }

    func summaryOffers(_ panes: [TerminalPane], in runtime: SpaceRuntime) -> [SessionSummaryOffer] {
        guard sessionSummaryMode != .off, !sessionSummaries.isFinishingQuit else { return [] }
        return panes.compactMap { pane in
            let path = pane.state.workingDirectory ?? pane.directory
            guard pane.runsAgent, !sessionSummaries.contains(pane.id),
                  !SafetyGuards.isExcludedPath(path), !SafetyGuards.isExcludedPath(pane.directory) else { return nil }
            let directory = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
            guard !SafetyGuards.isExcludedPath(directory.path) else { return nil }
            let launch = URL(fileURLWithPath: pane.directory, isDirectory: true)
            let project = projects.summaryProject(launch: launch, current: directory)
            return SessionSummaryOffer(pane: pane, runtime: runtime, project: project)
        }
    }

    func reviewSessionClose(_ panes: [TerminalPane], in runtime: SpaceRuntime, finish: @escaping () -> Void) {
        guard !panes.contains(where: { sessionSummaries.contains($0.id) }) else { return }
        let offers = summaryOffers(panes, in: runtime)
        if sessionSummaryMode == .ask {
            queueSummaries(offers, closed: { id in !runtime.panes.contains(where: { $0.id == id }) },
                           finish: finish, cancel: {})
        } else {
            // Removing a Space may fail to save its new bar. Spend a turn only for panes that closed.
            finish()
            for offer in offers where !runtime.panes.contains(where: { $0.id == offer.pane }) {
                scheduleSummary(offer)
            }
        }
    }

    func queueSummaries(_ offers: [SessionSummaryOffer], closed: ((UUID) -> Bool)? = nil, finish: @escaping () -> Void, cancel: (() -> Void)?) {
        guard sessionSummaryMode == .ask else {
            for offer in offers { scheduleSummary(offer) }
            finish()
            return
        }
        sessionSummaries.enqueue(offers, closed: closed, finish: finish, cancel: cancel)
        presentNextSummary()
    }

    private func scheduleSummary(_ offer: SessionSummaryOffer) {
        guard let provider = sessionSummaryMode.automaticProvider(for: offer.spaceID) else {
            if sessionSummaryMode == .agentPlan {
                sessionSummaries.notice = InterfaceLanguage.text("No summary saved. This agent has no supported plan.")
            }
            return
        }
        let binary = spaces.first { $0.id == offer.spaceID }?.resolution.binaryPath
        sessionSummaries.schedule(offer, provider: provider, binary: binary, archive: summaryArchiveDirectory)
    }

    func applySummaryMode(_ mode: SessionSummaryMode, offerID: UUID, excerpt: String) -> Bool {
        guard mode != .ask, sessionSummaries.current?.id == offerID, setSessionSummaryMode(mode) else { return false }
        let pending = sessionSummaries.batches
        sessionSummaries.finishPending()
        if mode != .off {
            for batch in pending {
                for var offer in batch.offers where batch.closed?(offer.pane) != false {
                    if offer.id == offerID { offer.excerpt = excerpt }
                    scheduleSummary(offer)
                }
            }
        }
        if workspaceSheet == .sessionSummary { workspaceSheet = nil }
        return true
    }

    func presentNextSummary() {
        guard sessionSummaries.current != nil, workspaceSheet == nil, confirmation == nil else { return }
        defocusTerminal()
        workspaceSheet = .sessionSummary
    }

    func finishCurrentSummary(cancel: Bool = false) {
        sessionSummaries.advance(cancel: cancel)
        if sessionSummaries.current == nil, workspaceSheet == .sessionSummary { workspaceSheet = nil }
        else { presentNextSummary() }
    }
}
