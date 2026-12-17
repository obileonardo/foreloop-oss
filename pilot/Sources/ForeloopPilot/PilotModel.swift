import AppKit
import Carbon.HIToolbox
import Combine
import Darwin
import ForeloopCore
import Foundation
import GhosttyTerminal
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SpaceRuntime: Identifiable, ObservableObject {
    enum TerminalStatus: String {
        case unavailable = "Unavailable"
        case ready = "Ready"
        case starting = "Starting"
        case open = "Open"
        case finished = "Finished"
        case failed = "Failed"

        /// The state in plain words for headers: what the person can do about it, not the PTY's state.
        var label: String {
            switch self {
            case .open: InterfaceLanguage.text("Running")
            case .finished: InterfaceLanguage.text("Finished")
            case .failed: InterfaceLanguage.text("Failed")
            case .starting: InterfaceLanguage.text("Starting")
            case .ready: InterfaceLanguage.text("Not started")
            case .unavailable: InterfaceLanguage.text("Not installed")
            }
        }
    }

    let definition: SpaceDefinition
    @Published private(set) var resolution: CLIResolution
    @Published private(set) var panes: [TerminalPane] = []
    @Published private(set) var tabs: [TerminalTab] = []
    @Published private(set) var activeTabID: UUID?
    @Published var zoomedPaneID: UUID?
    @Published var floatingPane: FloatingPane?
    @Published var paneDropPreview: PaneDrop?
    @Published var paneSignals: [UUID: AttentionSignal] = [:]
    var terminalBounds = CGRect.zero
    var paneButtons: [UUID: CGRect] = [:]
    var draggingPane: UUID?
    @Published private(set) var reportedDirectory: String?
    @Published private(set) var hasTerminalGrid = false
    /// What this Space's agent is waiting on while the Space is out of sight (D-046). Set by `PilotModel`, cleared when
    /// the person opens the Space.
    @Published var attention: SpaceAttention?
    /// The panes whose agent is working on a prompt the person sent: from Claude's prompt hook to its turn's end
    /// (#98). Severance's Bins lid stays shut while any is.
    @Published private(set) var turnPanes: Set<UUID> = []
    /// Panes whose program ended by itself, and how. Their last screen stays until a key closes it.
    @Published private(set) var ended: [UUID: PaneOutcome] = [:]
    /// Prompts sent in this Space, counted so its Bins lid can show each one dropping in.
    @Published private(set) var promptsSent = 0
    private var lastPromptDropAt: Date?
    var turnInProgress: Bool { !turnPanes.isEmpty }
    /// When this Space's session began: its first terminal opening after it had none. Cleared when its last closes.
    private(set) var sessionStartedAt: Date?

    private var terminalObservations: Set<AnyCancellable> = []
    private var commandObservations: [UUID: AnyCancellable] = [:]
    private var directoryObservations: [UUID: AnyCancellable] = [:]
    private var titleObservations: [UUID: AnyCancellable] = [:]
    /// What runs in each pane, by its terminal's own title. Kept only while the pane is open.
    @Published private(set) var programs: [UUID: String] = [:]
    var onWorkspaceChange: (() -> Void)?

    nonisolated var id: String { definition.id }

    func beginTurn(in pane: UUID) {
        turnPanes.insert(pane)
        let now = Date()
        if let last = lastPromptDropAt, now.timeIntervalSince(last) < 0.65 {
            return
        }
        lastPromptDropAt = now
        promptsSent &+= 1
    }

    /// Triggers the Severance MDR bin intake animation on local prompt submission (debounced so a
    /// matching hook arriving milliseconds later never double-fires).
    func recordPromptDrop() {
        let now = Date()
        if let last = lastPromptDropAt, now.timeIntervalSince(last) < 0.65 {
            return
        }
        lastPromptDropAt = now
        promptsSent &+= 1
    }

    func endTurn(in pane: UUID) {
        if turnPanes.contains(pane) { turnPanes.remove(pane) }
    }

    /// Forgets every turn, when attention alerts turn off and no turn's end would arrive.
    func endAllTurns() {
        if !turnPanes.isEmpty { turnPanes = [] }
    }

    var activeTab: TerminalTab? { tabs.first { $0.id == activeTabID } }
    var activePane: TerminalPane? { panes.first { $0.id == activeTab?.selectedPaneID } }
    var terminalState: TerminalViewState? { activePane?.state }
    var sessionDirectory: String? { activePane?.directory }

    var terminalStatus: TerminalStatus {
        // A terminal can run before the CLI is installed: its own install command, for example.
        guard let pane = activePane else { return resolution.isInstalled ? .ready : .unavailable }
        if let outcome = ended[pane.id] { return outcome == .finished ? .finished : .failed }
        return hasTerminalGrid ? .open : .starting
    }

    /// A session is running in this Space: at least one terminal pane is open and its program has not ended.
    var isRunning: Bool { panes.contains { ended[$0.id] == nil } }

    func end(_ pane: UUID, _ outcome: PaneOutcome) {
        guard panes.contains(where: { $0.id == pane }) else { return }
        ended[pane] = outcome
        endTurn(in: pane)
    }

    init(definition: SpaceDefinition, resolution: CLIResolution) {
        self.definition = definition
        self.resolution = resolution
    }

    /// Records a CLI found after an install, without closing the terminal that ran it.
    func updateResolution(_ next: CLIResolution) {
        if resolution != next { resolution = next }
    }

    func add(_ pane: TerminalPane, split: TerminalSplit?) {
        if panes.isEmpty { sessionStartedAt = .now }
        cancelPaneDrag()
        floatingPane = nil
        zoomedPaneID = nil
        panes.append(pane)
        if let split, let index = activeTabIndex {
            let tab = tabs[index]
            tabs[index].layout = tab.layout.inserting(pane.id, beside: tab.selectedPaneID, direction: split)
            tabs[index].selectedPaneID = pane.id
        } else {
            let tab = TerminalTab(pane: pane)
            tabs.append(tab)
            activeTabID = tab.id
        }
        observeTerminal()
        // The engine publishes a title before it stores it, and agents turn a mark in theirs several times a second, so
        // only a change of the words reaches the tabs.
        let known = [definition.name, definition.id, (resolution.binaryPath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "")]
        titleObservations[pane.id] = pane.state.$title.map { TerminalTab.program(inTitle: $0, ignoring: known) }.removeDuplicates()
            .sink { [weak self, id = pane.id] in
                guard let self, programs[id] != $0 else { return }
                programs[id] = $0
            }
        directoryObservations[pane.id] = pane.state.$workingDirectory.dropFirst().removeDuplicates().sink { [weak self] _ in
            // Tab titles and previews also observe panes outside the selected tab.
            self?.objectWillChange.send()
            self?.onWorkspaceChange?()
        }
        onWorkspaceChange?()
    }

    func selectTab(_ id: UUID) {
        guard id != activeTabID, tabs.contains(where: { $0.id == id }) else { return }
        cancelPaneDrag()
        floatingPane = nil
        zoomedPaneID = nil
        activeTabID = id
        observeTerminal()
        onWorkspaceChange?()
    }

    func selectPane(_ id: UUID) {
        guard let index = activeTabIndex, tabs[index].selectedPaneID != id,
              tabs[index].layout.paneIDs.contains(id) else { return }
        zoomedPaneID = nil
        tabs[index].selectedPaneID = id
        observeTerminal()
        onWorkspaceChange?()
    }

    func moveTab(_ id: UUID, to target: UUID) -> Bool {
        guard id != target, let from = tabs.firstIndex(where: { $0.id == id }),
              let to = tabs.firstIndex(where: { $0.id == target }) else { return false }
        let tab = tabs.remove(at: from)
        tabs.insert(tab, at: to)
        onWorkspaceChange?()
        return true
    }

    func applyPaneMove(_ drop: PaneDrop) -> Bool {
        guard let index = activeTabIndex,
              let layout = tabs[index].layout.moving(drop.source, to: drop.target, placement: drop.placement) else { return false }
        tabs[index].layout = layout
        onWorkspaceChange?()
        return true
    }

    func swapPanes(_ first: UUID, _ second: UUID) -> Bool {
        guard first != second, let index = activeTabIndex else { return false }
        let layout = tabs[index].layout
        guard layout.paneIDs.contains(first), layout.paneIDs.contains(second) else { return false }
        tabs[index].layout = layout.swapping(first, second)
        onWorkspaceChange?()
        return true
    }

    func renameSession(_ text: String, tab: UUID, pane: UUID?) {
        guard let index = tabs.firstIndex(where: { $0.id == tab }),
              tabs[index].rename(text, pane: pane) else { return }
        onWorkspaceChange?()
    }

    func removePanes(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        cancelPaneDrag()
        if let activeTab, activeTab.layout.paneIDs.contains(where: ids.contains) {
            floatingPane = nil
            zoomedPaneID = nil
        }
        for id in ids {
            paneButtons[id] = nil
            paneSignals[id] = nil
            ended[id] = nil
            commandObservations[id] = nil
            directoryObservations[id] = nil
            titleObservations[id] = nil
            programs[id] = nil
        }
        let previousPaneID = activePane?.id
        let previousTabIndex = activeTabIndex ?? 0
        panes.removeAll { ids.contains($0.id) }
        if panes.isEmpty { sessionStartedAt = nil }
        tabs = tabs.compactMap { tab in
            let remainder = ids.reduce(Optional(tab.layout)) { layout, id in layout?.removing(id) }
            guard let remainder, let first = remainder.paneIDs.first else { return nil }
            var updated = tab
            updated.layout = remainder
            updated.retainNames()
            if ids.contains(tab.selectedPaneID) { updated.selectedPaneID = first }
            return updated
        }
        if activeTab == nil { activeTabID = tabs.isEmpty ? nil : tabs[min(previousTabIndex, tabs.count - 1)].id }
        if activePane?.id != previousPaneID { observeTerminal() }
        onWorkspaceChange?()
    }

    func restoreTabs(_ snapshot: ShellWorkspaceSnapshot) {
        tabs = snapshot.tabs
        activeTabID = snapshot.selectedTabID
        observeTerminal()
    }

    /// Replace only the temporary tabs made for this restart. Keep any work
    /// opened separately while a previous restart was waiting for a folder.
    func restoreAgentTabs(_ layout: RecoveryLayout, opened: Set<UUID>) {
        guard let restored = layout.keeping(opened) else { return }
        let ids = Set(restored.tabs.flatMap(\.layout.paneIDs))
        let other = tabs.filter { $0.layout.paneIDs.allSatisfy { !ids.contains($0) } }
        let next = RecoveryLayout(tabs: other + restored.tabs, selectedTabID: restored.selectedTabID)
        guard next.matches(panes.map(\.id)) else { return }
        tabs = next.tabs
        activeTabID = next.selectedTabID
        observeTerminal()
        onWorkspaceChange?()
    }

    func retains(_ terminal: TerminalViewState) -> Bool {
        panes.contains { $0.state === terminal }
    }

    func observeCommands(in pane: TerminalPane, completion: @escaping (CommandCompletion) -> Void) {
        let space = definition.name
        commandObservations[pane.id] = pane.state.$lastCommandDurationNanos.dropFirst().sink { [weak state = pane.state] length in
            guard let length, let state else { return }
            completion(CommandCompletion(space: space, durationNanos: length, exitCode: state.lastCommandExitCode))
        }
    }

    private var activeTabIndex: Int? { tabs.firstIndex { $0.id == activeTabID } }

    private func observeTerminal() {
        terminalObservations.removeAll()
        reportedDirectory = terminalState?.workingDirectory
        hasTerminalGrid = terminalState?.surfaceSize != nil
        guard let terminalState else {
            return
        }
        terminalState.$workingDirectory.removeDuplicates()
            .sink { [weak self] in self?.reportedDirectory = $0 }
            .store(in: &terminalObservations)
        terminalState.$surfaceSize.map { $0 != nil }.removeDuplicates()
            .sink { [weak self] in self?.hasTerminalGrid = $0 }
            .store(in: &terminalObservations)
    }
}

struct PendingPastePrompt: Identifiable {
    /// `wouldRun`: a paste the engine flagged because it would run by itself as it lands (D-050). `privileged`: a
    /// command Foreloop itself inserts, such as one from history, that uses sudo.
    enum Reason { case wouldRun, privileged }

    let id = UUID()
    let spaceName: String
    let reason: Reason
    /// What Confirm Paste says, and the paste's line in Approvals.
    var message = ""
    var approvalTitle = ""
    var quick = false
    var remember: (() -> Void)? = nil
    let respond: (Bool) -> Void
    /// Whether the terminal it would paste into is still open; a paste whose terminal closed is not asked about.
    var isLive: () -> Bool = { true }
}

enum WorkspaceSheet: String, Identifiable {
    case sessionSummary, commandCardDelivery
    case history, usageHistory, search, commandPalette, handoff, projectContext, projectMemory, filePreview
    case skillLibrary, customSpace, commandActivity, projectOverview, projectTimeline, projectTranscripts, newProject
    case globalRules, platformAccounts, mcpInventory, lookFile, workspaceExport, diagnostics, agents, channels, setup
    case installCLI, spacePairPicker, agentActivity, projectWork, remoteHosts
    var id: Self { self }
    var dismissesOnOutsideClick: Bool {
        switch self {
        case .commandPalette, .spacePairPicker, .history, .usageHistory, .search, .projectTimeline: true
        default: false
        }
    }

    var isPage: Bool { self == .agents || self == .channels || self == .agentActivity || self == .projectWork }

    var cue: RetroCue? {
        switch self {
        case .agents: .agents
        case .channels: .channels
        case .agentActivity: .activity
        case .projectWork: .projectWork
        case .sessionSummary: .summary
        case .commandPalette: .palette
        case .search: .search
        case .history: .history
        default: nil
        }
    }
}

struct PendingHandoff {
    let file: URL
    let from: String
    let target: String
}

struct HandoffDraft {
    let source: String
    let target: String
    let files: [String]
    let notes: String
    var timelineProjectPath: String? = nil
}

@MainActor
final class PilotModel: ObservableObject {
    let calls = LocalCalls()
    let channelVoice = ChannelDictation()
    /// Reads a Space's plan usage from its CLI: the Space's ID and the CLI's path.
    typealias UsageReader = @Sendable (String, String) async -> UsageSample?
    /// The Spaces whose CLI reports plan usage through a documented, no-prompt read Foreloop can run on request.
    static let usageCommandSpaces: Set<String> = ["codex", "grok", "antigravity"]

    /// Each CLI's own read: Codex's `account/rateLimits/read`, `grok usage --json` and `agy usage --json`.
    nonisolated static func readUsage(spaceID: String, binary: String) async -> UsageSample? {
        switch spaceID {
        case "codex": await CodexUsage.read(binary: binary)
        case "grok": await GrokUsage.read(binary: binary)
        case "antigravity": await AntigravityUsage.read(binary: binary)
        default: nil
        }
    }

    let controller: TerminalController
    private var commandOutputCaptures: [UUID: CommandOutputCapture] = [:]
    @Published private(set) var commandCards: [UUID: [CommandOutputCard]] = [:]
    let sessionSummaries = SessionSummaryFlow()
    @Published private(set) var commandCardReview: CommandCardDelivery?
    @Published private var commandCardDrafts: [UUID: [CommandCardDelivery]] = [:]

    @Published var spaces: [SpaceRuntime]
    @Published var activeSpaceID: String = "shell"
    @Published var tabPreview: TabPreview?
    var tabPreviewTask: Task<Void, Never>?
    /// The face Foreloop wears in the Dock and the menu bar (D-059, #101), from every Space's wait and turn.
    @Published private(set) var agentFace: AgentFace = .yourTurn
    /// A wait the Space on screen raised while Foreloop was in the background (#101). The Space bar marks no wait for
    /// the Space on screen (D-046), but the face shows it until Foreloop comes forward.
    private(set) var backgroundWait: SpaceAttention?
    @Published private(set) var showSpaceOverview = false
    @Published var previewSpacePairFraction: Double?
    private var loadingWorkspace = true
    @Published var activeProjectPath: String {
        didSet {
            if activeProjectPath != oldValue { closeProjectPreview(restoreFocus: false) }
        }
    }
    @Published private(set) var projectPreview: ProjectPreview?
    /// The active project's folder name, as the title bar shows it.
    var activeProjectName: String { URL(fileURLWithPath: activeProjectPath).lastPathComponent }
    @Published private(set) var projects: ProjectRegistry
    @Published private(set) var projectsError: String? {
        didSet { if let projectsError { diagnostics.append(category: "Projects", message: projectsError) } }
    }
    @Published private(set) var showProjects = false
    @Published private(set) var fileBrowserProject: RegisteredProject?
    @Published private(set) var projectFilePreview: ProjectFiles.Entry?
    @Published private(set) var projectFilesRefreshRequest = 0
    @Published private(set) var approvals: [WorkspaceApproval] = [] {
        didSet { refreshAgentFace() }
    }
    @Published var channelPolicy = ChannelPolicy(rawValue: BuildVariant.preferences.string(forKey: "channelPolicy") ?? "") ?? .balanced {
        didSet { BuildVariant.preferences.set(channelPolicy.rawValue, forKey: "channelPolicy") }
    }
    struct Delivery {
        struct Step {
            let agent: AgentProfile
            let binary: String
            let ticket: ChannelStore.Ticket
        }
        var remaining: [Step]
        var replies: [String] = []
        let policy: ChannelPolicy
        let includeProject: Bool
    }
    private var deliveries = [UUID: Delivery]()
    private var automaticEdits = Set<UUID>()
    private var managedChannelJobs: [UUID: (child: ManagedChannelChild, task: Task<Void, Never>)] = [:]
    private var endingManagedChannels = false
    @Published private(set) var channelRunRevision = 0
    @Published private(set) var projectSearchRequest = 0
    @Published private(set) var terminalSettings = TerminalSettings() {
        didSet {
            if terminalSettings.sessionSummaryMode != oldValue.sessionSummaryMode {
                sessionSummaries.stopAutomatic()
            }
            if oldValue.showsQuoteOnSelect, !terminalSettings.showsQuoteOnSelect {
                for space in spaces {
                    for pane in space.panes where pane.runsAgent { pane.selection.dismissReceipt() }
                }
            }
        }
    }
    @Published private(set) var agentRoster = AgentRoster()
    @Published private(set) var agentError: String?
    /// Not published: only the open editor shows them, and it would redraw the window for every letter.
    var agentDrafts = AgentDrafts()
    var channelPageDrafts: [RegisteredProject.ID: ChannelDraft] = [:]
    @Published private(set) var settingsError: String? {
        didSet { if let settingsError { diagnostics.append(category: "Settings", message: settingsError) } }
    }
    @Published private(set) var requestingNotifications = false
    @Published private(set) var workspaceImage: NSImage?
    @Published var workspaceSheet: WorkspaceSheet? {
        didSet {
            if workspaceSheet != oldValue, !loadingWorkspace {
                if let cue = workspaceSheet?.cue { InterfaceSounds.shared.play(cue) }
                else if workspaceSheet != nil { InterfaceSounds.shared.play(.explore) }
                else { InterfaceSounds.shared.play(oldValue?.isPage == true ? .back : .dismissPicker) }
            }
            if workspaceSheet != nil && showSpaceOverview { closeSpaceOverview() }
            if workspaceSheet == nil, sessionSummaries.current != nil {
                DispatchQueue.main.async { [weak self] in self?.presentNextSummary() }
            }
            let wasCovered = oldValue?.isPage == true || pageBehind != nil
            if let workspaceSheet {
                pageUnderWindow = nil
                if workspaceSheet.isPage { pageBehind = nil }
                else if let oldValue, oldValue.isPage { pageBehind = oldValue }
            } else { pageBehind = nil }
            let isCovered = workspaceSheet?.isPage == true || pageBehind != nil
            if isCovered != wasCovered { syncRenderers() }
            updateDropTargets()
        }
    }
    /// The page a dialog opened over. Closing the dialog uncovers it.
    @Published private(set) var pageBehind: WorkspaceSheet?
    /// The page Settings or Looks opened from, to go back to.
    private var pageUnderWindow: WorkspaceSheet?
    /// The page in view, with or without a dialog over it.
    var page: WorkspaceSheet? { workspaceSheet?.isPage == true ? workspaceSheet : pageBehind }

    /// Closes the dialog and goes back to whatever it opened over.
    func closeSheet() { workspaceSheet = pageBehind }

    /// Opens what a palette command opens over the page it was called from.
    func keepPage(_ page: WorkspaceSheet?) {
        if let sheet = workspaceSheet, !sheet.isPage, pageBehind == nil { pageBehind = page }
    }
    @Published private(set) var handoffProject: RegisteredProject?
    @Published private(set) var handoffDraft: HandoffDraft?
    @Published private(set) var inspectedProject: RegisteredProject?
    @Published private(set) var handoffError: String?
    @Published private var channelDrafts: [UUID: ChannelCommandPlan] = [:]
    var activeChannelDraft: ChannelCommandPlan? { activeSpace.activePane.flatMap { channelDrafts[$0.id] } }

    @Published private var paneHandoffs: [UUID: PendingHandoff] = [:]
    /// The install command waiting for the person's approval in the install confirmation.
    @Published private(set) var pendingInstall: CLIInstallPlan?
    /// Spaces whose approved install command is running in their own terminal.
    @Published private(set) var installingSpaceIDs: Set<String> = []
    /// The outcome of the last install in a Space, shown on its not-installed card.
    @Published private(set) var installNotices: [String: String] = [:]
    private var installReturnSheet: WorkspaceSheet?
    var openTerminalLink: (TerminalLink) -> Void = { target in
        switch target {
        case .browser(let url): NSWorkspace.shared.open(url)
        case .file(let url): NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }
    var moveFileToTrash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    var skillHome = URL.homeDirectory
    var workMethodTemplates: URL { skillHome.appendingPathComponent(".agents/skills/work-method", isDirectory: true) }
    var globalRules: String { terminalSettings.globalRulesOverride ?? ((try? WorkMethodProject.profileRules(in: workMethodTemplates)) ?? "") }
    var requestCommandNotificationAccess: @MainActor () async -> Bool = { await CommandNotifications.shared.authorize() }
    var deliverCommandNotification: @MainActor (CommandCompletion) -> Void = { CommandNotifications.shared.publish($0) }
    var deliverAgentNotice: @MainActor (String, SpaceAttention) -> Void = { CommandNotifications.shared.publishAgent($0, $1) }
    var deliverClaudeNotification: @MainActor () -> Void = { CommandNotifications.shared.publishClaudeTurn() }
    var longCommandSeconds: Int { terminalSettings.longCommandSeconds ?? 15 }
    var usageWarningPercent: Int? { terminalSettings.usageWarningPercent }
    enum SiloPopover: Equatable {
        case layout
    }

    @Published var siloPopover: SiloPopover?
    /// Open in-screen draggable floating windows, ordered back-to-front (`last` is frontmost).
    @Published var openWindows: [FloatingWindowKind] = []
    /// Per-window drag offsets inside the floating desktop coordinate space.
    @Published var windowOffsets: [FloatingWindowKind: CGSize] = [:]
    /// Per-window user-resized dimensions inside the floating desktop coordinate space.
    @Published var windowSizes: [FloatingWindowKind: CGSize] = [:]
    private var syncingWindows = false

    @Published var showThemeInspector: Bool = false {
        didSet {
            guard !syncingWindows, showThemeInspector != oldValue else { return }
            if showThemeInspector { openFloatingWindow(.looks) } else { closeFloatingWindow(.looks) }
        }
    }
    @Published var showSettingsWindow: Bool = false {
        didSet {
            guard !syncingWindows, showSettingsWindow != oldValue else { return }
            if showSettingsWindow { openFloatingWindow(.settings) } else { closeFloatingWindow(.settings) }
        }
    }
    @Published var showLayoutPopover: Bool = false
    @Published var lookCategory = LooksInspector.Category.presets
    @Published var expandedLookColor: String?
    @Published var showSidebar = true
    @Published var showInlineMeters = false
    /// Claude Code's and Antigravity's "Usage and context meters": on until the person turns one off, and remembered.
    @Published var useClaudeContext = true { didSet { rememberMeterChoices() } }
    @Published private(set) var claudeContextError = false
    @Published private var claudeContext: ContextSample?
    /// Antigravity's usage and context, from its documented status line, set up per session like Claude's.
    @Published var useAntigravityMeters = true { didSet { rememberMeterChoices() } }
    @Published private(set) var antigravityMetersError = false
    @Published private var antigravityContext: ContextSample?
    /// Usage read from each CLI's own command (`usageCommandSpaces`), by Space ID.
    @Published private var commandUsage: [String: UsageSample] = [:]
    @Published private var usageReadsInProgress: Set<String> = []
    @Published private var usageReadsFailed: Set<String> = []
    /// Start time for automatic refresh throttling, including unsuccessful requests.
    private var usageLastRead: [String: Date] = [:]
    /// Whether showing a Space reads its usage by itself. Probes turn it off unless they test that read, so a probe
    /// never reaches the network it didn't ask for.
    private let readsUsageOnShow: Bool
    private let readsClaudePlan: Bool
    private var claudePlanChecked: Date?
    @Published private var claudePlan: MeterPlan?
    var activePlan: MeterPlan? { activeSpaceID == "claude" ? claudePlan : activeUsage?.plan }

    /// This Mac's memory, the Shell Space's meter. Sampled every second while a Foreloop window is on screen, and
    /// published only when a printed value changes.
    @Published private(set) var systemMemory: SystemMemory?
    private(set) var lastMemorySample: Date?
    @Published var look: WorkspaceLook {
        didSet {
            guard look != oldValue else { return }
            InterfaceSounds.shared.layout = workspaceLayout
            var previousAppearance = oldValue
            previousAppearance.layout = look.layout
            previousAppearance.siloTheme = look.siloTheme
            previousAppearance.spaceAccents = look.spaceAccents
            previousAppearance.interfaceFont = look.interfaceFont
            previousAppearance.workspaceRadius = look.workspaceRadius
            previousAppearance.backgroundImagePath = look.backgroundImagePath
            previousAppearance.showBackgroundGradient = look.showBackgroundGradient
            previousAppearance.compactTitleBar = look.compactTitleBar
            // Severance and Silo give the terminal their own screen colours (D-030, D-037, #38), so a layout or Silo
            // theme change that alters the active palette re-themes immediately.
            let paletteChanged = (oldValue.layout ?? .workstation).chrome.palette(siloTheme: oldValue.resolvedSiloTheme)
                != (look.layout ?? .workstation).chrome.palette(siloTheme: look.resolvedSiloTheme)
            if previousAppearance != look || paletteChanged { applyLiveTheme() }
            if oldValue.backgroundImagePath != look.backgroundImagePath { loadWorkspaceImage() }
            saveLook()
        }
    }
    @Published private(set) var lookSettingsError: String? {
        didSet { if let lookSettingsError { diagnostics.append(category: "Looks", message: lookSettingsError) } }
    }
    @Published private(set) var find: TerminalFind?

    var memoryMegabytes: Double = 0
    /// Pastes waiting for approval: the one asked about now, then the rest in the order they came (#75).
    @Published private(set) var pasteApprovals = ApprovalQueue<PendingPastePrompt>()
    /// The paste being asked about now.
    var pendingPastePrompt: PendingPastePrompt? { pasteApprovals.current }
    /// A question waiting for the person's answer, drawn by Foreloop in the layout's dress (#30).
    @Published private(set) var confirmation: WorkspaceConfirmation? {
        didSet {
            updateDropTargets()
            if let confirmation, confirmation.id != oldValue?.id { InterfaceSounds.shared.play(.confirm) }
            if confirmation == nil, sessionSummaries.current != nil {
                DispatchQueue.main.async { [weak self] in self?.presentNextSummary() }
            }
        }
    }
    @Published var pendingQuitRecovery: QuitRecovery?
    var savedRecovery: QuitRecovery?
    var recoveryWriteBlocked = false
    var endingRecovery = false
    private(set) var restoredShellPaneCount = 0
    let quitProcessTracker = QuitProcessTracker()
    var quitRecoveryURL: URL? {
        terminalSettingsURL?.deletingLastPathComponent().appendingPathComponent("QuitRecovery.json")
    }
    @Published var secureKeyboardEntry = false {
        didSet {
            calls.host.checkSource(self)
            refreshSecureKeyboardEntry()
        }
    }
    private(set) var hasSecureEventInput = false

    private var memoryTimer: Timer?
    private var shortcutMonitor: Any?
    private var appearanceObservation: NSKeyValueObservation?
    private let lookURL: URL?
    private let projectsURL: URL?
    private lazy var previewHistory = projectsURL.map { PreviewHistory(root: $0.deletingLastPathComponent()) }
    let projectWork = ProjectWorkTracker()
    let terminalSettingsURL: URL?
    private let canWriteProjects: Bool
    // The Codex managed adapter currently reports account-wide quota and per-turn tokens only.
    private let managedBudgetReader: @Sendable (AgentProfile) -> AgentBudget.Share?
    private let usageReader: UsageReader
    private var claudeRelay: ClaudeContextRelay?
    private weak var claudeContextOwner: TerminalViewState?
    private var antigravityRelay: ClaudeContextRelay?
    private weak var antigravityContextOwner: TerminalViewState?
    private var claudeTurnRelays: [UUID: ClaudeContextRelay] = [:]
    private var skillSessions: [UUID: UUID] = [:]
    var liveSkillSessions: Set<UUID> {
        Set(skillSessions.values)
    }
    var skillActivity: SkillActivityStore? {
        terminalSettingsURL.map { SkillActivityStore(url: $0.deletingLastPathComponent().appendingPathComponent("SkillActivity.sqlite")) }
    }
    /// Each agent session's attention relay, by pane (D-046).
    private var attentionRelays: [UUID: AttentionRelay] = [:]
    /// The conversation each agent pane is in, as its agent last said. A pane whose agent says nothing has no entry.
    @Published var paneResumeChoices: [UUID: QuitRecovery.ResumeChoice] = [:]
    var conversations: [UUID: PaneConversation] = [:]
    private var grokSharesService = false
    /// Watches each relay's folder, so a signal reaches its Space as it lands rather than at the next refresh.
    private var attentionWatches: [UUID: AttentionRelayWatch] = [:]
    /// Antigravity panes last seen working: their next idle means they finished.
    private var attentionWorking: Set<UUID> = []
    /// When each Codex pane's last desktop notification arrived, so each is read once.
    private var noticeGates: [UUID: AgentNoticeGate] = [:]
    private var attentionNotificationsSeen: [UUID: Date] = [:]
    /// Where Grok reads personal hook files. Probes point it at a fixture folder.
    var grokHooksDirectory = URL.homeDirectory.appendingPathComponent(".grok/hooks", isDirectory: true)
    private var historyRelay: ShellHistoryRelay?
    private var historyInsertion: String?
    private var snapshotWrite: Task<Void, Never>?
    private var deferredShell: ShellWorkspaceSnapshot?
    private var recoveryOutput = ShellRecoveryOutput()
    @Published private(set) var previousShellOutput: [UUID: String] = [:]
    var recoveryOutputURL: URL? {
        terminalSettingsURL?.deletingLastPathComponent().appendingPathComponent("ShellRecoveryOutput.json")
    }
    private let quickShortcut = GlobalShortcut()
    private lazy var quickRuntime = SpaceRuntime(definition: SpaceDefinition.defaultEight[0], resolution: CLIResolution(binaryPath: "/bin/zsh"))
    private(set) var quickPanel: QuickTerminalPanel?
    var quickPane: TerminalPane? { quickRuntime.activePane }
    var quickShell: TerminalViewState? { quickPanel == nil ? nil : quickRuntime.terminalState }
    private var diagnostics = WorkspaceDiagnostics()
    private var canWriteAgentRoster = true

    var shellHistoryURL: URL? {
        terminalSettingsURL?.deletingLastPathComponent().appendingPathComponent("ShellHistory.jsonl")
    }

    var handoffFolder: URL? {
        projectsURL?.deletingLastPathComponent().appendingPathComponent("Handoffs", isDirectory: true)
    }

    var shellWorkspaceURL: URL? {
        terminalSettingsURL?.deletingLastPathComponent().appendingPathComponent("ShellWorkspace.json")
    }

    var agentRosterURL: URL? {
        terminalSettingsURL?.deletingLastPathComponent().appendingPathComponent("Agents.json")
    }

    var channelStore: ChannelStore? {
        terminalSettingsURL.map { ChannelStore(url: $0.deletingLastPathComponent().appendingPathComponent("Channels.sqlite")) }
    }

    var showHistory: Bool { workspaceSheet == .history }

    var activeHandoff: PendingHandoff? { activeSpace.activePane.flatMap { paneHandoffs[$0.id] } }

    var activeSpace: SpaceRuntime {
        spaces.first(where: { $0.id == activeSpaceID }) ?? spaces[0]
    }

    var workspaceLayout: WorkspaceLayout { look.layout ?? .workstation }
    var workspaceMode: WorkspaceMode { terminalSettings.workspaceMode ?? .studio }
    var workspaceStyle: WorkspaceStyle {
        WorkspaceStyle(look: look, spaceAccent: look.spaceAccents?[activeSpaceID])
    }

    func setAccountProbeUsage(_ sample: UsageSample?) {
        guard !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains(where: {
            $0 == "--probe-platform-accounts" || $0 == "--probe-directory"
        }) else { return }
        commandUsage["codex"] = sample
    }

    var activeUsage: UsageSample? { usage(for: activeSpaceID) }
    /// A Space's plan windows still in force, shortest first and named by length (`UsageWindowName`).
    func usage(for spaceID: String, at date: Date = .now) -> UsageSample? {
        let sample: UsageSample? = switch spaceID {
        case "codex", "grok": commandUsage[spaceID]
        case "claude": claudeContext?.usage
        case "antigravity": antigravityUsage(at: date)
        default: nil
        }
        return sample?.currentWindows(at: date)
    }

    /// Antigravity's windows: from its status line while that is fresh, since it knows the session's model group;
    /// otherwise from `agy usage` or the status line, whichever is newer.
    private func antigravityUsage(at date: Date) -> UsageSample? {
        let line = antigravityContext?.usage
        let command = commandUsage["antigravity"]
        if let line, !line.isStale(at: date) { return line }
        guard let line, let command else { return line ?? command }
        return line.sampledAt >= command.sampledAt ? line : command
    }
    /// Whether Antigravity's shown windows come from `agy usage` rather than its status line.
    private var antigravityUsageFromCommand: Bool {
        guard let shown = antigravityUsage(at: .now) else { return false }
        return shown == commandUsage["antigravity"] && shown != antigravityContext?.usage
    }
    /// This Mac's memory while the Shell Space is active: its meter, in place of a quota.
    var activeMemory: SystemMemory? { activeSpaceID == SpaceBar.permanentID ? systemMemory : nil }
    /// The one value a Space's small meter shows in the bars and bins: memory for Shell, else the plan's window
    /// nearest its limit.
    func spaceMeter(for spaceID: String, at date: Date = .now) -> SpaceMeterReading? {
        if spaceID == SpaceBar.permanentID { return systemMemory.map(SpaceMeterReading.init(memory:)) }
        return usage(for: spaceID, at: date).map { SpaceMeterReading(usage: $0, at: date) }
    }
    var activeMeterSource: String? {
        switch activeSpaceID {
        case SpaceBar.permanentID: activeMemory == nil ? nil : InterfaceLanguage.text("This Mac")
        case "codex": activeUsage == nil ? nil : "Codex"
        case "claude": activeUsage == nil && activeContext?.usedPercent == nil ? nil : InterfaceLanguage.text("Claude status line")
        case "grok": activeUsage == nil ? nil : "grok usage"
        case "antigravity":
            activeUsage == nil && activeContext?.usedPercent == nil ? nil
                : antigravityUsageFromCommand ? InterfaceLanguage.text("agy usage, group nearest limit") : InterfaceLanguage.text("Antigravity status line")
        default: nil
        }
    }
    /// Why the active Space shows no readings, in one line; nil once it has one.
    var meterAbsenceNote: String? {
        if activeSpaceID == SpaceBar.permanentID {
            return activeMemory == nil ? InterfaceLanguage.text("This Mac’s memory reading isn’t available right now.") : nil
        }
        guard activeUsage == nil, activeContext?.usedPercent == nil else { return nil }
        return switch activeSpaceID {
        case "codex", "antigravity": usageRefreshFailed
            ? InterfaceLanguage.format("%@ didn’t return a usage reading. Try refreshing again.", activeSpace.definition.name)
            : isRefreshingUsage ? InterfaceLanguage.format("Reading %@ usage…", activeSpace.definition.name)
            : InterfaceLanguage.format("%@ usage appears after you refresh it.", activeSpace.definition.name)
        case "grok": usageRefreshFailed
            ? InterfaceLanguage.text("Grok didn’t return a usage reading. It needs Grok’s background service; try refreshing again.")
            : isRefreshingUsage ? InterfaceLanguage.text("Reading Grok usage…") : InterfaceLanguage.text("Grok usage appears after you refresh it.")
        case "claude": useClaudeContext
            ? InterfaceLanguage.text("Claude Code reports usage through its status line once a session is running.")
            : InterfaceLanguage.text("Claude Code reports usage when you start it with usage and context meters on.")
        case "gemini": InterfaceLanguage.text("Gemini CLI doesn’t report usage to Foreloop. Run /stats in Gemini to see its quota.")
        default: InterfaceLanguage.format("%@ doesn’t report usage to Foreloop.", activeSpace.definition.name)
        }
    }

    /// The same in a few words, where a header has room for one short line.
    var meterAbsenceShort: String? {
        guard meterAbsenceNote != nil else { return nil }
        return switch activeSpaceID {
        case SpaceBar.permanentID: InterfaceLanguage.text("No memory reading")
        case "codex", "grok", "antigravity":
            InterfaceLanguage.text(usageRefreshFailed ? "Refresh failed" : isRefreshingUsage ? "Reading usage" : "Refresh for usage")
        case "claude": InterfaceLanguage.text(claudeContext != nil ? "No quota yet" : useClaudeContext ? "Start for usage" : "Meters off")
        default: InterfaceLanguage.text("Usage not reported")
        }
    }

    var activeContext: ContextSample? { contextReading(for: activeSpaceID) }

    func contextReading(for platform: String) -> ContextSample? {
        guard let space = spaces.first(where: { $0.id == platform }) else { return nil }
        switch platform {
        case "claude":
            guard claudeContextOwner == nil || claudeContextOwner === space.terminalState else { return nil }
            return claudeContext
        case "antigravity":
            guard antigravityContextOwner == nil || antigravityContextOwner === space.terminalState else {
                return nil
            }
            return antigravityContext
        default:
            return nil
        }
    }
    var exceededQuotaWindows: [String] {
        guard let reading = activeUsage, !reading.isStale(at: .now), let limit = usageWarningPercent else { return [] }
        let first = reading.quotaPercent >= Double(limit) ? [usageWindowName(reading.windowMinutes)] : []
        if let second = reading.secondary, second.quotaPercent >= Double(limit) {
            return first + [usageWindowName(second.windowMinutes)]
        }
        return first
    }
    var contextNearLimit: Bool {
        guard let reading = activeContext, !reading.isStale(at: .now), let percent = reading.usedPercent else { return false }
        return percent >= 90
    }
    /// Whether the active Space's usage can be read on request: Codex, Grok and Antigravity.
    var activeSpaceReadsUsage: Bool { Self.usageCommandSpaces.contains(activeSpaceID) }
    var isRefreshingUsage: Bool { usageReadsInProgress.contains(activeSpaceID) }
    /// The last read failed. Antigravity's status line, once it reports quota, stands in for a failed read.
    var usageRefreshFailed: Bool {
        usageReadsFailed.contains(activeSpaceID) && !(activeSpaceID == "antigravity" && antigravityContext?.usage != nil)
    }
    var canRefreshUsage: Bool {
        activeSpaceReadsUsage && activeSpace.resolution.isInstalled && !isRefreshingUsage
    }

    func refreshUsage() { refreshUsage(automatic: false) }

    private func refreshUsage(automatic: Bool) {
        let id = activeSpaceID
        guard canRefreshUsage, let binary = activeSpace.resolution.binaryPath else { return }
        if !automatic { InterfaceSounds.shared.play(.refresh) }
        usageReadsInProgress.insert(id)
        usageReadsFailed.remove(id)
        let started = Date.now
        usageLastRead[id] = started
        Task {
            defer { usageReadsInProgress.remove(id) }
            let reading = await usageReader(id, binary)
            guard usageLastRead[id] == started,
                  spaces.first(where: { $0.id == id })?.resolution.binaryPath == binary else { return }
            if let reading {
                commandUsage[id] = reading
                archiveUsage(reading, platform: id)
            } else {
                usageReadsFailed.insert(id)
            }
        }
    }

    /// A status check is independent of Claude's optional session relay. No identity or raw output is retained.
    private func readClaudePlan(at date: Date) {
        guard readsClaudePlan, activeSpaceID == "claude", let binary = activeSpace.resolution.binaryPath,
              claudePlanChecked.map({ date.timeIntervalSince($0) >= 300 || date < $0 }) ?? true else { return }
        claudePlanChecked = date
        Task {
            let plan = await Task.detached(priority: .utility) { () -> MeterPlan? in
                guard let result = CLIQuery.run(binary, arguments: ["auth", "status"], directory: .temporaryDirectory),
                      result.code == 0 else { return nil }
                return MeterPlan.claude(status: result.bytes)
            }.value
            if claudePlanChecked == date { claudePlan = plan }
        }
    }

    func readUsageIfStale(at date: Date = .now, returning: Bool = true) {
        let id = activeSpaceID
        if id == "claude" { readClaudePlan(at: date); return }
        if id == "codex" {
            guard readsUsageOnShow, canRefreshUsage,
                  MeterRefresh.codexDue(last: usageLastRead[id], at: date, returning: returning,
                                        failed: usageReadsFailed.contains(id)) else { return }
            refreshUsage(automatic: true)
            return
        }
        guard readsUsageOnShow, canRefreshUsage,
              usage(for: id, at: date).map({ $0.isStale(at: date) }) ?? true,
              usageLastRead[id].map({ date.timeIntervalSince($0) > 5 * 60 }) ?? true else { return }
        refreshUsage(automatic: true)
    }

    /// Saves the meters toggles when the person changes one; a choice matching the saved one writes nothing.
    private func rememberMeterChoices() {
        guard (terminalSettings.claudeMeters ?? true) != useClaudeContext
                || (terminalSettings.antigravityMeters ?? true) != useAntigravityMeters else { return }
        var settings = terminalSettings
        settings.claudeMeters = useClaudeContext
        settings.antigravityMeters = useAntigravityMeters
        _ = saveTerminalSettings(settings)
    }

    init(initialProjectPath: String? = nil, lookURL: URL? = nil, projectsURL: URL? = nil,
         terminalSettingsURL: URL? = nil,
         usageReader: @escaping UsageReader = { await PilotModel.readUsage(spaceID: $0, binary: $1) },
         readsUsageOnShow: Bool = true, readsClaudePlan: Bool = false, managedBudgetReader: @escaping @Sendable (AgentProfile) -> AgentBudget.Share? = { _ in nil }) {
        controller = TerminalController()
        self.lookURL = lookURL
        self.projectsURL = projectsURL
        self.terminalSettingsURL = terminalSettingsURL
        self.usageReader = usageReader
        self.managedBudgetReader = managedBudgetReader
        self.readsUsageOnShow = readsUsageOnShow
        self.readsClaudePlan = readsClaudePlan
        look = WorkspaceLook()
        if let lookURL, FileManager.default.fileExists(atPath: lookURL.path) {
            do {
                look = try WorkspaceLook.read(from: lookURL)
            } catch {
                lookSettingsError = "Couldn’t read Looks settings."
            }
        }

        var registry = ProjectRegistry()
        var canWriteProjects = true
        if let projectsURL, FileManager.default.fileExists(atPath: projectsURL.path) {
            do { registry = try ProjectRegistry.read(from: projectsURL) }
            catch { canWriteProjects = false }
        }
        let previousFolder = registry.mostRecent.flatMap { ProjectRegistry.existingFolder(URL(fileURLWithPath: $0.path)) }
        let launchFolder = initialProjectPath ?? previousFolder?.path ?? Self.defaultProjectPath()
        let initialProject = registry.register(URL(fileURLWithPath: launchFolder))
        activeProjectPath = initialProject?.path ?? NSHomeDirectory()
        projects = registry
        self.canWriteProjects = canWriteProjects
        projectsError = canWriteProjects ? nil : "Couldn’t read Projects settings."

        let searchPaths = CLIResolver.defaultSearchPaths()
        self.spaces = SpaceDefinition.defaultEight.map { def in
            let res = CLIResolver.resolve(candidates: def.binaryCandidates, searchPaths: searchPaths)
            return SpaceRuntime(definition: def, resolution: res)
        }

        reloadTerminalSettings()
        if let file = agentRosterURL, FileManager.default.fileExists(atPath: file.path) {
            do {
                agentRoster = try AgentRoster.read(from: file)
                agentError = damagedAgents
            } catch {
                canWriteAgentRoster = false
                agentError = "Couldn’t read the saved agent roster."
            }
        }
        InterfaceSounds.shared.layout = workspaceLayout
        loadWorkspaceImage()
        applyLiveTheme()
        if !restoreSavedShellWorkspace() { startSpace(id: "shell") }
        loadingWorkspace = false
        restoreSpacePair()
        observeWorkspaceChanges()
        if terminalSettings.restoresWorkspace {
            loadQuitRecovery()
            loadRecoveredOutput()
        } else { stopWorkspaceRecovery() }
        queueWorkspaceSnapshot()
        refreshMemoryUsage()
        systemMemory = SystemMemory.read()
        startMemoryMonitor()
        // A launch straight into a Space that reports usage reads it as selecting the Space would.
        readUsageIfStale()
    }

    private static func defaultProjectPath() -> String {
        let cwd = FileManager.default.currentDirectoryPath
        if FileManager.default.fileExists(atPath: (cwd as NSString).appendingPathComponent("PROJECT.md")) {
            return cwd
        }
        let parent = (cwd as NSString).deletingLastPathComponent
        if FileManager.default.fileExists(atPath: (parent as NSString).appendingPathComponent("PROJECT.md")) {
            return parent
        }
        return NSHomeDirectory()
    }

    /// Selects a Space. Opening a Space that isn't in the bar (from a project, handoff or account) adds it.
    func selectSpace(id: String) {
        guard spaces.contains(where: { $0.id == id }) else { return }
        if !isInBar(id) { addSpace(id: id) }
        if !loadingWorkspace, var pair = spacePair, pair.focused != id {
            pair.select(id)
            guard saveSpacePair(pair) else { return }
        }
        showSpaceOverview = false
        if id != activeSpaceID {
            if !loadingWorkspace { InterfaceSounds.shared.play(.space) }
            activeSpace.cancelPaneDrag()
            closeFind(restoreFocus: false)
        }
        activeSpaceID = id
        if activeSpace.attention != nil { activeSpace.attention = nil }
        refreshAgentFace()
        followSelectedProject()
        syncSurfaceVisibility(focusMounted: true)
        queueWorkspaceSnapshot()
        readUsageIfStale()
    }

    var spacePair: SpacePair? {
        guard !loadingWorkspace, let pair = terminalSettings.spacePair, pair.isValid else { return nil }
        return pair
    }

    func isVisibleSpace(_ id: String) -> Bool { activeSpaceID == id || spacePair?.contains(id) == true }

    var canChangeSpacePair: Bool { workspaceSheet == nil && confirmation == nil && !showSpaceOverview }

    func chooseSpaceBeside() {
        guard canChangeSpacePair else { return }
        closeFind(restoreFocus: false)
        defocusTerminal()
        workspaceSheet = .spacePairPicker
    }

    func showSpaceBeside(_ id: String) {
        guard workspaceSheet == nil || workspaceSheet == .spacePairPicker, confirmation == nil, !showSpaceOverview,
              id != activeSpaceID, spaces.contains(where: { $0.id == id }),
              var pair = spacePair ?? SpacePair(left: activeSpaceID, right: id) else { return }
        if spacePair != nil { pair.openBeside(id) }
        var settings = terminalSettings
        let needsBarEntry = !isInBar(id)
        if needsBarEntry { settings.spaceBar = SpaceBar.adding(id, to: barSpaceIDs, catalogue: spaces.map(\.id)) }
        settings.spacePair = pair
        guard saveTerminalSettings(settings) else { return }
        if needsBarEntry { DispatchQueue.main.async { [weak self] in self?.refreshShortcutMenuItems() } }
        if workspaceSheet == .spacePairPicker { workspaceSheet = nil }
        spaces.first(where: { $0.id == id })?.attention = nil
        if activeSpaceID != pair.focused {
            selectSpace(id: pair.focused)
        } else {
            refreshAgentFace()
            syncSurfaceVisibility()
        }
    }

    func swapSpaceSides() {
        guard canChangeSpacePair, var pair = spacePair else { return }
        pair.swapSides()
        guard saveSpacePair(pair) else { return }
        syncSurfaceVisibility()
        InterfaceSounds.shared.play(.split)
    }

    /// Shared by the terminal slot and the Roadster's rulers while the divider is being dragged.
    func leftSpaceWidth(usableWidth: CGFloat) -> CGFloat {
        guard var pair = spacePair else { return usableWidth }
        if let previewSpacePairFraction { pair.resize(to: previewSpacePairFraction) }
        return floor(usableWidth * pair.displayedFraction(width: usableWidth))
    }

    func resizeSpacePair(to fraction: Double) {
        guard canChangeSpacePair, var pair = spacePair else { return }
        pair.resize(to: fraction)
        if pair != spacePair { _ = saveSpacePair(pair) }
    }

    func closeSpacePair() {
        guard canChangeSpacePair, spacePair != nil, saveSpacePair(nil) else { return }
        syncSurfaceVisibility()
        InterfaceSounds.shared.play(.fold)
    }

    private func saveSpacePair(_ pair: SpacePair?) -> Bool {
        var settings = terminalSettings
        settings.spacePair = pair
        return saveTerminalSettings(settings)
    }

    private func restoreSpacePair() {
        guard let saved = terminalSettings.spacePair else { return }
        let available = spaces.filter { isInBar($0.id) && ($0.resolution.isInstalled || !$0.panes.isEmpty) }.map(\.id)
        if saved.isValid && available.contains(saved.left) && available.contains(saved.right) {
            selectSpace(id: saved.focused)
        } else if saveSpacePair(nil) {
            selectSpace(id: [saved.focused, saved.left, saved.right].first(where: available.contains) ?? "shell")
        }
    }

    func toggleSpaceOverview() {
        guard workspaceSheet == nil, pendingPastePrompt == nil else { return }
        if showSpaceOverview { closeSpaceOverview(); return }
        closeFind(restoreFocus: false)
        defocusTerminal()
        showSpaceOverview = true
        InterfaceSounds.shared.play(.overview)
        syncSurfaceVisibility()
    }

    func closeSpaceOverview() {
        guard showSpaceOverview else { return }
        showSpaceOverview = false
        syncSurfaceVisibility()
    }

    func openFind() {
        guard let terminal = activeSpace.terminalState, terminal.surface != nil else { return }
        if let find {
            find.focus()
        } else {
            defocusTerminal()
            find = TerminalFind(terminal: terminal)
        }
    }

    func closeFind(restoreFocus: Bool = true) {
        guard let find else { return }
        find.close(restoreFocus: restoreFocus)
        self.find = nil
    }

    func navigateFind(_ direction: TerminalFind.Direction) {
        if let find { find.navigate(direction) } else { openFind() }
    }

    func shortcut(_ command: WorkspaceCommand) -> TerminalShortcut {
        command.resolvedShortcut(overrides: terminalSettings.shortcuts ?? [:])
    }

    func spaceShortcut(_ slot: Int) -> String {
        WorkspaceCommand.space(slot).map { shortcut($0).label } ?? ""
    }

    /// The key that switches to a Space: Control-1 to Control-8 follow the bar's order.
    func spaceShortcut(for id: String) -> TerminalShortcut? {
        guard let index = barSpaceIDs.firstIndex(of: id), let command = WorkspaceCommand.space(index + 1) else { return nil }
        return shortcut(command)
    }

    @discardableResult
    func setShortcut(_ binding: TerminalShortcut?, for command: WorkspaceCommand) -> Bool {
        let candidate = binding ?? command.defaultShortcut
        if candidate.keyCode == UInt16(kVK_Tab), candidate.modifiers.contains(.control),
           candidate.modifiers.allSatisfy({ $0 == .control || $0 == .shift }) {
            settingsError = "Control-Tab and Control-Shift-Tab move keyboard focus out of the terminal."
            return false
        }
        guard candidate.isValid else {
            settingsError = "Use a shortcut with Command or Control."
            return false
        }
        if let conflict = WorkspaceCommand.allCases.first(where: { $0 != command && shortcut($0).usesSameKeys(as: candidate) }) {
            settingsError = "That shortcut belongs to \(conflict.title)."
            return false
        }
        var next = terminalSettings
        var overrides = next.shortcuts ?? [:]
        overrides[command.rawValue] = binding
        next.shortcuts = overrides.isEmpty ? nil : overrides
        let saved = saveTerminalSettings(next)
        if saved {
            refreshShortcutMenuItems()
            if command == .quickTerminal { refreshQuickShortcut() }
        }
        return saved
    }

    // AppKit can briefly choose another mounted terminal when the focused
    // preview button leaves the view hierarchy. Restore the pane we left.
    var previewReturnPane: UUID?

    func restorePaneFocus() {
        guard let id = previewReturnPane else { return }
        previewReturnPane = nil
        guard tabPreview == nil, canChangeSpacePair, terminalIsFree, find == nil,
              activeSpace.activeTab?.layout.paneIDs.contains(id) == true else { return }
        focusPane(id)
    }

    func installShortcuts() {
        guard shortcutMonitor == nil else { return }
        refreshQuickShortcut()
        DispatchQueue.main.async { [weak self] in self?.refreshShortcutMenuItems() }
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = event.window, window.openModal == nil,
                  !(window === self.quickPanel ? self.confirmation?.quick == true
                      : (self.workspaceSheet.map { !$0.isPage } ?? false) || self.confirmation?.quick == false),
                  (window === self.quickPanel || self.spaces.contains(where: { $0.panes.contains { $0.state.attachedPlatformView?.window === window } }))
            else { return event }
            let onPage = window !== self.quickPanel && self.workspaceSheet != nil
            if onPage {
                guard let pressed = TerminalShortcut(event: event),
                      let command = WorkspaceCommand.allCases.first(where: { $0.place != nil && self.shortcut($0).usesSameKeys(as: pressed) })
                else { return event }
                if !event.isARepeat { DispatchQueue.main.async { [weak self] in if let self { command.perform(in: self) } } }
                return nil
            }
            if window !== self.quickPanel {
                if self.activeSpace.draggingPane != nil && event.keyCode == UInt16(kVK_Escape) {
                    self.activeSpace.cancelPaneDrag()
                    return nil
                }
                if self.handleTabPreviewKey(event) { return nil }
            }
            if self.showSpaceOverview, window !== self.quickPanel, event.keyCode == UInt16(kVK_Escape) {
                DispatchQueue.main.async { [weak self] in self?.closeSpaceOverview() }
                return nil
            }
            if !self.terminalIsFree, window !== self.quickPanel, event.keyCode == UInt16(kVK_Escape) {
                DispatchQueue.main.async { [weak self] in self?.closeFrontFloatingWindow() }
                return nil
            }
            guard !event.modifierFlags.isDisjoint(with: [.command, .control]),
                  let pressed = TerminalShortcut(event: event) else { return event }
            if let command = WorkspaceCommand.allCases.first(where: { self.shortcut($0).usesSameKeys(as: pressed) }) {
                if window === self.quickPanel && command != .quickTerminal { return event }
                if !event.isARepeat || command.permitsRepeat {
                    // Commit a terminal-to-terminal switch before the next keyDown
                    // can reach the old shell. Defer menus and sheet actions as usual.
                    if command.switchesSpace, window.firstResponder is ForeloopTerminalView,
                       self.canChangeSpacePair, self.terminalIsFree, self.find == nil {
                        command.perform(in: self)
                    } else {
                        DispatchQueue.main.async { [weak self] in
                            if let self { command.perform(in: self) }
                        }
                    }
                }
                return nil
            }
            return event
        }
    }

    func removeShortcuts() {
        quickShortcut.stop()
        guard let shortcutMonitor else { return }
        NSEvent.removeMonitor(shortcutMonitor)
        self.shortcutMonitor = nil
    }

    func setGlobalQuickTerminal(_ enabled: Bool) {
        var settings = terminalSettings
        settings.globalQuickTerminal = enabled
        if saveTerminalSettings(settings) { refreshQuickShortcut() }
    }

    private func refreshQuickShortcut() {
        if terminalSettings.globalQuickTerminal == true {
            if !quickShortcut.install(shortcut(.quickTerminal), action: { [weak self] in self?.toggleQuickTerminal() }) {
                settingsError = "The global Quick Terminal shortcut is already in use."
            }
        } else {
            quickShortcut.stop()
        }
    }

    func toggleQuickTerminal() {
        if let panel = quickPanel, panel.isVisible {
            guard panel.attachedSheet == nil, confirmation?.quick != true else { return }
            panel.close()
            return
        }
        guard workspaceSheet == nil, pendingPastePrompt == nil else { return }
        if quickRuntime.terminalState == nil {
            launchPane(in: quickRuntime, directory: activeProjectPath)
            guard let terminal = quickRuntime.terminalState else { return }
            let panel = QuickTerminalPanel(terminal: terminal, style: workspaceStyle, model: self)
            panel.onHide = { [weak self, weak terminal] in
                terminal?.isSurfaceVisible = false
                self?.refreshSecureKeyboardEntry()
            }
            quickPanel = panel
        }
        quickRuntime.terminalState?.isSurfaceVisible = true
        quickPanel?.show()
        quickRuntime.terminalState?.requestFocus()
    }

    func refreshShortcutMenuItems() {
        guard let menu = NSApp.mainMenu else { return }
        let barNames = barSpaces.map { InterfaceLanguage.switchTo($0.definition.name) }
        func applyShortcuts(in group: NSMenu) {
            for item in group.items {
                if let nested = item.submenu { applyShortcuts(in: nested) }
                let title = item.title.trimmingCharacters(in: CharacterSet(charactersIn: "…"))
                // Space items carry the key for their place in the bar.
                let command = WorkspaceCommand.allCases.first(where: { $0.title == title && !WorkspaceCommand.spaceCommands.contains($0) })
                    ?? barNames.firstIndex(of: title).flatMap { WorkspaceCommand.space($0 + 1) }
                guard let command else {
                    if barNames.contains(title) { item.keyEquivalent = "" }
                    continue
                }
                let binding = shortcut(command)
                item.keyEquivalent = binding.key
                item.keyEquivalentModifierMask = binding.eventFlags
            }
        }
        for group in menu.items.compactMap(\.submenu) { applyShortcuts(in: group) }
    }

    // MARK: Floating in-screen windows

    func openFloatingWindow(_ kind: FloatingWindowKind) {
        if let page = workspaceSheet, page.isPage {
            workspaceSheet = nil
            if kind == .settings || kind == .looks { pageUnderWindow = page }
        }
        if !loadingWorkspace, openWindows.last != kind {
            let cue: RetroCue = switch kind {
            case .settings: .settings
            case .looks: .appearances
            case .projects: .projects
            case .exploreAgents: .explore
            case .files: .files
            case .approvals: .approvals
            case .call: .call
            case .joinCall: .guest
            }
            InterfaceSounds.shared.play(cue)
        }
        if showSpaceOverview { closeSpaceOverview() }
        closeFind(restoreFocus: false)
        if !calls.isLive(kind) { defocusTerminal() }
        openWindows.removeAll { $0 == kind }
        openWindows.append(kind)
        syncWindowFlags()
    }

    func focusFloatingWindow(_ kind: FloatingWindowKind) {
        guard openWindows.contains(kind), openWindows.last != kind else { return }
        openWindows.removeAll { $0 == kind }
        openWindows.append(kind)
    }

    func closeFloatingWindow(_ kind: FloatingWindowKind, restoreFocus: Bool = true) {
        let wasOpen = openWindows.contains(kind)
        openWindows.removeAll { $0 == kind }
        if kind == .files { fileBrowserProject = nil }
        syncWindowFlags()
        if wasOpen, kind.staysBeside { calls.windowClosed(kind) }
        if wasOpen, restoreFocus {
            if let page = pageUnderWindow, !openWindows.contains(.settings), !openWindows.contains(.looks) { showWorkspacePage(page) }
            else { freeTerminal() }
        }
    }

    /// Nothing stands between the keyboard and the terminal. A call's window does not count.
    var terminalIsFree: Bool { openWindows.allSatisfy(\.staysBeside) }

    func freeTerminal() {
        if terminalIsFree, workspaceSheet == nil { activeSpace.terminalState?.requestFocus() }
    }

    func toggleFloatingWindow(_ kind: FloatingWindowKind) {
        if openWindows.contains(kind) {
            closeFloatingWindow(kind)
        } else {
            openFloatingWindow(kind)
        }
    }

    func closeFrontFloatingWindow() {
        guard let top = openWindows.last(where: { !$0.staysBeside }) else { return }
        closeFloatingWindow(top)
    }

    func closeWindowOrSheet(_ kind: FloatingWindowKind) {
        if openWindows.contains(kind) {
            closeFloatingWindow(kind)
        } else {
            workspaceSheet = nil
        }
    }

    @Published var settingsSection: ForeloopSettings.SectionKind = .terminal

    func openSettings(section: ForeloopSettings.SectionKind = .terminal) {
        settingsSection = section
        reloadTerminalSettings()
        openFloatingWindow(.settings)
    }

    func toggleSettings() {
        if openWindows.contains(.settings) {
            closeFloatingWindow(.settings)
        } else {
            openSettings()
        }
    }

    private func syncWindowFlags() {
        syncingWindows = true
        defer { syncingWindows = false }
        let looksOpen = openWindows.contains(.looks)
        if showThemeInspector != looksOpen { showThemeInspector = looksOpen }
        let settingsOpen = openWindows.contains(.settings)
        if showSettingsWindow != settingsOpen { showSettingsWindow = settingsOpen }
        let projectsOpen = openWindows.contains(.projects)
        if showProjects != projectsOpen { showProjects = projectsOpen }
    }

    func toggleInstruments() {
        let closing = workspaceLayout == .severance ? showInlineMeters : showSidebar
        InterfaceSounds.shared.play(closing ? .fold : .instruments)
        if workspaceLayout == .severance {
            showInlineMeters.toggle()
        } else {
            showSidebar.toggle()
        }
    }

    func startActiveSpace() {
        startSpace(id: activeSpaceID)
    }

    func prepareClaudeContext() throws -> String {
        guard let executable = Bundle.main.executableURL else { throw CocoaError(.executableNotLoadable) }
        clearClaudeContext()
        let relay = ClaudeContextRelay(id: UUID())
        let settings = try ClaudeContext.settings(executable: executable.path, sessionID: relay.id)
        try relay.prepare()
        claudeRelay = relay
        claudeContextError = false
        return settings
    }

    func refreshClaudeContext() {
        guard let relay = claudeRelay else { return }
        let sample = try? ClaudeContext.load(from: relay.sampleURL)
        if let sample, let previous = claudeContext, sample.sampledAt < previous.sampledAt { return }
        if sample != claudeContext {
            claudeContext = sample
            if let usage = sample?.usage { archiveUsage(usage, platform: "claude") }
        }
    }

    func clearClaudeContext() {
        claudeRelay?.remove()
        claudeRelay = nil
        claudeContextOwner = nil
        claudeContext = nil
    }

    func clearClaudeTurnRelays() {
        for relay in claudeTurnRelays.values { relay.remove() }
        claudeTurnRelays = [:]
    }

    /// Sets up the Antigravity status-line relay and returns the session-only settings for `agy --settings`.
    func prepareAntigravityMeters(attention: UUID? = nil) throws -> String {
        guard let executable = Bundle.main.executableURL else { throw CocoaError(.executableNotLoadable) }
        clearAntigravityMeters()
        let relay = ClaudeContextRelay(id: UUID(), source: "Antigravity")
        let settings = try AntigravityStatus.settings(executable: executable.path, sessionID: relay.id,
                                                      attention: attention)
        try relay.prepare()
        antigravityRelay = relay
        antigravityMetersError = false
        return settings
    }

    func refreshAntigravityMeters() {
        guard let relay = antigravityRelay else { return }
        let sample = try? ClaudeContext.load(from: relay.sampleURL)
        if let sample, let previous = antigravityContext, sample.sampledAt < previous.sampledAt { return }
        if sample != antigravityContext {
            antigravityContext = sample
            if let usage = sample?.usage { archiveUsage(usage, platform: "antigravity") }
        }
    }

    func clearAntigravityMeters() {
        antigravityRelay?.remove()
        antigravityRelay = nil
        antigravityContextOwner = nil
        antigravityContext = nil
    }

    /// `--settings` with Foreloop's status line for an Antigravity session: its meters, for one session when the
    /// person has them on, and its attention state for every session while attention alerts are on (D-046).
    private func antigravityArguments(for pane: TerminalPane) -> [String] {
        let meters = useAntigravityMeters && antigravityRelay == nil
        let attention = attentionRelays[pane.id]?.id
        guard meters || attention != nil else { return [] }
        do {
            if meters {
                let settings = try prepareAntigravityMeters(attention: attention)
                antigravityContextOwner = pane.state
                return ["--settings", settings]
            }
            guard let executable = Bundle.main.executableURL else { return [] }
            return ["--settings", try AntigravityStatus.settings(executable: executable.path, sessionID: nil,
                                                                 attention: attention)]
        } catch {
            if meters { antigravityMetersError = true }
            return []
        }
    }

    /// Samples this Mac's memory while a Foreloop window is on screen, publishing only a change a meter would print.
    func refreshSystemMemory(now: Date = .now) {
        guard NSApp?.windows.contains(where: { $0.isVisible && $0.occlusionState.contains(.visible) }) ?? true else {
            return
        }
        let sample = SystemMemory.read(now: now)
        lastMemorySample = sample?.sampledAt
        if sample?.printed != systemMemory?.printed || (sample == nil) != (systemMemory == nil) {
            systemMemory = sample
        }
    }

    // MARK: Attention (D-046)

    /// Severance's Screen glow, in percent: 100, as the show draws it, unless the person set it (#94).
    var severanceGlowPercent: Int { terminalSettings.severanceGlow ?? 100 }

    func setSeveranceGlow(_ percent: Int) {
        let percent = min(100, max(0, percent))
        guard percent != severanceGlowPercent else { return }
        var settings = terminalSettings
        settings.severanceGlow = percent == 100 ? nil : percent
        guard saveTerminalSettings(settings) else { return }
        applyPhosphorGlow()
    }

    /// "Show when a Space needs you": on unless the person turned it off.
    var useSpaceAttention: Bool { terminalSettings.spaceAttention != false }

    func setSpaceAttention(_ enabled: Bool) {
        guard enabled != useSpaceAttention else { return }
        var settings = terminalSettings
        settings.spaceAttention = enabled ? nil : false
        guard saveTerminalSettings(settings) else { return }
        if !enabled {
            for space in spaces where space.attention != nil { space.attention = nil }
            for space in spaces {
                space.endAllTurns()
                for pane in space.panes { pane.workers.clear() }
                space.paneSignals.removeAll()
            }
            attentionWorking.removeAll()
            noticeGates.removeAll()
            backgroundWait = nil
            GrokAttentionHook.remove(from: grokHooksDirectory)
        }
        refreshAgentFace()
    }

    // Any agent can report child lifecycle events. Only documented provider hooks are configured.
    /// Makes the attention relay for a new agent session, and keeps Grok's hook file in place for a Grok session.
    private func prepareAttention(for pane: TerminalPane, in runtime: SpaceRuntime) -> AttentionRelay? {
        guard useSpaceAttention, pane.runsAgent else { return nil }
        let relay = AttentionRelay()
        do { try relay.prepare() } catch { return nil }
        attentionRelays[pane.id] = relay
        attentionWatches[pane.id] = AttentionRelayWatch(folder: relay.folder) { [weak self] in self?.refreshAttention() }
        if runtime.id == "grok" {
            _ = try? GrokAttentionHook.install(in: grokHooksDirectory)
            grokSharesService = GrokAttentionHook.sharesService(beside: grokHooksDirectory)
        }
        return relay
    }

    /// Codex sends its desktop notifications as OSC 9 whatever the terminal, and while its Space is on screen too:
    /// the event type alone can trigger an opt-in notice. Never forward the OSC body.
    private var codexAttentionArguments: [String] {
        guard useSpaceAttention else { return [] }
        return ["-c", "tui.notifications=true", "-c", #"tui.notification_method="osc9""#,
                "-c", #"tui.notification_condition="always""#]
    }

    /// Takes every agent's new signals and raises the Space's attention when it is out of sight.
    func refreshAttention() {
        for runtime in spaces {
            for pane in runtime.panes {
                let relay = attentionRelays[pane.id]
                let events = relay?.takeWorkers() ?? []
                // A program in the pane can be another agent, so only the Space's own counts.
                for report in relay?.takeConversations() ?? [] where report.agent == runtime.id && !(report.agent == "grok" && grokSharesService) {
                    conversations[pane.id, default: .init()].apply(report)
                }
                var signals = relay?.take() ?? []
                if signals.contains(.prompted) { conversations[pane.id]?.prompted() }
                guard useSpaceAttention else { continue }
                pane.workers.apply(events)
                if runtime.id == "codex", let at = pane.state.lastDesktopNotificationAt,
                   at > (attentionNotificationsSeen[pane.id] ?? .distantPast) {
                    attentionNotificationsSeen[pane.id] = at
                    signals.append(AttentionSignals.codex(pane.state.lastDesktopNotificationBody ?? ""))
                }
                for signal in signals { apply(signal, from: pane.id, in: runtime) }
            }
        }
        refreshAgentFace()
    }

    /// Whether any agent is working on a prompt: Claude between its prompt and its turn's end (#98), Antigravity
    /// between its working and idle status.
    var agentsWorking: Bool { spaces.contains { $0.turnInProgress } || !attentionWorking.isEmpty }

    var pendingChannelEdits: Int {
        approvals.count { approval in
            guard approval.state == .pending, case .managedEdit = approval.action else { return false }
            return true
        }
    }

    /// A pending edit needs review even if the worker has already exited.
    func refreshAgentFace() {
        let review: SpaceAttention? = useSpaceAttention && pendingChannelEdits > 0 ? .approval : nil
        let face = AgentFace.resolve(waits: spaces.map(\.attention) + [backgroundWait, review], working: agentsWorking)
        if face != agentFace { agentFace = face }
    }

    /// Foreloop came forward: the person can see the Space on screen, so its background wait is done.
    func clearBackgroundWait() {
        guard backgroundWait != nil else { return }
        backgroundWait = nil
        refreshAgentFace()
    }

    private func apply(_ signal: AttentionSignal, from pane: UUID, in runtime: SpaceRuntime) {
        // Only a working-to-idle transition reports a completed task.
        let paneSignal: AttentionSignal = signal == .idle && attentionWorking.contains(pane) ? .finished : signal
        if paneSignal == .finished { projectWork.finish(pane) }
        if terminalSettings.notifyOnAgentAttention == true,
           let source = SpaceDefinition.defaultEight.first(where: { $0.id == runtime.id && $0.id != "shell" }),
           let notice = noticeGates[pane, default: AgentNoticeGate()].accept(
               paneSignal, level: runtime.id == "antigravity",
               visible: NSApp?.isActive == true && isVisibleSpace(runtime.id)
                   && runtime.visiblePaneIDs(in: workspaceMode).contains(pane),
               separateFinish: claudeTurnRelays[pane] != nil && terminalSettings.notifyOnClaudeTurns == true,
               now: ProcessInfo.processInfo.systemUptime
           ) {
            deliverAgentNotice(source.name, notice)
        }
        if runtime.paneSignals[pane] != paneSignal {
            runtime.paneSignals[pane] = paneSignal
            switch paneSignal {
            case .prompted: InterfaceSounds.shared.play(.send)
            case .finished: InterfaceSounds.shared.play(.complete)
            case .approval: InterfaceSounds.shared.play(.approval)
            case .question: InterfaceSounds.shared.play(.question)
            case .working, .idle: break
            }
        }
        let state: SpaceAttention
        switch signal {
        case .prompted:
            runtime.beginTurn(in: pane)
            return
        case .working:
            attentionWorking.insert(pane)
            return
        case .idle:
            runtime.endTurn(in: pane)
            guard attentionWorking.remove(pane) != nil else { return }
            state = .finished
        case .finished, .question, .approval:
            if signal == .finished {
                attentionWorking.remove(pane)
                runtime.endTurn(in: pane)
            }
            guard let attention = signal.attention else { return }
            state = attention
        }
        raiseAttention(state, in: runtime)
    }

    /// A Space on screen is already in view; one out of sight keeps its most urgent wait, and VoiceOver hears of a
    /// new or more urgent one.
    func raiseAttention(_ state: SpaceAttention, in runtime: SpaceRuntime) {
        if isVisibleSpace(runtime.id) {
            // Not a mark in the Space bar, but the face keeps it while Foreloop is in the background (#101).
            if NSApp?.isActive == false, backgroundWait.map({ state > $0 }) ?? true { backgroundWait = state }
            refreshAgentFace()
            return
        }
        defer { refreshAgentFace() }
        guard runtime.attention.map({ state > $0 }) ?? true else { return }
        runtime.attention = state
        objectWillChange.send()
        announce("\(runtime.definition.name) \(state.spoken)")
    }

    /// VoiceOver hears announcements only from the frontmost active window, as Apple's own example posts them;
    /// one posted on the app object is not spoken.
    private func announce(_ text: String) {
        guard let window = NSApp?.keyWindow ?? NSApp?.mainWindow else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: text,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    func refreshClaudeTurns() {
        for relay in claudeTurnRelays.values {
            let completed = relay.takeTurns()
            if terminalSettings.notifyOnClaudeTurns == true {
                for _ in 0..<min(completed, 10) { deliverClaudeNotification() }
            }
        }
    }

    func claudeArguments(for pane: TerminalPane, in directory: String) -> [String] {
        let context = useClaudeContext && claudeRelay == nil
        let turns = terminalSettings.notifyOnClaudeTurns == true
        let attention = attentionRelays[pane.id]?.id
        guard context || turns || attention != nil || skillActivity != nil, let executable = Bundle.main.executableURL else { return [] }
        do {
            let relay = ClaudeContextRelay(id: UUID())
            let skillDatabase: URL?
            if let store = skillActivity, (try? store.openSession(relay.id, project: directory)) != nil {
                skillDatabase = store.url
            } else {
                skillDatabase = nil
            }
            // The person's own status line keeps its layout; the relay runs its command (#61).
            let own = context ? ClaudeOwnStatusLine.resolve(projectDirectory: URL(fileURLWithPath: directory),
                                                            environment: ProcessInfo.processInfo.environment) : nil
            let settings = try ClaudeContext.settings(executable: executable.path, sessionID: relay.id,
                                                       statusLine: context, trackTurns: turns, ownStatusLine: own,
                                                       attention: attention, skillDatabase: skillDatabase)
            if context || turns { try relay.prepare() }
            if context {
                claudeRelay = relay
                claudeContextOwner = pane.state
            }
            if turns { claudeTurnRelays[pane.id] = relay }
            if skillDatabase != nil { skillSessions[pane.id] = relay.id }
            claudeContextError = false
            return ["--settings", settings]
        } catch {
            claudeContextError = true
            return []
        }
    }

    func selectSlot(_ slot: Int) {
        let bar = barSpaceIDs
        guard bar.indices.contains(slot - 1) else { return }
        selectSpace(id: bar[slot - 1])
    }

    var canStepTab: Bool {
        activeSpace.tabs.count > 1 && canChangeSpacePair && terminalIsFree && pendingPastePrompt == nil
    }

    func stepTab(forward: Bool) {
        let tabs = activeSpace.tabs
        guard canStepTab, let index = tabs.firstIndex(where: { $0.id == activeSpace.activeTabID }) else { return }
        let next = (index + (forward ? 1 : tabs.count - 1)) % tabs.count
        selectTab(tabs[next].id)
    }

    func stepSpace(delta: Int) {
        let bar = barSpaceIDs
        guard let currentIndex = bar.firstIndex(of: activeSpaceID) else { return }
        selectSpace(id: bar[(currentIndex + delta + bar.count) % bar.count])
    }

    // MARK: Space bar

    private var spaceCatalogue: [SpaceBar.Entry] {
        spaces.map { SpaceBar.Entry(id: $0.id, isInstalled: $0.resolution.isInstalled, isCustom: $0.id.hasPrefix("custom-")) }
    }

    /// The Spaces the person keeps in the bar, in order (see `SpaceBar` for the default rule).
    var barSpaceIDs: [String] { SpaceBar.members(saved: terminalSettings.spaceBar, catalogue: spaceCatalogue) }
    var barSpaces: [SpaceRuntime] { barSpaceIDs.compactMap { id in spaces.first { $0.id == id } } }
    /// Every agent Foreloop knows: the built-in agents, then custom Spaces. Shell isn't an agent.
    var agentCatalogue: [SpaceRuntime] { spaces.filter { $0.id != SpaceBar.permanentID } }
    func isInBar(_ id: String) -> Bool { barSpaceIDs.contains(id) }

    /// Adds a Space to the bar at its catalogue position. Nothing is installed or started.
    @discardableResult
    func addSpace(id: String) -> Bool {
        guard spaces.contains(where: { $0.id == id }) else { return false }
        let current = barSpaceIDs
        guard !current.contains(id) else { return true }
        return saveBar(SpaceBar.adding(id, to: current, catalogue: spaces.map(\.id)))
    }

    private func saveBar(_ members: [String]) -> Bool {
        var settings = terminalSettings
        settings.spaceBar = members
        guard saveTerminalSettings(settings) else { return false }
        // Menu keys follow the bar's order.
        DispatchQueue.main.async { [weak self] in self?.refreshShortcutMenuItems() }
        return true
    }

    /// Takes a Space out of the bar, asking first when its session is running. Shell stays.
    /// The CLI stays installed and a custom Space keeps its definition; Explore Agents adds it back.
    func removeSpace(id: String) {
        guard id != SpaceBar.permanentID, isInBar(id), let runtime = spaces.first(where: { $0.id == id }) else { return }
        guard runtime.isRunning else {
            reviewSessionClose(runtime.panes, in: runtime) { self.completeRemoval(of: runtime) }
            return
        }
        let name = runtime.definition.name
        let asked = ask(WorkspaceConfirmation(
            title: InterfaceLanguage.format("Remove %@ from the bar?", name),
            message: InterfaceLanguage.format("Its running session will end. %@ stays installed, and you can add it back from Explore Agents.", name),
            confirmTitle: "Remove",
            confirm: { [weak self, weak runtime] in
                guard let self, let runtime else { return }
                self.reviewSessionClose(runtime.panes, in: runtime) { self.completeRemoval(of: runtime) }
            }))
        if !asked { InterfaceSounds.shared.play(.warning) }
    }

    private func completeRemoval(of runtime: SpaceRuntime) {
        let current = barSpaceIDs
        let next = SpaceBar.removing(runtime.id, from: current)
        guard next != current else { return }
        let pair = spacePair
        var settings = terminalSettings
        settings.spaceBar = next
        if pair?.contains(runtime.id) == true { settings.spacePair = nil }
        guard saveTerminalSettings(settings) else { return }
        DispatchQueue.main.async { [weak self] in self?.refreshShortcutMenuItems() }
        if let pair, pair.contains(runtime.id) { selectSpace(id: pair.left == runtime.id ? pair.right : pair.left) }
        else if activeSpaceID == runtime.id { selectSpace(id: SpaceBar.neighbour(of: runtime.id, in: current)) }
        if !runtime.panes.isEmpty { removePanes(Set(runtime.panes.map(\.id)), in: runtime) }
        installNotices[runtime.id] = nil
    }

    func showExploreAgents() {
        redetectCLIs()
        openFloatingWindow(.exploreAgents)
    }

    // MARK: Installing a missing CLI

    func installPlan(for id: String) -> CLIInstallPlan? {
        guard let runtime = spaces.first(where: { $0.id == id }), !runtime.id.hasPrefix("custom-") else { return nil }
        return CLIInstallPlan.available(for: runtime.definition)
    }

    /// Shows the install confirmation. Nothing runs until the person chooses Install there.
    /// It is always its own dialog. Over Explore Agents, Cancel uncovers the list again.
    func requestInstall(spaceID: String) {
        guard let plan = installPlan(for: spaceID), !installingSpaceIDs.contains(spaceID) else { return }
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        pendingInstall = plan
        installReturnSheet = workspaceSheet
        workspaceSheet = .installCLI
    }

    /// Nothing ran. Returns to the panel the person came from.
    func cancelInstall() {
        pendingInstall = nil
        if workspaceSheet == .installCLI { workspaceSheet = installReturnSheet }
        installReturnSheet = nil
    }

    /// The person approved the command shown in the confirmation: record it and run it where they can watch.
    func approveInstall() {
        guard let plan = pendingInstall else { return }
        pendingInstall = nil
        installReturnSheet = nil
        workspaceSheet = nil
        // The install runs in a terminal the person was told they can watch, so the list makes way for it.
        if openWindows.contains(.exploreAgents) { closeFloatingWindow(.exploreAgents, restoreFocus: false) }
        let approval = WorkspaceApproval(id: UUID(), title: InterfaceLanguage.format("Install %@", plan.platform), target: plan.command,
                                         action: .install(plan), state: .running)
        addApproval(approval)
        if !runInstall(plan, approvalID: approval.id) { finishInstallApproval(approval.id, failure: "Foreloop couldn’t open a terminal for the install.") }
    }

    /// Runs an approved install in its Space's own terminal (Shell for a plan without a Space), so its output and
    /// errors stay on screen. When it finishes, Foreloop looks for the CLI again and starts the Space.
    private func runInstall(_ plan: CLIInstallPlan, approvalID: UUID) -> Bool {
        let runtime = plan.spaceID.flatMap { id in spaces.first { $0.id == id } } ?? spaces.first { $0.id == SpaceBar.permanentID }
        guard let runtime, runtime.id != SpaceBar.permanentID || runtime.resolution.isInstalled else { return false }
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent("foreloop-install-\(UUID().uuidString).status")
        selectSpace(id: runtime.id)
        let existing = Set(runtime.panes.map(\.id))
        launchPane(in: runtime, directory: activeProjectPath, commandOverride: plan.runnable(marker: marker))
        guard let pane = runtime.panes.first(where: { !existing.contains($0.id) }) else { return false }
        if let id = plan.spaceID {
            installNotices[id] = nil
            installingSpaceIDs.insert(id)
        }
        Task { await watchInstall(plan, runtime: runtime, paneID: pane.id, marker: marker, approvalID: approvalID) }
        return true
    }

    private func watchInstall(_ plan: CLIInstallPlan, runtime: SpaceRuntime, paneID: UUID, marker: URL, approvalID: UUID) async {
        defer {
            try? FileManager.default.removeItem(at: marker)
            if let id = plan.spaceID { installingSpaceIDs.remove(id) }
        }
        var status: Int32?
        while status == nil {
            try? await Task.sleep(for: .milliseconds(500))
            if let text = try? String(contentsOf: marker, encoding: .utf8) {
                status = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? -1
            } else if !runtime.panes.contains(where: { $0.id == paneID }) {
                finishInstallApproval(approvalID, failure: "The install stopped before it finished.", spaceID: plan.spaceID)
                return
            }
        }
        guard let status, status == 0 else {
            finishInstallApproval(approvalID, failure: "The install command exited with status \(status ?? -1). Its output is in the terminal.",
                                  spaceID: plan.spaceID)
            return
        }
        guard let spaceID = plan.spaceID else {
            finishInstallApproval(approvalID, failure: nil)
            return
        }
        let found = CLIResolver.resolve(candidates: runtime.definition.binaryCandidates)
        guard found.isInstalled else {
            finishInstallApproval(approvalID, failure: "The install finished, but Foreloop can’t find \(runtime.definition.commandName) yet.",
                                  spaceID: spaceID)
            return
        }
        finishInstallApproval(approvalID, failure: nil)
        runtime.updateResolution(found)
        addSpace(id: spaceID)
        launchPane(in: runtime, directory: activeProjectPath)
    }

    private func finishInstallApproval(_ id: UUID, failure: String?, spaceID: String? = nil) {
        if let spaceID { installNotices[spaceID] = failure }
        guard let index = approvals.firstIndex(where: { $0.id == id }) else { return }
        approvals[index].state = failure == nil ? .approved : .failed
        approvals[index].statusDetail = failure
    }

    /// Looks for one Space's CLI again, for example after installing it outside Foreloop.
    func checkInstallAgain(spaceID: String) {
        guard let runtime = spaces.first(where: { $0.id == spaceID }), !spaceID.hasPrefix("custom-"),
              spaceID != SpaceBar.permanentID else { return }
        let found = CLIResolver.resolve(candidates: runtime.definition.binaryCandidates)
        guard found != runtime.resolution else { return }
        runtime.updateResolution(found)
        if found.isInstalled { installNotices[spaceID] = nil }
        objectWillChange.send()
    }

    func startSpace(id: String, overrideArguments: [String]? = nil, workingDirectory: String? = nil) {
        guard let runtime = spaces.first(where: { $0.id == id }) else { return }
        guard runtime.terminalState == nil else {
            syncSurfaceVisibility()
            return
        }
        launchPane(in: runtime, overrideArguments: overrideArguments, directory: workingDirectory ?? activeProjectPath)
    }

    func newTab() {
        let runtime = activeSpace
        guard runtime.activeTab != nil else { startActiveSpace(); return }
        launchPane(in: runtime, directory: launchDirectory(for: runtime))
    }

    func showRemoteHosts() {
        guard canChangeSpacePair || page != nil else { return }
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        workspaceSheet = .remoteHosts
    }

    func connectSSH(_ host: SSHHost) -> Bool {
        guard canChangeSpacePair || workspaceSheet == .remoteHosts && confirmation == nil, FileManager.default.isExecutableFile(atPath: "/usr/bin/ssh"),
              let shell = spaces.first(where: { $0.id == "shell" }) else { return false }
        workspaceSheet = nil
        selectSpace(id: shell.id)
        guard activeSpace === shell else { return false }
        let before = shell.tabs.count
        let command = (["/usr/bin/ssh"] + host.arguments).map(Self.shellQuoted).joined(separator: " ")
        launchPane(in: shell, directory: FileManager.default.homeDirectoryForCurrentUser.path, commandOverride: command)
        return shell.tabs.count > before
    }

    func openShell(using profile: ShellProfile) {
        do {
            let validated = try profile.validated()
            let directory = validated.workingDirectory.isEmpty ? activeProjectPath : validated.workingDirectory
            selectSpace(id: "shell")
            let window = activeSpace.terminalState?.attachedPlatformView?.window
            launchPane(in: activeSpace, directory: directory, profile: validated)
            window?.makeKeyAndOrderFront(nil)
        } catch {
            settingsError = error.localizedDescription
        }
    }

    func reloadTerminalSettings() {
        guard let terminalSettingsURL, FileManager.default.fileExists(atPath: terminalSettingsURL.path) else { return }
        do {
            let next = try TerminalSettings.read(from: terminalSettingsURL)
            let changesMode = workspaceMode != (next.workspaceMode ?? .studio)
            terminalSettings = next
            // No saved choice means on, so a settings file from before these toggles turns both meters on.
            if useClaudeContext != (next.claudeMeters ?? true) { useClaudeContext = next.claudeMeters ?? true }
            if useAntigravityMeters != (next.antigravityMeters ?? true) {
                useAntigravityMeters = next.antigravityMeters ?? true
            }
            updateCustomSpaces()
            settingsError = nil
            if !loadingWorkspace {
                if !next.restoresWorkspace { stopWorkspaceRecovery() }
                else if !next.retainsShellOutput { clearRecoveredOutput() }
            }
            if changesMode { syncSurfaceVisibility() }
            if shortcutMonitor != nil {
                refreshShortcutMenuItems()
                refreshQuickShortcut()
            }
        } catch {
            settingsError = "Couldn’t read Terminal settings."
        }
    }

    func setWorkspaceMode(_ mode: WorkspaceMode) {
        guard mode != workspaceMode else { return }
        var settings = terminalSettings
        settings.workspaceMode = mode
        if saveTerminalSettings(settings) {
            for space in spaces {
                space.floatingPane = nil
                space.zoomedPaneID = nil
            }
            syncSurfaceVisibility()
        }
    }

    func showCustomSpaceEditor() {
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        workspaceSheet = .customSpace
    }

    func showSetup() {
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        workspaceSheet = .setup
    }

    @discardableResult
    func finishSetup(profiles: [ShellProfile], font: ImportedShellProfile.FontChoice?) -> Bool {
        var settings = terminalSettings
        var names = Set(settings.profiles.map { $0.name.lowercased() })
        do {
            for profile in profiles where names.insert(profile.name.lowercased()).inserted {
                try settings.saveProfile(profile)
            }
        } catch {
            settingsError = "Couldn’t import the selected shell profiles."
            return false
        }
        settings.setupCompleted = true
        guard saveTerminalSettings(settings) else { return false }
        if let font {
            var changed = look
            changed.font = font.family
            changed.fontSize = font.size
            changed.fontStyle = nil
            look = changed
        }
        return true
    }

    func showPlatformAccounts() {
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        workspaceSheet = .platformAccounts
    }

    func redetectCLIs() {
        let paths = CLIResolver.defaultSearchPaths()
        for index in spaces.indices {
            let runtime = spaces[index]
            guard !runtime.id.hasPrefix("custom-"), runtime.id != "shell", runtime.panes.isEmpty else { continue }
            let resolution = CLIResolver.resolve(candidates: runtime.definition.binaryCandidates, searchPaths: paths)
            if resolution != runtime.resolution {
                spaces[index] = SpaceRuntime(definition: runtime.definition, resolution: resolution)
            }
        }
    }

    func showMCPInventory() {
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        workspaceSheet = .mcpInventory
    }

    func readMCPInventory(for project: RegisteredProject?) async -> [MCPInventory.Entry] {
        let home = skillHome
        let codexHome = home == URL.homeDirectory ? ProcessInfo.processInfo.environment["CODEX_HOME"].flatMap {
            $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil
        } : nil
        return await Task.detached { MCPInventory.read(home: home, project: project, codexHome: codexHome) }.value
    }

    func isCodexMCPExcluded(_ name: String) -> Bool { terminalSettings.excludedCodexMCPServers?.contains(name) == true }

    func setCodexMCPExcluded(_ name: String, excluded: Bool) {
        guard MCPInventory.isCodexOverrideName(name) else { return }
        var settings = terminalSettings
        var exclusions = Set(settings.excludedCodexMCPServers ?? [])
        if excluded { exclusions.insert(name) } else { exclusions.remove(name) }
        guard exclusions.count <= 100 else { return }
        settings.excludedCodexMCPServers = exclusions.sorted()
        _ = saveTerminalSettings(settings)
    }

    func setCodexMCPKeychain(_ enabled: Bool) {
        var settings = terminalSettings
        settings.codexMCPKeychain = enabled
        _ = saveTerminalSettings(settings)
    }

    var codexMCPArguments: [String] {
        let store = terminalSettings.codexMCPKeychain == true ? ["-c", MCPLoginPlan.keychainSetting] : []
        return store + (terminalSettings.excludedCodexMCPServers ?? []).flatMap { name in
            ["-c", "mcp_servers.\(name).enabled=false"]
        }
    }

    func mcpLoginPlan(for entry: MCPInventory.Entry) -> MCPLoginPlan? {
        guard let binary = spaces.first(where: { $0.id == "codex" })?.resolution.binaryPath else { return nil }
        return MCPLoginPlan(entry: entry, binary: binary, projectPath: activeProjectPath)
    }

    func queueMCPLogin(_ plan: MCPLoginPlan) {
        addApproval(WorkspaceApproval(id: UUID(), title: InterfaceLanguage.format("Sign in to %@ with Codex", plan.entry.name), target: plan.command,
                                      action: .mcpLogin(plan)))
        showApprovals()
    }

    func showLookFileEditor() {
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        workspaceSheet = .lookFile
    }

    func showWorkspaceExport() {
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        workspaceSheet = .workspaceExport
    }

    func showDiagnostics() {
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        workspaceSheet = .diagnostics
    }

    func showApprovals() {
        if workspaceSheet == .channels { workspaceSheet = nil }
        openFloatingWindow(.approvals)
    }

    func queueTrashApproval(_ file: ProjectFiles.Entry, project: RegisteredProject) {
        guard !file.isDirectory, (try? ProjectFiles(project: project).entry(at: file.relativePath)) == file else { return }
        let approval = WorkspaceApproval(id: UUID(), title: InterfaceLanguage.text("Move file to Trash"), target: file.url.path,
                                         action: .trash(file, project))
        addApproval(approval)
        showApprovals()
    }

    func queueWorktreeApproval(_ plan: AgentWorktree, channel: ChannelStore.Channel) {
        let approval = WorkspaceApproval(id: UUID(), title: InterfaceLanguage.text("Create agent worktree"), target: plan.command,
                                         action: .worktree(plan, channel))
        addApproval(approval)
        showApprovals()
    }

    func queueInstallApproval(_ plan: CLIInstallPlan) {
        addApproval(WorkspaceApproval(id: UUID(), title: InterfaceLanguage.format("Install %@", plan.platform + " CLI"), target: plan.command, action: .install(plan)))
        showApprovals()
    }

    func queueProjectGitApproval(_ plan: ProjectGitAction) {
        addApproval(WorkspaceApproval(id: UUID(), title: plan.title, target: plan.command, action: .projectGit(plan)))
        showApprovals()
    }

    func submitChannelInput(_ body: String, channel: ChannelStore.Channel, project: RegisteredProject,
                            postTaskOnly: Bool = false) async throws {
        guard let store = channelStore, inspectedProject == project, workspaceSheet == .channels else {
            throw ChannelCommand.InputError.stale
        }
        let roster = agentRoster
        let memberIDs = try await Task.detached { try store.members(in: channel) }.value
        let members = roster.profiles.filter { memberIDs.contains($0.id) && $0.archivedAt == nil }
        let command = try ChannelCommand.parse(body, members: members)
        guard let command, !(postTaskOnly && command.kind == .prompt) else {
            try await Task.detached { try store.post(body, to: channel, roster: roster) }.value
            InterfaceSounds.shared.play(.postTask)
            channelRunRevision += 1
            return
        }
        let binary = command.agent.flatMap { agent in spaces.first { $0.id == agent.platformID }?.resolution.binaryPath }
        let plan = try await Task.detached {
            try ChannelCommandPlan(command: command, channel: channel, project: project, store: store, binary: binary)
        }.value
        guard inspectedProject == project, workspaceSheet == .channels else { throw ChannelCommand.InputError.stale }
        addApproval(WorkspaceApproval(id: plan.id, title: command.kind.rawValue + " in " + channel.name,
                                      target: plan.reviewText, action: .channelCommand(plan)))
        showApprovals()
    }

    private func executeChannelCommand(_ plan: ChannelCommandPlan, store: ChannelStore, child: ManagedChannelChild) async {
        var recorded = false
        do {
            try await Task.detached { try plan.validate(in: store) }.value
            guard !child.isStopped, projects.entry(at: plan.project.path) != nil,
                  plan.command.agent.map(agentRoster.profiles.contains) != false else { throw ChannelCommand.InputError.stale }
            if let agent = plan.command.agent, plan.command.kind != .shell {
                guard spaces.first(where: { $0.id == agent.platformID })?.resolution.binaryPath == plan.binary else {
                    throw ChannelCommand.InputError.invalidTarget
                }
            }
            try store.recordCommand(plan.id, command: plan.command, directory: plan.directory, in: plan.channel)
            recorded = true
            let status: String
            let output: String
            let succeeded: Bool
            if plan.command.kind == .shell {
                let result = try await Task.detached { try plan.runShell(child: child) }.value
                status = result.status
                output = result.output
                succeeded = result.succeeded
            } else if let agent = plan.command.agent, let space = spaces.first(where: { $0.id == agent.platformID }) {
                workspaceSheet = nil
                selectSpace(id: space.id)
                let before = Set(space.panes.map(\.id))
                launchPane(in: space, directory: plan.directory, extraArguments: plan.modelArguments)
                guard let pane = space.activePane, !before.contains(pane.id), pane.runsAgent,
                      pane.directory == plan.directory else { throw ChannelCommand.InputError.invalidTarget }
                closeFloatingWindow(.approvals, restoreFocus: false)
                channelDrafts[pane.id] = plan
                status = "Opened in " + space.definition.name + " for review"
                output = ""
                succeeded = true
            } else { throw ChannelCommand.InputError.invalidTarget }
            try store.finishCommand(plan.id, in: plan.channel, status: status, output: output)
            if plan.command.kind == .shell { InterfaceSounds.shared.play(succeeded ? .terminalDone : .warning) }
            if let index = approvals.firstIndex(where: { $0.id == plan.id }) {
                approvals[index].state = succeeded ? .approved : .failed
                approvals[index].statusDetail = status
            }
        } catch {
            if recorded { try? store.finishCommand(plan.id, in: plan.channel, status: "Result unconfirmed") }
            if let index = approvals.firstIndex(where: { $0.id == plan.id }) {
                approvals[index].state = recorded ? .unconfirmed : .failed
                approvals[index].statusDetail = error.localizedDescription
            }
        }
        channelRunRevision += 1
    }

    func insertChannelDraft(_ id: UUID) {
        guard let pane = activeSpace.activePane, pane.runsAgent, let plan = channelDrafts[pane.id], plan.id == id,
              plan.directory == pane.directory, plan.command.agent?.platformID == activeSpaceID,
              activeSpace.terminalStatus == .open, let terminal = activeSpace.terminalState else { return }
        let text = plan.draftText
        if text.contains(where: \.isNewline) {
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setString(text, forType: .string) else { return }
        } else if !terminal.pasteWithProtection(text: text) { return }
        channelDrafts[pane.id] = nil
        terminal.requestFocus()
    }

    func dismissChannelDraft(_ id: UUID) {
        guard let pane = activeSpace.activePane, channelDrafts[pane.id]?.id == id else { return }
        channelDrafts[pane.id] = nil
    }

    /// Freeze the visible route at Send. No reply or background event can add a recipient.
    func sendChannelTask(_ body: String, preview: [ChannelStore.Assignment], channel: ChannelStore.Channel,
                         project: RegisteredProject, includeProject: Bool = false,
                         quoting source: ChannelStore.DiscussionItem? = nil) async throws {
        guard let store = channelStore, workspaceSheet == .channels, inspectedProject == project,
              !endingManagedChannels, !preview.isEmpty else { throw ChannelCommand.InputError.stale }
        let roster = agentRoster
        let policy = channelPolicy
        let binaries = try preview.map { assignment in
            guard ManagedChannelRun.supports(assignment.agent), roster.profiles.contains(assignment.agent),
                  let binary = spaces.first(where: { $0.id == assignment.agent.platformID })?.resolution.binaryPath,
                  FileManager.default.isExecutableFile(atPath: binary) else { throw ManagedChannelRun.RunError.unsupportedPolicy }
            return binary
        }
        let (tickets, replies) = try await Task.detached {
            let quoted: [String] = try source.map { item in
                let name = roster.profiles.first { $0.id == item.agent }?.name ?? "Agent"
                return [name + "\n" + (try store.verifiedQuote(item, in: channel))]
            } ?? []
            return (try store.post(body, to: channel, roster: roster, expecting: preview), quoted)
        }.value
        channelRunRevision += 1
        channelDeliveryError = nil
        let steps = tickets.indices.map { Delivery.Step(agent: preview[$0].agent, binary: binaries[$0], ticket: tickets[$0]) }
        await startNext(Delivery(remaining: steps, replies: replies, policy: policy, includeProject: includeProject),
                        channel: channel, project: project, store: store)
    }

    private func startNext(_ delivery: Delivery, channel: ChannelStore.Channel, project: RegisteredProject,
                           store: ChannelStore) async {
        var next = delivery
        guard !next.remaining.isEmpty, !endingManagedChannels else { return }
        let step = next.remaining.removeFirst()
        let agent = step.agent
        do {
            guard agentRoster.profiles.contains(agent), projects.entry(at: project.path) == project,
                  spaces.first(where: { $0.id == agent.platformID })?.resolution.binaryPath == step.binary else {
                throw ManagedChannelRun.RunError.reviewChanged
            }
            let tree = try await Task.detached {
                try store.worktrees(in: channel).first { $0.agentID == agent.id } ?? .readOnly(agentID: agent.id, in: channel)
            }.value
            try await reviewManagedRun(step.ticket, channel: channel, project: project, worktree: tree,
                                       requested: next.policy, context: .init(previous: next.replies, includeProject: next.includeProject),
                                       expected: agent, binary: step.binary, continuation: next)
        } catch {
            // The tickets were saved already. Keep them available to retry without posting a duplicate.
            let detail = (error as? LocalizedError)?.errorDescription ?? "Check the Channel member and provider."
            let message = InterfaceLanguage.format("Stopped before %@. The remaining tasks are saved.", agent.name) + " " + detail
            diagnostics.append(category: "Channels", message: SafetyGuards.redactSecrets(in: message))
            channelDeliveryError = (channel.id, SafetyGuards.redactSecrets(in: message))
            channelRunRevision += 1
        }
    }

    @Published private(set) var channelDeliveryError: (UUID, String)?

    func reviewSavedAgent(_ agent: AgentProfile, project: RegisteredProject, task: String) async throws {
        guard workspaceSheet == .agents, !endingManagedChannels, let store = channelStore,
              projects.entry(at: activeProjectPath) == project, agentRoster.profiles.contains(agent),
              let binary = spaces.first(where: { $0.id == agent.platformID })?.resolution.binaryPath,
              FileManager.default.isExecutableFile(atPath: binary) else { throw ChannelCommand.InputError.stale }
        let session = try SavedAgentSession(agent: agent, project: project, task: task)
        let roster = agentRoster, rules = globalRules
        let (channel, ticket) = try await Task.detached {
            try session.save(in: store, roster: roster, rules: rules)
        }.value
        channelRunRevision += 1
        try await reviewManagedRun(ticket, channel: channel, project: project,
                                   worktree: .readOnly(agentID: agent.id, in: channel),
                                   requested: .ask, context: .init(previous: [], includeProject: true, savedSession: session),
                                   expected: agent, binary: binary)
    }

    func reviewManagedRun(_ ticket: ChannelStore.Ticket, channel: ChannelStore.Channel, project: RegisteredProject,
                          worktree: ChannelStore.Worktree, editFiles: [URL] = [],
                          requested: ChannelPolicy = .ask, context: ManagedChannelRun.Context? = nil,
                          expected: AgentProfile? = nil, binary expectedBinary: String? = nil,
                          continuation: Delivery? = nil) async throws {
        guard let agent = agentRoster.profiles.first(where: { $0.id == ticket.agentID }),
              let binary = spaces.first(where: { $0.id == agent.platformID })?.resolution.binaryPath,
              let store = channelStore else {
            throw ManagedChannelRun.RunError.unsupportedPolicy
        }
        guard expected == nil || expected == agent, expectedBinary == nil || expectedBinary == binary else {
            throw ManagedChannelRun.RunError.reviewChanged
        }
        let budget = AgentBudget.assess(limit: agent.budgetPercent, platform: agent.platformID, agent: agent.id, share: managedBudgetReader(agent))
        let rules = globalRules
        let plan = try await Task.detached {
            let inbox = try store.inbox(for: agent.id, in: channel, assignment: ticket.id)
                .filter { context == nil || $0.kind == .assignment }
            let plan = try ManagedChannelRun.prepare(project: project, channel: channel, ticket: ticket, agent: agent,
                                                     worktree: worktree, binary: binary, globalRules: rules, editFiles: editFiles, inbox: inbox, budget: budget, context: context)
            if let edit = plan.edit { try store.withEditAssignment(ticket, worktree: worktree, in: channel, paths: edit.paths) {} }
            return plan
        }.value
        guard !endingManagedChannels, agentRoster.profiles.contains(agent),
              continuation != nil || (context?.savedSession != nil
                ? workspaceSheet == .agents && projects.entry(at: activeProjectPath) == project
                : workspaceSheet == .channels && inspectedProject == project) else {
            throw ManagedChannelRun.RunError.reviewChanged
        }
        let title = switch plan.edit?.files.count {
        case nil: "Run read-only \(plan.provider.title) task as \(agent.name)"
        case 1: "Ask \(agent.name) to propose an edit"
        case let count?: "Ask \(agent.name) to propose edits to \(count) files"
        }
        let review = requested.requiresReview(budget: budget) || channelPolicy.requiresReview(budget: budget)
            || context?.includeProject != false
        if let continuation, !continuation.remaining.isEmpty { deliveries[plan.id] = continuation }
        if !review, requested == .autonomous, channelPolicy == .autonomous, plan.edit != nil { automaticEdits.insert(plan.id) }
        addApproval(WorkspaceApproval(id: plan.id, title: title, target: plan.reviewText, action: .managedRun(plan)))
        if review { showApprovals() }
        else { resolveApproval(plan.id, allow: true) }
    }

    func resolveApproval(_ id: UUID, allow: Bool, managedRunDeadline: TimeInterval = 180) {
        guard let index = approvals.firstIndex(where: { $0.id == id && $0.state == .pending }) else { return }
        InterfaceSounds.shared.play(allow ? .accept : .cancel)
        switch approvals[index].action {
        case .paste:
            if let paste = pasteApprovals.all.first(where: { $0.id == id }) { respondToPaste(paste, allow: allow) }
        case .trash(let file, let project):
            guard allow else { approvals[index].state = .declined; return }
            guard (try? ProjectFiles(project: project).entry(at: file.relativePath)) == file else {
                approvals[index].state = .failed
                return
            }
            do {
                try moveFileToTrash(file.url)
                approvals[index].state = .approved
                projectFilesRefreshRequest += 1
            } catch {
                approvals[index].state = .failed
            }
        case .worktree(let plan, let channel):
            guard allow else { approvals[index].state = .declined; return }
            guard let store = channelStore,
                  agentRoster.profiles.contains(where: { $0.id == plan.agentID && $0.archivedAt == nil }) else {
                approvals[index].state = .failed
                return
            }
            approvals[index].state = .running
            Task {
                let state: WorkspaceApproval.State
                do {
                    try await Task.detached {
                        guard try store.members(in: channel).contains(plan.agentID) else { throw ChannelStore.StoreError.unavailable }
                        try plan.execute()
                        try store.recordWorktree(for: plan.agentID, folder: plan.destination, branch: plan.branch, in: channel)
                    }.value
                    state = .approved
                } catch {
                    state = .failed
                }
                if let index = approvals.firstIndex(where: { $0.id == id }) { approvals[index].state = state }
            }
        case .install(let plan):
            guard allow else { approvals[index].state = .declined; return }
            approvals[index].state = .running
            workspaceSheet = nil
            if !runInstall(plan, approvalID: id) {
                finishInstallApproval(id, failure: "Foreloop couldn’t open a terminal for the install.")
            }
        case .projectGit(let plan):
            guard allow else { approvals[index].state = .declined; return }
            approvals[index].state = .running
            Task {
                let state = await Task.detached { plan.execute() }.value
                if let index = approvals.firstIndex(where: { $0.id == id }) { approvals[index].state = state }
            }
        case .mcpLogin(let plan):
            guard allow else { approvals[index].state = .declined; return }
            approvals[index].state = .running
            Task {
                let project = projects.entry(at: plan.projectPath)
                let configured = await readMCPInventory(for: project)
                guard let index = approvals.firstIndex(where: { $0.id == id && $0.state == .running }) else { return }
                guard configured.filter({ $0.platform == .codex && $0.name == plan.entry.name }) == [plan.entry],
                      let codex = spaces.first(where: { $0.id == "codex" && $0.resolution.binaryPath == plan.binary }),
                      ProjectRegistry.existingFolder(URL(fileURLWithPath: plan.projectPath)) != nil else {
                    approvals[index].state = .failed
                    return
                }
                setCodexMCPKeychain(true)
                guard terminalSettings.codexMCPKeychain == true else { approvals[index].state = .failed; return }
                workspaceSheet = nil
                selectSpace(id: "codex")
                let existing = codex.panes.count
                launchPane(in: codex, overrideArguments: plan.arguments, directory: plan.projectPath)
                approvals[index].state = codex.panes.count > existing ? .approved : .failed
            }
        case .channelCommand(let plan):
            guard allow else { approvals[index].state = .declined; return }
            guard let store = channelStore, !endingManagedChannels else { approvals[index].state = .failed; return }
            approvals[index].state = .running
            let child = ManagedChannelChild()
            let task = Task {
                await executeChannelCommand(plan, store: store, child: child)
                managedChannelJobs.removeValue(forKey: id)
            }
            managedChannelJobs[id] = (child, task)
        case .managedRun(let plan):
            guard allow, let store = channelStore, !endingManagedChannels else {
                deliveries[id] = nil
                automaticEdits.remove(id)
                approvals[index].state = allow ? .failed : .declined
                return
            }
            approvals[index].state = .running
            let child = ManagedChannelChild()
            let consent = plan.agent.budgetPercent.flatMap { limit in
                plan.budget.reason.map { ChannelStore.BudgetConsent(runID: id, agentID: plan.agent.id, percent: limit, reason: $0) }
            }
            let task = Task {
                await executeApprovedRun(plan, consent: consent, store: store, child: child, deadline: managedRunDeadline)
                deliveries[plan.id] = nil
                automaticEdits.remove(plan.id)
                managedChannelJobs.removeValue(forKey: plan.id)
            }
            managedChannelJobs[plan.id] = (child, task)
        case .managedEdit(let proposal):
            guard allow else {
                approvals[index].state = .declined
                recordEditResolution(proposal, as: .declined)
                return
            }
            guard let store = channelStore, agentRoster.profiles.contains(proposal.run.agent) else {
                approvals[index].state = .failed
                approvals[index].statusDetail = "The agent profile changed. Request a new proposal."
                recordEditResolution(proposal, as: .notApplied)
                return
            }
            approvals[index].state = .running
            Task {
                let state: WorkspaceApproval.State
                var detail: String?
                do {
                    try await Task.detached { try proposal.apply(in: store) }.value
                    state = .approved
                    projectFilesRefreshRequest += 1
                } catch ChannelStore.StoreError.pathInUse(let path) {
                    state = .pending
                    detail = "Another run holds \(path). You can approve this diff again after the path is released."
                } catch ManagedEditSet.ApplyError.partial(let paths) {
                    diagnostics.append(category: "Channels", message: "A reviewed multi-file edit was partly written and couldn’t be restored.")
                    detail = ManagedEditSet.ApplyError.partial(paths).localizedDescription
                    state = .unconfirmed
                    projectFilesRefreshRequest += 1
                    recordEditResolution(proposal, as: .notApplied)
                } catch ChannelStore.StoreError.editUnrecorded {
                    diagnostics.append(category: "Channels", message: "A reviewed edit was written but its result couldn’t be recorded.")
                    detail = ChannelStore.StoreError.editUnrecorded.localizedDescription
                    state = .unconfirmed
                    projectFilesRefreshRequest += 1
                } catch {
                    diagnostics.append(category: "Channels", message: "The reviewed edit could not be applied to its assigned worktree.")
                    if error is ManagedEditSnapshot.EditError || error is ChannelStore.StoreError || error is ManagedChannelRun.RunError
                        || error is ManagedEditSet.ApplyError {
                        detail = SafetyGuards.redactSecrets(in: error.localizedDescription)
                    } else {
                        detail = "Foreloop couldn’t write the file in the selected worktree."
                    }
                    state = .failed
                    recordEditResolution(proposal, as: .notApplied)
                }
                if let index = approvals.firstIndex(where: { $0.id == id }) {
                    approvals[index].state = state
                    approvals[index].statusDetail = detail
                }
                channelRunRevision += 1
            }
        }
    }

    /// Best effort: the approval inbox already shows the outcome if the Channel record can't be updated.
    private func recordEditResolution(_ proposal: ManagedChannelEdit, as state: ChannelStore.Run.EditState) {
        guard let store = channelStore else { return }
        Task {
            let saved = await Task.detached { (try? store.resolveEdit(proposal.run.id, in: proposal.run.channel, as: state)) != nil }.value
            if !saved { diagnostics.append(category: "Channels", message: "An edit decision couldn’t be added to the Channel run history.") }
            channelRunRevision += 1
        }
    }

    func cancelWaitingRun(_ id: UUID) {
        guard let index = approvals.firstIndex(where: { $0.id == id && $0.state == .waiting }) else { return }
        approvals[index].state = .declined
        approvals[index].statusDetail = "Cancelled before the provider started."
    }

    var managedChannelQuitCounts: (running: Int, waiting: Int) {
        let waiting = approvals.filter { managedChannelJobs[$0.id] != nil && $0.state == .waiting }.count
        return (managedChannelJobs.count - waiting, waiting)
    }

    /// Signal only local jobs. The quit delegate awaits these tasks so their child exits and SQLite records settle.
    func stopManagedChannelsForQuit() -> [Task<Void, Never>] {
        endingManagedChannels = true
        let jobs = managedChannelJobs
        for (id, job) in jobs {
            cancelWaitingRun(id)
            job.child.stop(forQuit: true)
            job.task.cancel()
        }
        return jobs.values.map(\.task)
    }

    private func runAdmission(_ plan: ManagedChannelRun, consent: ChannelStore.BudgetConsent?, store: ChannelStore) async throws -> ChannelStore.RunLease? {
        while !Task.isCancelled, let approval = approvals.first(where: { $0.id == plan.id }), approval.state != .declined {
            guard agentRoster.profiles.contains(plan.agent),
                  spaces.first(where: { $0.id == plan.agent.platformID })?.resolution.binaryPath == plan.binary else {
                throw ManagedChannelRun.RunError.reviewChanged
            }
            let share = managedBudgetReader(plan.agent)
            let request = try await Task.detached {
                try store.requestRun(plan.id, ticket: plan.ticket, worktree: plan.worktree, in: plan.channel, paths: plan.edit?.paths ?? [],
                                     platform: plan.agent.platformID, budgetPercent: plan.agent.budgetPercent, consent: consent, share: share)
            }.value
            switch request {
            case .acquired(let lease):
                return lease
            case .waiting(let reason):
                guard let index = approvals.firstIndex(where: { $0.id == plan.id && $0.state != .declined }) else { break }
                if approvals[index].state != .waiting || approvals[index].statusDetail != reason {
                    approvals[index].state = .waiting
                    approvals[index].statusDetail = reason
                    channelRunRevision += 1
                }
                try await Task.sleep(for: .milliseconds(750))
            }
        }
        try await Task.detached { try store.cancelWaitingRun(plan.id, in: plan.channel) }.value
        channelRunRevision += 1
        return nil
    }

    private func executeApprovedRun(_ plan: ManagedChannelRun, consent: ChannelStore.BudgetConsent?, store: ChannelStore, child: ManagedChannelChild, deadline: TimeInterval) async {
        do {
            guard let lease = try await runAdmission(plan, consent: consent, store: store) else { return }
            if child.isStoppingForQuit {
                try await Task.detached { try store.interruptRunForQuit(lease, in: plan.channel) }.value
                return
            }
            guard let index = approvals.firstIndex(where: { $0.id == plan.id && $0.state != .declined }),
                  agentRoster.profiles.contains(plan.agent), let project = projects.entry(at: plan.project.path),
                  spaces.first(where: { $0.id == plan.agent.platformID })?.resolution.binaryPath == plan.binary else {
                try await Task.detached { try store.finishRun(lease, in: plan.channel, result: nil) }.value
                throw ManagedChannelRun.RunError.reviewChanged
            }
            approvals[index].state = .running
            approvals[index].statusDetail = nil
            channelRunRevision += 1
            let rules = globalRules
            let budgetReader = managedBudgetReader
            let outcome = try await Task.detached {
                let outcome: ManagedChannelRun.Outcome
                do {
                    try plan.validateReview(project: project, globalRules: rules, store: store)
                    outcome = try plan.execute(in: store, lease: lease, child: child, deadline: deadline, budgetReader: budgetReader)
                } catch {
                    if child.isStoppingForQuit { try store.interruptRunForQuit(lease, in: plan.channel) }
                    else { try store.finishRun(lease, in: plan.channel, result: nil) }
                    throw error
                }
                let edit = plan.edit.map { files in
                    outcome.proposal.map { ChannelStore.Run.Edit(paths: $0.paths, state: .proposed) }
                        ?? ChannelStore.Run.Edit(paths: files.paths, state: .unchanged)
                }
                try store.finishRun(lease, in: plan.channel, result: outcome.result, edit: edit, acknowledging: plan.inbox.map(\.id), markForReview: plan.context != nil)
                return outcome
            }.value
            if let index = approvals.firstIndex(where: { $0.id == plan.id }) {
                approvals[index].state = .approved
                if plan.edit != nil {
                    approvals[index].statusDetail = outcome.proposal == nil ? "No edit was proposed. Nothing changed."
                        : "A proposal is ready for review. Nothing changes until you apply it."
                }
            }
            if channelDeliveryError?.0 == plan.channel.id { channelDeliveryError = nil }
            if outcome.proposal == nil { InterfaceSounds.shared.play(.runDone) }
            if let proposal = outcome.proposal {
                let id = UUID()
                addApproval(WorkspaceApproval(id: id, title: proposal.title, target: proposal.reviewText, action: .managedEdit(proposal)))
                if automaticEdits.contains(plan.id), channelPolicy == .autonomous, !endingManagedChannels,
                   proposal.canApplyAutomatically {
                    if let index = approvals.firstIndex(where: { $0.id == plan.id }) {
                        approvals[index].statusDetail = "Applying your selected edit. Check the edit receipt for the result."
                    }
                    resolveApproval(id, allow: true)
                } else if workspaceSheet == nil || workspaceSheet == .channels { showApprovals() }
            } else if var delivery = deliveries[plan.id] {
                delivery.replies.append("\(plan.agent.name) (\(plan.provider.title))\n\(outcome.result.reply)")
                channelRunRevision += 1
                await startNext(delivery, channel: plan.channel, project: plan.project, store: store)
            }
        } catch {
            InterfaceSounds.shared.play(.warning)
            // Admission can fail after a waiter was persisted, including when its agent changes.
            _ = try? await Task.detached { try store.cancelWaitingRun(plan.id, in: plan.channel) }.value
            if let index = approvals.firstIndex(where: { $0.id == plan.id && $0.state != .declined }) {
                approvals[index].state = .failed
                approvals[index].statusDetail = error is ManagedChannelRun.RunError || error is ManagedEditSnapshot.EditError || error is ChannelStore.StoreError || error is ChannelStore.BudgetError
                    ? SafetyGuards.redactSecrets(in: error.localizedDescription) : "The managed run could not be completed."
            }
            if plan.context != nil, !child.isStoppingForQuit,
               let failed = approvals.first(where: { $0.id == plan.id && $0.state == .failed }) {
                let stop = deliveries[plan.id] == nil ? "" : " Later agents did not start."
                channelDeliveryError = (plan.channel.id, plan.agent.name + " · " + (failed.statusDetail ?? "No reply.") + stop)
            }
            if case ChannelStore.BudgetError.newDecision(let latest) = error,
               let previous = approvals.first(where: { $0.id == plan.id && $0.state == .failed }), agentRoster.profiles.contains(plan.agent) {
                let updated = plan.reviewingBudget(latest)
                deliveries[updated.id] = deliveries.removeValue(forKey: plan.id)
                addApproval(WorkspaceApproval(id: updated.id, title: previous.title, target: updated.reviewText, action: .managedRun(updated)))
                if workspaceSheet == nil || workspaceSheet == .channels { showApprovals() }
            }
            diagnostics.append(category: "Channels", message: "A managed Channel run couldn’t be started or saved.")
        }
        channelRunRevision += 1
    }

    private func addApproval(_ approval: WorkspaceApproval) {
        if approvals.count >= 60, let oldest = approvals.lastIndex(where: { $0.state != .pending && $0.state != .running && $0.state != .waiting }) {
            approvals.remove(at: oldest)
        }
        approvals.insert(approval, at: 0)
        InterfaceSounds.shared.play(.runRequest)
    }

    /// A paste that needs approval is never dropped (#75): it waits behind any paste or question already on screen and
    /// is asked about in turn. It is listed in Approvals from the start, where it can also be answered.
    private func presentPasteApproval(_ prompt: PendingPastePrompt) {
        addApproval(WorkspaceApproval(id: prompt.id, title: prompt.approvalTitle, target: prompt.spaceName, action: .paste))
        pasteApprovals.add(prompt)
        askNextPaste()
    }

    /// Asks about the oldest waiting paste once no question is on screen. A paste whose terminal has closed is marked
    /// failed instead of asked about.
    private func askNextPaste() {
        while confirmation == nil, let prompt = pasteApprovals.advance() {
            guard prompt.isLive() else {
                _ = pasteApprovals.remove(prompt.id)
                if let index = approvals.firstIndex(where: { $0.id == prompt.id }) { approvals[index].state = .failed }
                prompt.respond(false)
                continue
            }
            // Its question is drawn over the Quick Terminal, so that panel has to be showing.
            if prompt.quick, let panel = quickPanel, !panel.isVisible { panel.show() }
            ask(WorkspaceConfirmation(id: prompt.id, title: "Confirm Paste", message: prompt.message, confirmTitle: "Paste",
                                      quick: prompt.quick, canRememberPaste: prompt.remember != nil,
                                      confirm: { [weak self] in self?.respondToPaste(prompt, allow: true) },
                                      cancel: { [weak self] in self?.respondToPaste(prompt, allow: false) }))
        }
    }

    func showAgents() {
        showWorkspacePage(.agents)
    }

    func showWorkspacePage(_ page: WorkspaceSheet) {
        guard page.isPage, confirmation == nil, workspaceSheet == nil || workspaceSheet?.isPage == true else { return }
        if page == .channels || page == .projectWork {
            inspectedProject = projects.entry(at: activeProjectPath)
        }
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        workspaceSheet = page
    }

    func saveAgent(_ profile: AgentProfile) throws -> AgentProfile? {
        var next = agentRoster
        let saved = try next.save(profile)
        return saveAgentRoster(next) ? saved : nil
    }

    func duplicateAgent(_ id: UUID) throws -> AgentProfile? {
        var next = agentRoster
        guard let copy = try next.duplicate(id) else { return nil }
        return saveAgentRoster(next) ? copy : nil
    }

    func setAgentArchived(_ id: UUID, archived: Bool) {
        var next = agentRoster
        next.archive(id, archived: archived)
        _ = saveAgentRoster(next)
    }

    private var damagedAgents: String? {
        guard !agentRoster.damaged.isEmpty else { return nil }
        return InterfaceLanguage.format("Couldn’t read %@. Its entry is kept as it was in Agents.json.",
                                        ListFormatter.localizedString(byJoining: agentRoster.damaged.map(\.name)))
    }

    private func saveAgentRoster(_ next: AgentRoster) -> Bool {
        guard canWriteAgentRoster, let file = agentRosterURL else { return false }
        do {
            try next.write(to: file)
            agentRoster = next
            agentError = damagedAgents
            return true
        } catch {
            agentError = "Couldn’t save the agent roster."
            return false
        }
    }

    func diagnosticReport() -> String {
        refreshMemoryUsage()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development"
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        let spaceSummary = spaces.map { ($0.definition.name, $0.resolution.isInstalled, $0.panes.count) }
        return diagnostics.report(version: version, systemVersion: system, layout: workspaceLayout.name, mode: workspaceMode.name,
                                  memory: memoryMegabytes, spaces: spaceSummary)
    }

    // Remember only status transitions. No account identifiers or login output enter the audio path.
    private var signedOutPlatforms: Set<String> = []

    func observeSignIns(_ scan: [PlatformAccount]) {
        for account in scan {
            if account.id == "claude" {
                claudePlanChecked = .now
                claudePlan = account.plan
            }
            if account.status == .signedOut { commandUsage[account.id] = nil; usageLastRead[account.id] = nil }
            if account.status == .signedOut { signedOutPlatforms.insert(account.id) }
            if account.status == .signedIn && signedOutPlatforms.remove(account.id) != nil {
                InterfaceSounds.shared.play(.login)
            }
        }
    }

    func openPlatformAccount(_ account: PlatformAccount, signIn: Bool) {
        guard let runtime = spaces.first(where: { $0.id == account.id && $0.resolution.isInstalled }) else { return }
        workspaceSheet = nil
        selectSpace(id: runtime.id)
        if signIn, let arguments = account.loginArguments {
            launchPane(in: runtime, overrideArguments: arguments, directory: launchDirectory(for: runtime))
        } else {
            startActiveSpace()
        }
    }

    func showNewProject() {
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        workspaceSheet = .newProject
    }

    func showGlobalRules() {
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        workspaceSheet = .globalRules
    }

    @discardableResult
    func saveGlobalRules(_ text: String?) -> Bool {
        let sanitized = text.map { SafetyGuards.redactSecrets(in: $0) }
        guard sanitized.map({ $0.utf8.count <= 32_768 && !$0.contains("\0") }) != false else {
            settingsError = "Keep global rules under 32 KB and use plain text."
            return false
        }
        var settings = terminalSettings
        settings.globalRulesOverride = sanitized
        return saveTerminalSettings(settings)
    }

    @discardableResult
    func addCustomSpace(_ draft: CustomSpace) throws -> CustomSpace? {
        let space = try draft.validated()
        var settings = terminalSettings
        let customs = settings.customSpaces ?? []
        guard !customs.contains(where: { $0.id == space.id }) else { return nil }
        guard !spaces.contains(where: { $0.definition.name.caseInsensitiveCompare(space.name) == .orderedSame }) else {
            settingsError = "Choose a different Space name."
            return nil
        }
        settings.customSpaces = customs + [space]
        guard saveTerminalSettings(settings) else { return nil }
        updateCustomSpaces()
        selectSpace(id: space.spaceID)
        return space
    }

    private func updateCustomSpaces() {
        let existing = spaces.filter { $0.id.hasPrefix("custom-") }
        var next = spaces.filter { !$0.id.hasPrefix("custom-") }
        for custom in terminalSettings.customSpaces ?? [] {
            let definition = custom.definition(slot: next.count + 1)
            let resolution = custom.resolution
            if let previous = existing.first(where: { $0.id == custom.spaceID }),
               previous.terminalState != nil || (previous.definition == definition && previous.resolution == resolution) {
                next.append(previous)
            } else {
                next.append(SpaceRuntime(definition: definition, resolution: resolution))
            }
        }
        next += existing.filter { previous in
            previous.terminalState != nil && !next.contains { $0.id == previous.id }
        }
        spaces = next
        if !loadingWorkspace { observeWorkspaceChanges() }
        if !spaces.contains(where: { $0.id == activeSpaceID }) { selectSpace(id: "shell") }
    }

    func setCopyOnSelect(_ enabled: Bool) {
        guard terminalSettings.copyOnSelect != enabled else { return }
        var updated = terminalSettings
        updated.copyOnSelect = enabled
        _ = saveTerminalSettings(updated)
    }

    func setQuoteOnSelect(_ enabled: Bool) {
        guard terminalSettings.showsQuoteOnSelect != enabled else { return }
        var updated = terminalSettings
        updated.quoteOnSelect = enabled
        _ = saveTerminalSettings(updated)
    }

    func setLongCommandNotifications(_ enabled: Bool) async {
        guard !requestingNotifications, enabled != (terminalSettings.notifyOnLongCommands == true) else { return }
        if enabled, !(await authorizeNotifications()) { return }
        var settings = terminalSettings
        settings.notifyOnLongCommands = enabled
        _ = saveTerminalSettings(settings)
    }

    func setAgentNotices(_ enabled: Bool) async {
        guard !requestingNotifications, enabled != (terminalSettings.notifyOnAgentAttention == true) else { return }
        if enabled, !(await authorizeNotifications()) { return }
        guard !enabled || useSpaceAttention else { return }
        var settings = terminalSettings
        settings.notifyOnAgentAttention = enabled ? true : nil
        if saveTerminalSettings(settings) { noticeGates.removeAll() }
    }

    func setClaudeTurnNotifications(_ enabled: Bool) async {
        guard !requestingNotifications, enabled != (terminalSettings.notifyOnClaudeTurns == true) else { return }
        if enabled, !(await authorizeNotifications()) { return }
        var settings = terminalSettings
        settings.notifyOnClaudeTurns = enabled
        _ = saveTerminalSettings(settings)
    }

    private func authorizeNotifications() async -> Bool {
        requestingNotifications = true
        let authorized = await requestCommandNotificationAccess()
        requestingNotifications = false
        if !authorized { settingsError = "Allow Foreloop notifications in macOS System Settings." }
        return authorized
    }

    func setLongCommandSeconds(_ seconds: Int) {
        guard (5...120).contains(seconds) else { return }
        var settings = terminalSettings
        settings.longCommandSeconds = seconds
        _ = saveTerminalSettings(settings)
    }

    func setRestoreShellWorkspace(_ enabled: Bool) {
        var settings = terminalSettings
        settings.restoreShellWorkspace = enabled
        if !enabled { settings.retainShellOutput = nil }
        if saveTerminalSettings(settings) {
            if enabled { saveWorkspaceSnapshot() }
            else { stopWorkspaceRecovery() }
            refreshAgentCheckpoint()
        }
    }

    private func stopWorkspaceRecovery() {
        snapshotWrite?.cancel()
        snapshotWrite = nil
        clearRecoveredOutput()
        deferredShell = nil
        pendingQuitRecovery = nil
        if let quitRecoveryURL {
            do {
                try QuitRecovery.clear(at: quitRecoveryURL)
                savedRecovery = nil
                recoveryWriteBlocked = false
            } catch { recordQuitRecoveryWriteError() }
        }
        if let shellWorkspaceURL {
            do { try RecoveryFile.clear(shellWorkspaceURL) }
            catch { settingsError = "Couldn’t clear the saved workspace." }
        }
    }

    func setRetainShellOutput(_ enabled: Bool) {
        guard !enabled || (terminalSettings.restoresWorkspace && terminalSettings.captureCommandOutput == true) else { return }
        var settings = terminalSettings
        settings.retainShellOutput = enabled ? true : nil
        if saveTerminalSettings(settings), !enabled { clearRecoveredOutput() }
    }

    private func clearRecoveredOutput() {
        previousShellOutput = [:]
        recoveryOutput = ShellRecoveryOutput()
        guard let file = recoveryOutputURL else { return }
        do { try RecoveryFile.clear(file) }
        catch { settingsError = "Couldn’t clear saved Shell output." }
    }

    private func loadRecoveredOutput() {
        guard terminalSettings.retainsShellOutput else { clearRecoveredOutput(); return }
        guard let file = recoveryOutputURL, let shell = spaces.first(where: { $0.id == "shell" }),
              let snapshot = shellWorkspaceURL.flatMap(ShellWorkspaceSnapshot.read) else { return }
        let ids = Set(snapshot.panes.compactMap { saved in
            shell.panes.first { $0.id == saved.id && $0.directory == saved.directory }?.id
        })
        do {
            recoveryOutput = try ShellRecoveryOutput.read(from: file, panes: ids)
            previousShellOutput = recoveryOutput.text
        } catch { settingsError = "Couldn’t read saved Shell output." }
    }

    func setQuotaWarning(_ percent: Int?) {
        guard percent.map({ (5...100).contains($0) }) != false else { return }
        var settings = terminalSettings
        settings.usageWarningPercent = percent
        _ = saveTerminalSettings(settings)
    }

    func setConfirmQuitWithSessions(_ enabled: Bool) {
        var settings = terminalSettings
        settings.confirmQuitWithSessions = enabled
        _ = saveTerminalSettings(settings)
    }

    func saveWorkspaceSnapshot() {
        snapshotWrite?.cancel()
        snapshotWrite = nil
        guard terminalSettings.restoresWorkspace, let file = shellWorkspaceURL,
              let shell = spaces.first(where: { $0.id == "shell" }) else { return }
        do {
            try ShellWorkspaceSnapshot(runtime: shell, spaceID: activeSpaceID).including(deferredShell).write(to: file)
            if terminalSettings.retainsShellOutput, let outputFile = recoveryOutputURL {
                recoveryOutput.restrict(to: Set(shell.panes.map(\.id)))
                try recoveryOutput.save(to: outputFile)
            }
        }
        catch { settingsError = "Couldn’t save the Shell workspace." }
    }

    private func observeWorkspaceChanges() {
        for space in spaces {
            space.onWorkspaceChange = { [weak self] in self?.queueWorkspaceSnapshot() }
        }
    }

    private func queueWorkspaceSnapshot() {
        guard !loadingWorkspace, terminalSettings.restoresWorkspace else { return }
        snapshotWrite?.cancel()
        snapshotWrite = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(450)) }
            catch { return }
            self?.saveWorkspaceSnapshot()
            self?.refreshAgentCheckpoint()
        }
    }

    private func restoreSavedShellWorkspace() -> Bool {
        guard terminalSettings.restoresWorkspace, let file = shellWorkspaceURL,
              let saved = ShellWorkspaceSnapshot.read(from: file),
              let shell = spaces.first(where: { $0.id == "shell" }), shell.resolution.isInstalled else { return false }
        var folders: [UUID: URL] = [:]
        for pane in saved.panes {
            folders[pane.id] = ProjectRegistry.existingFolder(URL(fileURLWithPath: pane.directory))
        }
        let deferred = saved.layout.deferredPanes(available: Set(folders.keys))
        deferredShell = saved.keeping(deferred)
        if deferredShell != nil {
            settingsError = "Some Shell folders are unavailable. Foreloop will try those tabs again at next launch."
        }
        for pane in saved.panes where !deferred.contains(pane.id) {
            guard let folder = folders[pane.id] else { continue }
            launchPane(in: shell, directory: folder.path, restoredID: pane.id)
        }
        guard let active = saved.keeping(Set(shell.panes.map(\.id))) else { return false }
        shell.restoreTabs(active)
        restoredShellPaneCount = shell.panes.count
        if isInBar(saved.spaceID) {
            selectSpace(id: saved.spaceID)
        } else {
            selectSpace(id: "shell")
        }
        return true
    }

    private func notifyIfLong(_ command: CommandCompletion) {
        if let code = command.exitCode {
            if code != 0 { InterfaceSounds.shared.play(.warning) }
            else if command.seconds >= 2 { InterfaceSounds.shared.play(.terminalDone) }
        }
        guard terminalSettings.notifyOnLongCommands == true, command.seconds >= longCommandSeconds else { return }
        deliverCommandNotification(command)
    }

    func installAppearanceObserver() {
        guard appearanceObservation == nil else { return }
        appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor in self?.updateAppearanceFromSystem() }
        }
    }

    func removeAppearanceObserver() {
        appearanceObservation?.invalidate()
        appearanceObservation = nil
    }

    func setFollowSystemAppearance(_ enabled: Bool) {
        var next = terminalSettings
        next.followSystemAppearance = enabled
        if saveTerminalSettings(next), enabled { updateAppearanceFromSystem() }
    }

    private func updateAppearanceFromSystem() {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        applySystemAppearance(isDark: dark)
    }

    func applySystemAppearance(isDark: Bool) {
        guard terminalSettings.followSystemAppearance == true, look.preset.isDark != isDark else { return }
        var next = terminalSettings
        if look.preset.isDark { next.darkLook = look } else { next.lightLook = look }
        guard saveTerminalSettings(next) else { return }
        let preset: LookPreset = isDark ? .midnightGlass : .paperStudio
        let variant = isDark ? next.darkLook : next.lightLook
        look = inheritingWorkspaceOptions(in: variant ?? WorkspaceLook(preset))
    }

    func rerunCommandCard(_ card: CommandOutputCard) {
        guard let shell = spaces.first(where: { $0.id == "shell" }),
              ProjectRegistry.existingFolder(URL(fileURLWithPath: card.directory)) != nil else { return }
        ask(WorkspaceConfirmation(title: "Run this command again?",
                                  message: InterfaceLanguage.format("A new Shell pane will run this command in %@.", card.directory) + "\n\n" + card.command,
                                  confirmTitle: "Run Command", confirm: { [weak self, weak shell] in
            guard let self, let shell else { return }
            self.workspaceSheet = nil
            self.selectSpace(id: shell.id)
            self.launchPane(in: shell, directory: card.directory, commandOverride: "/bin/zsh -ilc " + Self.shellQuoted(card.command))
        }))
    }

    func setCommandOutputCapture(_ enabled: Bool) {
        var next = terminalSettings
        next.captureCommandOutput = enabled
        if !enabled { next.retainShellOutput = nil }
        guard saveTerminalSettings(next), !enabled else { return }
        clearRecoveredOutput()
        for capture in commandOutputCaptures.values { capture.disable() }
        commandCards.removeAll()
    }

    func commandCardTarget(in space: SpaceRuntime) -> CommandCardTarget? {
        guard spaces.contains(where: { $0 === space }), let tab = space.activeTab, let pane = space.activePane,
              pane.runsAgent, pane.state.surface != nil, let tabIndex = space.tabs.firstIndex(where: { $0.id == tab.id }),
              let paneIndex = tab.layout.paneIDs.firstIndex(of: pane.id), let pid = quitProcessTracker.pid(for: pane.id),
              quitProcessTracker.isLive(pid, paneID: pane.id) else { return nil }
        let label = space.definition.name + " · Tab " + String(tabIndex + 1) + " · Pane " + String(paneIndex + 1)
        return CommandCardTarget(spaceID: space.id, tabID: tab.id, id: pane.id, processID: pid,
                                 directory: pane.state.workingDirectory ?? pane.directory, label: label)
    }

    private func commandCardSpace(for target: CommandCardTarget) -> SpaceRuntime? {
        guard let space = spaces.first(where: { $0.id == target.spaceID }), commandCardTarget(in: space) == target else { return nil }
        return space
    }

    func reviewCommandCard(_ card: CommandOutputCard, for target: CommandCardTarget) {
        commandCardReview = CommandCardDelivery(card: card, target: target)
        workspaceSheet = .commandCardDelivery
    }

    @discardableResult
    func approveCommandCard() -> Bool {
        guard workspaceSheet == .commandCardDelivery, var delivery = commandCardReview, !delivery.staged, let space = commandCardSpace(for: delivery.target) else { return false }
        delivery.staged = true
        var queue = commandCardDrafts[delivery.target.id] ?? []
        if !queue.contains(where: { $0.card.id == delivery.card.id }) { queue.append(delivery) }
        commandCardDrafts[delivery.target.id] = queue
        commandCardReview = nil
        workspaceSheet = nil
        selectSpace(id: space.id)
        return true
    }

    var activeCommandCardDraft: CommandCardDelivery? {
        guard let pane = activeSpace.activePane else { return nil }
        return commandCardDrafts[pane.id]?.first
    }

    func showStagedCommandCard() {
        guard let draft = activeCommandCardDraft else { return }
        commandCardReview = draft
        workspaceSheet = .commandCardDelivery
    }

    func closeCommandCardReview() {
        let staged = commandCardReview?.staged == true
        commandCardReview = nil
        workspaceSheet = staged ? nil : .commandActivity
    }

    @discardableResult
    func copyCommandCardDraft(to board: NSPasteboard = .general) -> Bool {
        guard let draft = activeCommandCardDraft else { return false }
        board.clearContents()
        return board.setString(draft.card.text, forType: .string)
    }

    func dismissCommandCardDraft() {
        guard let pane = activeSpace.activePane, var queue = commandCardDrafts[pane.id], !queue.isEmpty else { return }
        queue.removeFirst()
        commandCardDrafts[pane.id] = queue.isEmpty ? nil : queue
    }

    func setShellHistoryRecording(_ enabled: Bool) {
        var updated = terminalSettings
        updated.recordShellHistory = enabled
        _ = saveTerminalSettings(updated)
    }

    func openHistory() {
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        workspaceSheet = .history
    }

    func openWorkspaceSearch() {
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        workspaceSheet = .search
    }

    func openUsageHistory() {
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        workspaceSheet = .usageHistory
    }

    private func archiveUsage(_ sample: UsageSample, platform: String) {
        guard let store = channelStore else { return }
        Task {
            do {
                try await Task.detached(priority: .utility) { try store.recordAccountUsage(sample, platform: platform) }.value
                if workspaceSheet == .usageHistory { channelRunRevision += 1 }
            } catch { diagnostics.append(category: "Usage", message: "Couldn’t save the account reading to daily usage history.") }
        }
    }

    func openCommandActivity() {
        guard activeSpace.terminalState?.surface != nil else { return }
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        workspaceSheet = .commandActivity
    }

    @discardableResult
    func jumpToShellPrompt(_ offset: Int16) -> Bool {
        guard let terminal = activeSpace.terminalState, let surface = terminal.surface else { return false }
        return surface.jumpToPrompt(by: offset)
    }

    /// What the palette opens at: everything from the keyboard, the commands from Tools.
    private(set) var paletteKind: PaletteItem.Kind?

    func openTools() { openCommandPalette(at: .command) }

    func openCommandPalette() { openCommandPalette(at: nil) }

    private func openCommandPalette(at kind: PaletteItem.Kind?) {
        paletteKind = kind
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        workspaceSheet = .commandPalette
    }

    func openSkillLibrary() {
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        workspaceSheet = .skillLibrary
    }

    func insertHistoryCommand(_ command: String) {
        guard activeSpaceID == "shell", activeSpace.terminalState != nil else { return }
        historyInsertion = command
        workspaceSheet = nil
    }

    func restoreAfterSheet() {
        // A confirmation closed some other way runs nothing.
        if pendingInstall != nil, workspaceSheet != .installCLI { pendingInstall = nil }
        let command = historyInsertion
        historyInsertion = nil
        guard let terminal = activeSpace.terminalState else { return }
        // A palette command may switch tabs between SwiftUI dismissing the sheet and
        // AppKit removing its field editor. Resolve the selected terminal after both.
        let window = terminal.attachedPlatformView?.window
        ModalRegistry.afterClosing(in: window) { [weak self, weak window] in
            guard let self, let selected = self.activeSpace.terminalState,
                  self.canChangeSpacePair, self.find == nil, self.pendingPastePrompt == nil else { return }
            if let window, let target = selected.attachedPlatformView?.window, target !== window { return }
            if self.terminalIsFree { selected.requestFocus() }
            else { self.defocusTerminal() }
        }
        guard activeSpaceID == "shell", let command else { return }
        if SafetyGuards.requiresPrivilegePasteApproval(command) {
            queuePrivilegedPaste(command, in: activeSpace, terminal: terminal)
        } else {
            terminal.pasteWithProtection(text: command)
        }
    }

    func clearHistoryRelay() {
        historyRelay?.remove()
        historyRelay = nil
    }

    private func historyEnvironment(directory: String, profile: ShellProfile?, paneID: UUID) -> [String: String] {
        let inherited = ProcessInfo.processInfo.environment
        let shell = profile?.shell ?? inherited["SHELL"] ?? "/bin/zsh"
        guard URL(fileURLWithPath: shell).lastPathComponent == "zsh",
              terminalSettings.recordShellHistory == true || terminalSettings.captureCommandOutput == true,
              let script = Bundle.module.url(forResource: "ShellHistory", withExtension: nil) else { return [:] }
        var values = ["ZDOTDIR": script.path]
        values["FORELOOP_USER_ZDOTDIR"] = profile?.environment["ZDOTDIR"] ?? inherited["ZDOTDIR"]
        if terminalSettings.captureCommandOutput == true {
            do {
                let capture = try CommandOutputCapture { [weak self] cards in
                    Task { @MainActor in
                        guard let self, self.terminalSettings.captureCommandOutput == true,
                              self.commandOutputCaptures[paneID]?.enabled == true else { return }
                        self.commandCards[paneID] = Array(((self.commandCards[paneID] ?? []) + cards).suffix(24))
                        if self.terminalSettings.retainsShellOutput,
                           self.spaces.first(where: { $0.id == "shell" })?.panes.contains(where: { $0.id == paneID }) == true {
                            self.recoveryOutput.append(cards, to: paneID)
                            self.queueWorkspaceSnapshot()
                        }
                    }
                }
                commandOutputCaptures[paneID] = capture
                values["FORELOOP_CARD_NONCE"] = capture.nonce
            } catch { settingsError = "Couldn’t start output cards for this shell." }
        }
        if terminalSettings.recordShellHistory == true, let receiver = Bundle.main.executableURL,
           let destination = shellHistoryURL, let terminalSettingsURL {
            do {
                let relay = historyRelay ?? ShellHistoryRelay(id: UUID())
                if historyRelay == nil {
                    try relay.prepare(destination: destination, settings: terminalSettingsURL)
                    historyRelay = relay
                }
                let components = URL(fileURLWithPath: directory).pathComponents
                let project = projects.entries.filter { components.starts(with: URL(fileURLWithPath: $0.path).pathComponents) }
                    .max { $0.path.count < $1.path.count }
                values["FORELOOP_HISTORY_RECEIVER"] = receiver.path
                values["FORELOOP_HISTORY_SESSION"] = relay.id.uuidString
                values["FORELOOP_HISTORY_PROJECT"] = project?.path ?? directory
            } catch { settingsError = "Couldn’t start Shell history recording." }
        }
        return values
    }

    @discardableResult
    func saveShellProfile(_ profile: ShellProfile) throws -> Bool {
        var updated = terminalSettings
        try updated.saveProfile(profile)
        return saveTerminalSettings(updated)
    }

    var sessionSummaryMode: SessionSummaryMode { terminalSettings.sessionSummaryMode ?? .ask }

    @discardableResult
    func setSessionSummaryMode(_ mode: SessionSummaryMode) -> Bool {
        var next = terminalSettings
        next.sessionSummaryMode = mode
        return saveTerminalSettings(next)
    }

    func setTaskTracking(_ value: Bool) {
        var settings = terminalSettings
        settings.trackProjectTasks = value
        if saveTerminalSettings(settings), !value { projectWork.stopTracking() }
    }

    /// Nil while automatic checkpoints are off.
    private var checkpointSettings: URL? { terminalSettings.keepsCheckpoints ? terminalSettingsURL : nil }

    func setAutomaticCheckpoints(_ value: Bool) {
        var settings = terminalSettings
        settings.automaticCheckpoints = value
        if saveTerminalSettings(settings), !value { projectWork.stopSnapshots() }
    }

    private func saveTerminalSettings(_ settings: TerminalSettings) -> Bool {
        do {
            if let terminalSettingsURL {
                if FileManager.default.fileExists(atPath: terminalSettingsURL.path) {
                    _ = try TerminalSettings.read(from: terminalSettingsURL)
                }
                try settings.write(to: terminalSettingsURL)
            }
            terminalSettings = settings
            settingsError = nil
            return true
        } catch {
            settingsError = "Couldn’t save Terminal settings."
            return false
        }
    }

    func splitPane(_ direction: TerminalSplit) {
        let runtime = activeSpace
        guard let size = runtime.terminalState?.attachedPlatformView?.bounds.size else { return }
        guard direction == .right ? size.width >= 280 : size.height >= 190 else {
            InterfaceSounds.shared.play(.warning)
            return
        }
        launchPane(in: runtime, directory: launchDirectory(for: runtime), split: direction)
    }

    func selectTab(_ id: UUID) {
        dismissTabPreview()
        guard activeSpace.activeTabID != id else { return }
        closeFind(restoreFocus: false)
        activeSpace.selectTab(id)
        if !loadingWorkspace && activeSpace.activeTabID == id { InterfaceSounds.shared.play(.tab) }
        followSelectedProject()
        objectWillChange.send()
        syncSurfaceVisibility()
    }

    func focusPane(_ id: UUID) {
        closeFind(restoreFocus: false)
        activeSpace.selectPane(id)
        followSelectedProject()
        objectWillChange.send()
        // A queued responder callback for the old pane must not undo the new selection.
        syncSurfaceVisibility(focusMounted: true)
    }

    func closeActivePane() {
        guard let pane = activeSpace.activePane else { return }
        confirmClose(in: activeSpace, ids: [pane.id], title: "Close terminal pane?")
    }

    func closeTab(_ id: UUID) {
        guard let tab = activeSpace.tabs.first(where: { $0.id == id }) else { return }
        confirmClose(in: activeSpace, ids: Set(tab.layout.paneIDs), title: "Close terminal tab?")
    }

    private var checkingClose = false

    private func confirmClose(in runtime: SpaceRuntime, ids: Set<UUID>, title: String) {
        guard workspaceSheet == nil, confirmation == nil, !checkingClose else { return }
        let panes = runtime.panes.filter { ids.contains($0.id) }
        let close = { [weak self, weak runtime] in
            guard let self, let runtime else { return }
            self.reviewSessionClose(runtime.panes.filter { ids.contains($0.id) }, in: runtime) { self.removePanes(ids, in: runtime) }
        }
        let census = QuitProcessCensus()
        let work = runningWork(in: panes, of: runtime, census: census)
        let busy = census.busyShells(excluding: [])
        let unsettled = busy.filter { $0.value.shellOnly }.keys
        if !work.isEmpty, !unsettled.isEmpty,
           panes.allSatisfy({ !$0.runsAgent && quitProcessTracker.pid(for: $0.id) == nil }) {
            // A prompt mark can precede the end of shell initialization, and a
            // fork can precede exec. Recheck without blocking keyboard events.
            let selected = runtime.activePane?.id
            checkingClose = true
            Task {
                defer { checkingClose = false }
                var check = ShellCloseCheck(census.closeSample)
                // Check for at most ten samples. A resolved foreground command
                // can be named immediately. Timeout always retains the warning.
                var warning = work
                for _ in 0..<10 {
                    do { try await Task.sleep(for: .milliseconds(40)) } catch { return }
                    guard activeSpace === runtime, runtime.activePane?.id == selected,
                          workspaceSheet == nil, confirmation == nil,
                          ids.isSubset(of: Set(runtime.panes.map(\.id))) else { return }
                    let latest = QuitProcessCensus()
                    let refreshed = runningWork(in: panes, of: runtime, census: latest)
                    if !refreshed.isEmpty { warning = refreshed }
                    let idle = refreshed.isEmpty && panes.allSatisfy { $0.atPrompt }
                    if check.settled(latest.closeSample, targetIdle: idle) { close(); return }
                    let jobs = latest.busyShells(excluding: [])
                    if !refreshed.isEmpty && unsettled.contains(where: { jobs[$0]?.shellOnly == false }) {
                        break
                    }
                }
                askToClose(title, work: warning, close: close)
            }
            return
        }
        // The summary question can also keep the session, so it is the only one an agent needs.
        let asked = sessionSummaryMode == .ask ? Set(summaryOffers(panes, in: runtime).map(\.pane)) : []
        guard work.contains(where: { !asked.contains($0.pane) }) else { return close() }
        askToClose(title, work: work, close: close)
    }

    private func askToClose(_ title: String, work: [(pane: UUID, name: String)], close: @escaping () -> Void) {
        let names = ListFormatter.localizedString(byJoining: work.map(\.name))
        ask(WorkspaceConfirmation(title: title, message: InterfaceLanguage.format("Closing will end %@.", names), confirmTitle: "Close",
                                  confirm: close))
    }

    /// What closing these panes would end, by name. This is the rule quitting uses: a program that has ended does not
    /// count, and neither does a Shell with nothing running under it.
    func runningWork(in panes: [TerminalPane], of runtime: SpaceRuntime,
                     census: QuitProcessCensus = QuitProcessCensus()) -> [(pane: UUID, name: String)] {
        let open = (spaces.flatMap(\.panes) + [quickPane].compactMap { $0 }).filter { $0.state.surface != nil }
        let busy = census.busyShells(excluding: Set(open.compactMap { quitProcessTracker.pid(for: $0.id) }))
        let notAtPrompt = open.filter { !$0.runsAgent && quitProcessTracker.pid(for: $0.id) == nil && !$0.atPrompt }
        // The census cannot tell which pane a terminal is, so a Shell at its prompt counts when any could have a job behind
        // it, or when more programs are in front than Shells are away from their prompt.
        let inFront = busy.values.count { $0.inFront }
        let behindAPrompt = inFront < busy.count || inFront > notAtPrompt.count - census.idleWithoutPromptMarks
        func quoted(_ command: String) -> String {
            (Locale.current.quotationBeginDelimiter ?? "“") + command + (Locale.current.quotationEndDelimiter ?? "”")
        }
        return panes.filter { $0.state.surface != nil && runtime.ended[$0.id] == nil }.compactMap { pane in
            if pane.runsAgent { return (pane.id, runtime.definition.name) }
            if let pid = quitProcessTracker.pid(for: pane.id) {
                return quitProcessTracker.isLive(pid, paneID: pane.id) ? (pane.id, census.command(under: pid).map(quoted) ?? runtime.definition.name) : nil
            }
            guard !busy.isEmpty, !pane.atPrompt || behindAPrompt else { return nil }
            let title = pane.state.title.trimmingCharacters(in: .whitespaces)
            let name = busy.count == 1 && notAtPrompt.count <= 1 ? busy.first?.value.command : title.isEmpty ? nil : title
            return (pane.id, name.map(quoted) ?? InterfaceLanguage.text("a Shell command"))
        }
    }

    private func launchDirectory(for runtime: SpaceRuntime) -> String {
        if let path = runtime.reportedDirectory ?? runtime.sessionDirectory,
           let folder = ProjectRegistry.existingFolder(URL(fileURLWithPath: path)) { return folder.path }
        return activeProjectPath
    }

    func launchPane(in runtime: SpaceRuntime, overrideArguments: [String]? = nil,
                            directory: String, split: TerminalSplit? = nil, profile: ShellProfile? = nil, restoredID: UUID? = nil,
                            commandOverride: String? = nil, extraArguments: [String] = []) {
        // An approved command (an install, for example) can run in a Space whose CLI isn't installed yet.
        guard let binaryPath = runtime.resolution.binaryPath ?? commandOverride.map({ _ in "" }),
              let workingFolder = ProjectRegistry.existingFolder(URL(fileURLWithPath: directory)) else { return }
        let directory = workingFolder.path
        if runtime.id == activeSpaceID { closeFind(restoreFocus: false) }

        let state = TerminalViewState(controller: controller)
        let pane = TerminalPane(id: restoredID ?? UUID(), state: state, directory: directory, runsAgent: runtime.id != "shell" && commandOverride == nil)
        let paneID = pane.id
        let interactiveShell = runtime.id == "shell" && commandOverride == nil
        let attention = prepareAttention(for: pane, in: runtime)
        let history = interactiveShell ? historyEnvironment(directory: directory, profile: profile, paneID: paneID) : [:]
        let commandString: String?
        if let profile {
            let executable = Self.shellQuoted(profile.shell)
            if profile.startupCommand.isEmpty {
                commandString = "\(executable) -l"
            } else {
                let bootstrap = ["ZDOTDIR", "FORELOOP_CARD_NONCE"].compactMap { key in
                    history[key].map { Self.shellQuoted(key + "=" + $0) }
                }.joined(separator: " ")
                let prefix = bootstrap.isEmpty ? "" : "env " + bootstrap + " "
                let script = "\(profile.startupCommand)\nexec \(prefix)\(executable) -l"
                commandString = "\(executable) -ilc \(Self.shellQuoted(script))"
            }
        } else if runtime.definition.id == "shell" || commandOverride != nil {
            commandString = nil
        } else {
            let escapedBinary = Self.shellQuoted(binaryPath)
            let configured: [String]
            if let overrideArguments {
                configured = overrideArguments
            } else {
                let options: [String] = switch runtime.id {
                case "codex": codexMCPArguments + codexAttentionArguments
                case "claude": claudeArguments(for: pane, in: directory)
                case "antigravity": antigravityArguments(for: pane)
                default: []
                }
                configured = options + runtime.definition.launchArguments
            }
            let args = (configured + extraArguments).map(Self.shellQuoted)
            let invocation = ([escapedBinary] + args).joined(separator: " ")
            commandString = quitProcessTracker.command(for: pane.id, invocation: invocation)
        }
        if !interactiveShell, profile == nil {
            let ssh = commandOverride?.hasPrefix(Self.shellQuoted("/usr/bin/ssh")) == true
            quitProcessTracker.watch(pane.id) { [weak self, weak runtime] status in
                guard let self, let runtime else { return }
                // What it said last can still be waiting.
                self.refreshAttention()
                let outcome = PaneOutcome(status: status, ssh: ssh)
                // A conversation that is gone is not a crash. Control-C is the person's own stop.
                let gone = status != 130 && self.conversations[paneID]?.failedToReopen() == true
                runtime.end(paneID, gone ? .finished : outcome)
                if gone { self.offerFreshStart(in: paneID, of: runtime) }
                self.attentionWorking.remove(paneID)
                self.refreshAgentFace()
            }
        }

        let capturedCommand: String?
        if let capture = commandOutputCaptures[paneID], let app = Bundle.main.executableURL {
            let shell = profile?.shell ?? ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
            let login = commandString ?? (Self.shellQuoted(shell) + " -l")
            capturedCommand = Self.shellQuoted(app.path) + " --capture-shell-output " + Self.shellQuoted(capture.fifo.path) + " " + login
        } else { capturedCommand = commandString }
        var environment = profile?.environment ?? [:]
        environment.merge(history, uniquingKeysWith: { _, integration in integration })
        environment["FORELOOP_SPACE"] = runtime.definition.id
        // The Shell and the Quick Terminal announce xterm-256color, like Terminal.app (D-048).
        if environment["TERM"] == nil, let term = TerminalType.override(interactiveShell: interactiveShell) { environment["TERM"] = term }
        environment["FORELOOP_PROJECT"] = directory
        if let attention, let receiver = Bundle.main.executableURL {
            environment[AttentionRelay.environmentKey] = attention.id.uuidString
            environment[AttentionRelay.receiverKey] = receiver.path
        }
        // An agent CLI starts without a login shell, so it gets its own folder and the folders Foreloop searches (#28).
        if !interactiveShell, profile == nil, commandOverride == nil, binaryPath.hasPrefix("/") {
            environment["PATH"] = CLIResolver.launchPath(for: binaryPath)
        }
        state.configuration = TerminalSurfaceOptions(
            backend: .exec,
            workingDirectory: directory,
            envVars: environment,
            command: commandOverride.map { quitProcessTracker.command(for: paneID, invocation: $0) } ?? capturedCommand,
            waitAfterCommand: interactiveShell ? nil : true,
            context: .window,
            resizeThrottleMilliseconds: 16
        )

        let spaceName = runtime.definition.name
        let surfaceAgent = pane.runsAgent ? AgentSurface(rawValue: runtime.id) : nil
        let agentLaunchGround = surfaceAgent == nil ? nil : AgentSurfaceTones.ground(layout: workspaceLayout, look: look)
        let selection = pane.selection
        let canQuote = pane.runsAgent
        state.makePlatformView = { [weak self, weak runtime, weak state] in
            let view = ForeloopTerminalView(frame: .zero)
            view.readSelectedText = { [weak state] in state?.surface?.readSelection() }
            view.copyOnSelection = { [weak self] in self?.terminalSettings.copyOnSelect == true }
            view.quoteOnSelection = { [weak self] in self?.terminalSettings.showsQuoteOnSelect == true }
            view.selectionActions = selection
            view.supportsQuotes = canQuote
            view.accessibilityName = "\(spaceName) terminal"
            // The Quick Terminal has its own panel; a Space's terminal takes drops only while it is on screen.
            if let runtime, let self {
                view.acceptsDrops = runtime === self.quickRuntime ? self.confirmation?.quick != true
                    : (state?.isSurfaceVisible == true && self.canChangeSpacePair)
            }
            if commandOverride == nil, profile == nil, runtime?.definition.hasNativeClipboardImagePaste == true {
                view.onAgentImagePaste = { [weak state] in
                    guard let state, state.isSurfaceVisible else { return false }
                    return state.sendKey(.v, modifiers: .ctrl)
                }
            }
            if let glow = self?.phosphorGlowSpec {
                view.phosphorRadius = glow.radius
                view.phosphorOpacity = glow.opacity
            }
            view.phosphorGlow = self?.phosphorGlowColor
            view.harmonizesBlueToSiloPhosphor = self?.shouldHarmonizeSiloPhosphor ?? false
            view.surfaceAgent = surfaceAgent
            view.agentLaunchGround = agentLaunchGround
            view.agentCellGrid = { [weak state, weak self, weak view] in
                guard let state, state.isSurfaceVisible, let grid = state.surfaceSize, let self, let view else { return nil }
                let pad = Int32((CGFloat(Int(self.look.padding)) * (view.layer?.contentsScale ?? 1)).rounded())
                return SIMD4(Int32(grid.cellWidthPixels), Int32(grid.cellHeightPixels), pad, pad)
            }
            if let self { view.updateAgentColors(layout: self.workspaceLayout, look: self.look) }
            view.screenRows = { [weak state] in
                guard let state, let surface = state.surface, let grid = state.surfaceSize,
                      grid.columns > 0, grid.rows > 0 else { return nil }
                let columns = Int(grid.columns)
                var rows: [String] = []
                var baselines: [CGPoint] = []
                for row in 0..<Int(grid.rows) {
                    guard let read = surface.readCells(row * columns...(row * columns + columns - 1), columns: columns,
                                                       viewport: true) else { return nil }
                    rows.append(read.text.replacingOccurrences(of: "\n", with: ""))
                    if row < 2 { baselines.append(read.firstBaseline) }
                }
                // Two neighbouring cells give the cell size in the engine's own points.
                let nextCell = columns > 1 ? surface.readCells(1...1, columns: columns, viewport: true)?.firstBaseline : nil
                let width = nextCell.map { $0.x - baselines[0].x } ?? 0
                let height = baselines.count > 1 ? baselines[1].y - baselines[0].y : 0
                return TerminalScreenRead(rows: rows, firstCell: baselines[0], cellSize: CGSize(width: width, height: height))
            }
            view.selectedLink = { [weak state] in
                guard let text = state?.surface?.readSelection() else { return nil }
                return TerminalLink.resolve(text, relativeTo: state?.workingDirectory ?? directory)
            }
            view.openLink = { [weak self] in self?.openTerminalLink($0) }
            view.onSpaceSwipe = { [weak self, weak runtime] delta in
                guard let self, let runtime, runtime !== self.quickRuntime, workspaceSheet == nil else { return }
                stepSpace(delta: delta)
            }
            let missedCheckpoint: @MainActor (String) -> Void = { [weak self] notice in
                selection.explain(notice, for: 8)
                self?.announce(notice)
            }
            view.onPromptDraft = { [weak self, weak runtime] in
                guard let self, let runtime, let url = self.checkpointSettings,
                      let project = self.workProject(paneID, in: runtime) else { return }
                self.projectWork.prepare(paneID, project: project, settings: url)
            }
            view.onPromptSubmit = { [weak self, weak runtime, weak view] in
                // A floating window can stay open beside the terminal, and the request still goes out.
                guard let self, let runtime, workspaceSheet == nil else { return }
                InterfaceSounds.shared.play(.send)
                guard runtime !== self.quickRuntime else { return }
                if workspaceLayout == .severance { runtime.recordPromptDrop() }
                if let project = self.workProject(paneID, in: runtime), let store = self.channelStore {
                    let prompt = self.terminalSettings.tracksTasks
                        ? ProjectPrompt.visible(view?.screenRows?()?.rows ?? [], agent: runtime.id) : nil
                    self.projectWork.submitted(paneID, project: project, store: store, title: prompt, provider: runtime.definition.name,
                                               settings: self.checkpointSettings, missed: missedCheckpoint)
                }
            }
            // A request brought back with the Up arrow is sent without any typing. It gets a restore point too.
            view.onUntypedReturn = { [weak self, weak runtime, weak view] in
                guard let self, let runtime, runtime !== self.quickRuntime, workspaceSheet == nil, let settings = self.checkpointSettings,
                      let project = self.workProject(paneID, in: runtime), let store = self.channelStore,
                      let prompt = ProjectPrompt.visible(view?.screenRows?()?.rows ?? [], agent: runtime.id),
                      !ProjectPrompt.isChoice(prompt) else { return }
                self.projectWork.submitted(paneID, project: project, store: store, title: nil, provider: runtime.definition.name,
                                           settings: settings, missed: missedCheckpoint)
            }
            view.onResponderChange = { [weak self, weak runtime, weak view] focused in
                if focused {
                    // SwiftUI can mount a new split before the old responder callback is delivered.
                    let selectionAtEvent = runtime?.activePane?.id
                    DispatchQueue.main.async {
                        guard let self, let runtime, let view, view.window?.firstResponder === view,
                              runtime.activePane?.id == selectionAtEvent else { return }
                        if runtime === self.quickRuntime { self.refreshSecureKeyboardEntry(); return }
                        guard self.canChangeSpacePair, self.isVisibleSpace(runtime.id),
                              self.previewReturnPane == nil else { return }
                        if runtime !== self.activeSpace {
                            runtime.selectPane(paneID)
                            self.selectSpace(id: runtime.id)
                        }
                        if runtime.activePane?.id != paneID {
                            self.closeFind(restoreFocus: false)
                            runtime.selectPane(paneID)
                            self.followSelectedProject()
                            self.objectWillChange.send()
                        }
                        self.refreshSecureKeyboardEntry()
                    }
                } else {
                    self?.releaseSecureKeyboardEntry()
                }
            }
            return view
        }
        state.onOpenURL = { [weak self, weak state] text, _ in
            if let target = TerminalLink.resolve(text, relativeTo: state?.workingDirectory ?? directory) {
                self?.openTerminalLink(target)
            }
            return true
        }
        var rememberedPastes = PasteApprovalMemory()
        // The engine asks only about a paste that would run by itself as it lands (D-050).
        state.onClipboardConfirmationRequest = { [weak self, weak runtime, weak state] request in
            // Quotes must stay editable. Never let a prior paste approval submit one.
            if request.kind == .paste, let view = state?.attachedPlatformView as? ForeloopTerminalView,
               view.insertingQuote {
                view.selectionActions?.blocked = true
                request.respond(allow: false)
                return
            }
            // Asked before the paste returns: the rest of the same paste waits for this answer, so it lands in order.
            let piecesBehind = request.kind == .paste
                ? (state?.attachedPlatformView as? ForeloopTerminalView)?.takePiecesAfterApproval() : nil
            Task { @MainActor in
                guard let self, let runtime, let state, runtime.retains(state), request.kind == .paste else {
                    request.respond(allow: false)
                    return
                }
                let quick = runtime === self.quickRuntime
                let text = request.contents
                let pasteDirectory = state.workingDirectory ?? directory
                let answer: (Bool) -> Void = { [weak runtime, weak state] allow in
                    let allowed = allow && state.flatMap { runtime?.retains($0) } == true
                    request.respond(allow: allowed)
                    guard allowed, let piecesBehind else { return }
                    (state?.attachedPlatformView as? ForeloopTerminalView)?.resumeApprovedPaste(followedBy: piecesBehind)
                }
                if rememberedPastes.contains(text, in: pasteDirectory) {
                    answer(true)
                    return
                }
                let place = quick ? "Quick Terminal" : spaceName
                var prompt = PendingPastePrompt(spaceName: place, reason: .wouldRun, quick: quick, respond: answer)
                prompt.message = PasteWarning.message(for: text, in: place)
                prompt.approvalTitle = PasteWarning.approvalTitle(for: text)
                prompt.isLive = { [weak runtime, weak state] in state.flatMap { runtime?.retains($0) } == true }
                if PasteApprovalMemory.canRemember(text) {
                    prompt.remember = { [weak runtime, weak state] in
                        guard let state, runtime?.retains(state) == true,
                              (state.workingDirectory ?? directory) == pasteDirectory else { return }
                        rememberedPastes.remember(text, in: pasteDirectory)
                    }
                }
                self.presentPasteApproval(prompt)
            }
        }

        state.onClose = { [weak self, weak runtime, weak state] _ in
            Task { @MainActor in
                guard let self, let runtime, let state, runtime.retains(state) else { return }
                let offers = self.summaryOffers(runtime.panes.filter { $0.id == paneID }, in: runtime)
                self.removePanes([paneID], in: runtime)
                self.queueSummaries(offers, finish: {}, cancel: nil)
                if runtime === self.quickRuntime { self.quickPanel?.close(); self.quickPanel = nil }
            }
        }

        state.isSurfaceVisible = (runtime.id == activeSpaceID)
        let alreadyRunning = !runtime.tabs.isEmpty
        runtime.add(pane, split: split)
        if restoredID == nil && !loadingWorkspace {
            if alreadyRunning { InterfaceSounds.shared.play(split == nil ? .newTab : split == .right ? .split : .splitBelow) }
            else if pane.runsAgent { InterfaceSounds.shared.play(.openSpace) }
        }
        if interactiveShell {
            runtime.observeCommands(in: pane) { [weak self] in self?.notifyIfLong($0) }
        }
        objectWillChange.send()
        syncSurfaceVisibility()
    }

    /// Says in the pane that its conversation is gone, and offers a new one in the same place.
    private func offerFreshStart(in id: UUID, of runtime: SpaceRuntime) {
        guard let pane = runtime.panes.first(where: { $0.id == id }) else { return }
        let note = InterfaceLanguage.format("%@ couldn’t reopen this conversation. It may no longer exist.", runtime.definition.name)
        pane.selection.freshStart = .init(note: note) { [weak self, weak runtime] in
            guard let self, let runtime else { return }
            self.startFresh(id, in: runtime)
        }
        announce(note)
    }

    private func startFresh(_ id: UUID, in runtime: SpaceRuntime) {
        guard let pane = runtime.panes.first(where: { $0.id == id }),
              let tab = runtime.tabs.first(where: { $0.layout.paneIDs.contains(id) }) else { return }
        runtime.selectTab(tab.id)
        runtime.selectPane(id)
        // The new pane takes the old one's place once the old one has gone.
        launchPane(in: runtime, directory: pane.directory, split: .right)
        guard runtime.activePane?.id != id else { return }
        removePanes([id], in: runtime)
    }

    /// The conversation a pane was given to reopen, until its agent says which one it opened. Without the agent's
    /// reports nothing would replace it after a /clear, so it is not kept.
    func expect(_ conversation: ConversationID, in pane: UUID) {
        if attentionRelays[pane] != nil { conversations[pane] = PaneConversation(reopening: conversation) }
    }

    private func removePanes(_ ids: Set<UUID>, in runtime: SpaceRuntime) {
        if let active = runtime.activePane, runtime === activeSpace, ids.contains(active.id) {
            closeFind(restoreFocus: false)
        }
        let removed = runtime.panes.filter { ids.contains($0.id) }
        for pane in removed { pane.workers.clear(); projectWork.closed(pane.id) }
        for id in ids {
            commandOutputCaptures[id] = nil
            previousShellOutput[id] = nil
            commandCards[id] = nil
            commandCardDrafts[id] = nil
            quitProcessTracker.forget(id)
            paneHandoffs[id] = nil
            channelDrafts[id] = nil
            attentionRelays.removeValue(forKey: id)?.remove()
            conversations[id] = nil
            if paneResumeChoices[id] != nil { paneResumeChoices[id] = nil }
            if let session = skillSessions.removeValue(forKey: id) { try? skillActivity?.closeSession(session) }
            attentionWatches[id] = nil
            runtime.endTurn(in: id)
            attentionWorking.remove(id)
            noticeGates[id] = nil
            attentionNotificationsSeen[id] = nil
            if let relay = claudeTurnRelays.removeValue(forKey: id) {
                if terminalSettings.notifyOnClaudeTurns == true {
                    for _ in 0..<min(relay.takeTurns(), 10) { deliverClaudeNotification() }
                }
                relay.remove()
            }
        }
        if removed.contains(where: { $0.state === claudeContextOwner }) { clearClaudeContext() }
        if removed.contains(where: { $0.state === antigravityContextOwner }) { clearAntigravityMeters() }
        for pane in removed { pane.state.isSurfaceVisible = false }
        runtime.removePanes(ids)
        if runtime.panes.isEmpty { runtime.attention = nil }
        refreshAgentFace()
        if runtime.id == "claude", runtime.panes.isEmpty { clearClaudeContext() }
        if runtime.id == "antigravity", runtime.panes.isEmpty { clearAntigravityMeters() }
        objectWillChange.send()
        if runtime === activeSpace {
            followSelectedProject()
            syncSurfaceVisibility()
        }
    }

    func chooseProjectFolder() {
        guard let url = chooseFolder(prompt: "Open Project") else { return }
        openProject(url)
    }

    func chooseImportFolder() -> URL? { chooseFolder(prompt: InterfaceLanguage.text("Choose Parent Folder")) }

    private func chooseFolder(prompt: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = prompt
        panel.directoryURL = URL(fileURLWithPath: activeProjectPath)
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    func openProjects() {
        setWorkspaceMode(.studio)
        openFloatingWindow(.projects)
        projectSearchRequest += 1
    }

    func browseProjectFiles(for project: RegisteredProject? = nil) {
        guard let project = project ?? projects.entry(at: activeProjectPath) else { return }
        setWorkspaceMode(.studio)
        fileBrowserProject = project
        openFloatingWindow(.files)
    }

    func closeProjectFiles() {
        closeFloatingWindow(.files)
    }

    func toggleProjectPreview() {
        if projectPreview != nil {
            closeProjectPreview()
            return
        }
        guard let project = projects.entry(at: activeProjectPath) else { return }
        if showSpaceOverview { closeSpaceOverview() }
        closeFind(restoreFocus: false)
        defocusTerminal()
        projectPreview = ProjectPreview(project: project, history: previewHistory)
    }

    func closeProjectPreview(restoreFocus: Bool = true) {
        guard let projectPreview else { return }
        projectPreview.stop()
        self.projectPreview = nil
        if restoreFocus && workspaceSheet == nil && confirmation == nil {
            activeSpace.terminalState?.requestFocus()
        }
    }

    @discardableResult
    func previewProjectFile(_ entry: ProjectFiles.Entry, from project: RegisteredProject) -> Bool {
        guard !entry.isDirectory, (try? ProjectFiles(project: project).entry(at: entry.relativePath)) == entry else {
            return false
        }
        defocusTerminal()
        projectFilePreview = entry
        workspaceSheet = .filePreview
        return true
    }

    func insertProjectFile(_ entry: ProjectFiles.Entry, from project: RegisteredProject) {
        guard (try? ProjectFiles(project: project).entry(at: entry.relativePath)) == entry,
              let terminal = activeSpace.terminalState else { return }
        let text = Self.shellQuoted(entry.url.path)
        if SafetyGuards.requiresPrivilegePasteApproval(text) {
            queuePrivilegedPaste(text, in: activeSpace, terminal: terminal)
        } else {
            terminal.pasteWithProtection(text: text)
        }
        terminal.requestFocus()
    }

    func closeProjects(restoreFocus: Bool = true) {
        closeFloatingWindow(.projects, restoreFocus: restoreFocus)
    }

    func toggleProjects() {
        if showProjects { closeProjects() } else { openProjects() }
    }

    func openProject(_ url: URL, in spaceID: String? = nil, newSession: Bool = false) {
        var next = projects
        guard let project = next.open(url) else {
            projectsError = "This folder is unavailable."
            return
        }
        guard saveProjects(next) else { return }
        closeProjects(restoreFocus: false)
        if fileBrowserProject != nil { fileBrowserProject = project }
        if let spaceID { selectSpace(id: spaceID) }
        activeProjectPath = project.path
        let runtime = activeSpace
        if !newSession, let pane = runtime.panes.first(where: { $0.directory == project.path }),
           let tab = runtime.tabs.first(where: { $0.layout.paneIDs.contains(pane.id) }) {
            closeFind(restoreFocus: false)
            runtime.selectTab(tab.id)
            runtime.selectPane(pane.id)
            objectWillChange.send()
            syncSurfaceVisibility()
        } else if runtime.activeTab == nil {
            startActiveSpace()
        } else {
            launchPane(in: runtime, directory: project.path)
        }
    }

    func showProjectHandoff(for project: RegisteredProject? = nil) {
        showProjectHandoff(for: project, draft: nil)
    }

    private func showProjectHandoff(for project: RegisteredProject?, draft: HandoffDraft?) {
        guard let project = project ?? projects.entry(at: activeProjectPath) else { return }
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        handoffProject = project
        handoffDraft = draft
        handoffError = nil
        workspaceSheet = .handoff
    }

    @discardableResult
    func showChannelHandoff(_ ticket: ChannelStore.Ticket, channel: ChannelStore.Channel,
                            project: RegisteredProject, worktree: ChannelStore.Worktree) async -> Bool {
        guard channel.projectPath == project.path, ticket.agentID == worktree.agentID,
              let agent = agentRoster.profiles.first(where: { $0.id == worktree.agentID && $0.archivedAt == nil }),
              let target = spaces.first(where: { $0.id == agent.platformID && $0.resolution.isInstalled }) else { return false }
        let valid = await Task.detached {
            ProjectGitChanges.worktrees(project)?.contains {
                worktree.matches(gitPath: $0.path, branch: $0.branch)
            } == true
        }.value
        guard valid, workspaceSheet == .channels, inspectedProject == project else { return false }
        var copy = projects
        guard let checkout = copy.register(URL(fileURLWithPath: worktree.path, isDirectory: true)) else { return false }
        var context = project.contextFiles ?? ProjectHandoff.defaultContext
        for extra in agent.contextFiles where !context.contains(extra) && context.count < 40 { context.append(extra) }
        let notes = ["Channel \(channel.name) · \(agent.name)", "Task state · \(ticket.state.rawValue)", ticket.text,
                     agent.role.isEmpty ? "" : "Role · \(agent.role)", agent.instructions]
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
        let draft = HandoffDraft(source: channel.name, target: target.id, files: context, notes: notes,
                                 timelineProjectPath: project.path)
        showProjectHandoff(for: checkout, draft: draft)
        return true
    }

    func inspectProject(_ sheet: WorkspaceSheet, for project: RegisteredProject? = nil) {
        guard let project = project ?? projects.entry(at: activeProjectPath) else { return }
        closeFind(restoreFocus: false)
        closeProjects(restoreFocus: false)
        defocusTerminal()
        inspectedProject = project
        workspaceSheet = sheet
    }

    @discardableResult
    func saveProjectContextPaths(_ paths: [String], for project: RegisteredProject) -> Bool {
        guard projects.entry(at: project.path) != nil else { return false }
        var next = projects
        next.setContextFiles(paths, for: project.id)
        return saveProjects(next)
    }

    func openHandoff(_ packet: ProjectHandoff, targetID: String, contextPaths: [String]) -> Bool {
        guard let target = spaces.first(where: { $0.id == targetID && $0.resolution.isInstalled }),
              target.definition.name == packet.to, let folder = handoffFolder else {
            handoffError = "The target Space is unavailable."
            return false
        }
        let file: URL
        do { file = try packet.save(in: folder) }
        catch {
            handoffError = "Couldn’t save the handoff packet."
            return false
        }
        var next = projects
        guard next.register(URL(fileURLWithPath: packet.project.path, isDirectory: true)) != nil else {
            handoffError = "Couldn’t register the destination project folder."
            return false
        }
        next.setContextFiles(contextPaths, for: packet.project.id)
        guard saveProjects(next) else {
            handoffError = projectsError
            return false
        }

        let fresh = target === activeSpace && handoffDraft == nil
        let previousPane = target.activePane?.id
        openProject(URL(fileURLWithPath: packet.project.path), in: targetID, newSession: fresh)
        guard activeSpace === target, let pane = target.activePane, pane.directory == packet.project.path,
              (!fresh || pane.id != previousPane), projectsError == nil else {
            handoffError = "The packet was saved. Couldn’t open the target project terminal."
            return false
        }
        paneHandoffs[pane.id] = PendingHandoff(file: file, from: packet.from, target: target.definition.name)
        do { try packet.recordOpened(in: folder, projectPath: handoffDraft?.timelineProjectPath ?? packet.project.path) }
        catch { diagnostics.append(category: "Projects", message: "Couldn’t record the opened handoff in the project timeline.") }
        workspaceSheet = nil
        handoffError = nil
        return true
    }

    func insertHandoff() {
        guard let handoff = activeHandoff, let terminal = activeSpace.terminalState else { return }
        let path = Self.shellQuoted(handoff.file.path)
        let message = "Read the Foreloop handoff at \(path) as project context. State the current task, what is waiting on me and the next step. Wait for my direction before making changes."
        guard !message.contains(where: \.isNewline), terminal.pasteWithProtection(text: message) else { return }
        terminal.requestFocus()
        dismissHandoff()
    }

    func dismissHandoff() {
        if let id = activeSpace.activePane?.id { paneHandoffs[id] = nil }
    }

    func importProjects(_ urls: [URL]) -> Bool {
        var next = projects
        for url in urls { next.register(url) }
        return saveProjects(next)
    }

    func togglePinnedProject(_ id: String) {
        var next = projects
        next.togglePin(id)
        saveProjects(next)
    }

    @discardableResult
    private func saveProjects(_ next: ProjectRegistry) -> Bool {
        guard canWriteProjects else {
            projectsError = "Couldn’t read Projects settings."
            return false
        }
        do {
            if let projectsURL { try next.write(to: projectsURL) }
            projects = next
            projectsError = nil
            return true
        } catch {
            projectsError = "Couldn’t save Projects settings."
            return false
        }
    }

    private func followSelectedProject() {
        guard let path = activeSpace.sessionDirectory, path != activeProjectPath,
              projects.entry(at: path) != nil else { return }
        activeProjectPath = path
    }

    func defocusTerminal() {
        guard let view = activeSpace.terminalState?.attachedPlatformView,
              let window = view.window, window.firstResponder === view else { return }
        window.makeFirstResponder(nil)
    }

    func recordQuitRecoveryWriteError() {
        settingsError = "Couldn’t save the quit notice."
    }

    func recordRecoveryReadError() {
        settingsError = "Couldn’t read the previous session notice. Its file was left intact."
    }

    func showQuitConfirmation(_ question: WorkspaceConfirmation) {
        confirmation = question
    }

    /// Asks before an action. One question at a time: a second one while another is open is refused.
    @discardableResult
    func ask(_ question: WorkspaceConfirmation) -> Bool {
        guard confirmation == nil else { return false }
        confirmation = question
        return true
    }

    /// Answers the open question `id`. An answer to a question already answered elsewhere does nothing.
    func answerConfirmation(_ id: UUID, allow: Bool, rememberPaste: Bool = false) {
        guard let question = confirmation, question.id == id else { return }
        if allow, rememberPaste, let prompt = pendingPastePrompt, prompt.id == id {
            respondToPaste(prompt, allow: true, remember: true)
            return
        }
        confirmation = nil
        if allow { question.confirm() } else { question.cancel() }
        askNextPaste()
    }

    func respondToPaste(_ prompt: PendingPastePrompt, allow: Bool, remember: Bool = false) {
        guard pasteApprovals.remove(prompt.id) != nil else { return }
        // Answered from Approvals: its sheet closes too.
        if confirmation?.id == prompt.id { confirmation = nil }
        if let index = approvals.firstIndex(where: { $0.id == prompt.id }) {
            approvals[index].state = allow ? .approved : .declined
        }
        if allow && remember { prompt.remember?() }
        prompt.respond(allow)
        askNextPaste()
    }

    private func queuePrivilegedPaste(_ text: String, in runtime: SpaceRuntime, terminal: TerminalViewState) {
        guard runtime.retains(terminal) else { return }
        let quick = runtime === quickRuntime
        let place = quick ? InterfaceLanguage.text("Quick Terminal") : runtime.definition.name
        var prompt = PendingPastePrompt(spaceName: place, reason: .privileged, quick: quick) { [weak runtime, weak terminal] allow in
            guard allow, let runtime, let terminal, runtime.retains(terminal) else { return }
            terminal.paste(text: text)
        }
        prompt.message = InterfaceLanguage.format("This paste contains sudo. Paste it into %@?", place)
        prompt.approvalTitle = InterfaceLanguage.text("Paste text containing sudo")
        prompt.isLive = { [weak runtime, weak terminal] in terminal.flatMap { runtime?.retains($0) } == true }
        presentPasteApproval(prompt)
    }

    func refreshSecureKeyboardEntry() {
        let terminal = quickPanel?.isKeyWindow == true ? quickShell : activeSpace.terminalState
        let view = terminal?.attachedPlatformView
        guard secureKeyboardEntry, NSApp.isActive, let view, let window = view.window,
              window.isKeyWindow, window.firstResponder === view else {
            releaseSecureKeyboardEntry()
            return
        }
        if !hasSecureEventInput { hasSecureEventInput = EnableSecureEventInput() == noErr }
    }

    func releaseSecureKeyboardEntry() {
        guard hasSecureEventInput else { return }
        if DisableSecureEventInput() == noErr { hasSecureEventInput = false }
    }

    func selectLook(_ preset: LookPreset) {
        guard preset != look.preset else { return }
        InterfaceSounds.shared.play(.look)
        applyBuiltInLook(preset)
    }

    func builtInLook(_ preset: LookPreset) -> WorkspaceLook {
        inheritingWorkspaceOptions(in: WorkspaceLook(preset))
    }

    func applyBuiltInLook(_ preset: LookPreset) {
        let next = builtInLook(preset)
        guard next != look else { return }
        if terminalSettings.followSystemAppearance == true { setFollowSystemAppearance(false) }
        look = next
    }

    private func inheritingWorkspaceOptions(in variant: WorkspaceLook) -> WorkspaceLook {
        var next = variant
        next.icons = look.icons
        next.layout = look.layout
        next.siloTheme = look.siloTheme
        next.spaceAccents = look.spaceAccents
        next.interfaceFont = look.interfaceFont
        next.workspaceRadius = look.workspaceRadius
        next.backgroundImagePath = look.backgroundImagePath
        next.showBackgroundGradient = look.showBackgroundGradient
        next.compactTitleBar = look.compactTitleBar
        return next
    }

    func chooseWorkspaceImage() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        panel.prompt = "Use Image"
        if panel.runModal() == .OK, let url = panel.url { setWorkspaceImage(url) }
    }

    func setWorkspaceImage(_ url: URL?) {
        if let url {
            guard Self.decodeWorkspaceImage(url) != nil else {
                lookSettingsError = "Couldn’t read that image."
                return
            }
        }
        look.backgroundImagePath = url?.path
    }

    private func loadWorkspaceImage() {
        workspaceImage = look.backgroundImagePath.flatMap { Self.decodeWorkspaceImage(URL(fileURLWithPath: $0)) }
    }

    private static func decodeWorkspaceImage(_ url: URL) -> NSImage? {
        let file = url.resolvingSymlinksInPath()
        guard !SafetyGuards.isExcludedPath(url.path), !SafetyGuards.isExcludedPath(file.path),
              let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 1920,
              ] as CFDictionary) else { return nil }
        return NSImage(cgImage: thumbnail, size: NSSize(width: thumbnail.width, height: thumbnail.height))
    }

    var siloTheme: SiloTheme { look.resolvedSiloTheme }

    func selectLayout(_ layout: WorkspaceLayout) {
        siloPopover = nil
        showLayoutPopover = false
        guard layout != workspaceLayout else { return }
        // Roadster plays its one entrance when it is chosen, never when the window opens in it (D-043).
        pilotEntrancePending = layout == .roadster && workspaceMode == .studio
        look.layout = layout
        InterfaceSounds.shared.play(.layout)
        syncSurfaceVisibility()
    }

    /// Set when Roadster is chosen, and taken by the layout as it appears; not published, so nothing redraws for it.
    var pilotEntrancePending = false

    private func saveLook() {
        guard let lookURL else { return }
        do {
            try look.write(to: lookURL)
            lookSettingsError = nil
        } catch {
            lookSettingsError = "Couldn’t save Looks settings."
        }
    }

    private func applyLiveTheme() {
        let severance = workspaceLayout == .severance
        let silo = workspaceLayout == .silo
        let roadster = workspaceLayout == .roadster
        let siloTokens = SiloPalette.tokens(for: siloTheme)
        // Layouts with their own palette dress the terminal in it in every Look (D-030, D-037, D-043, #38).
        let look = severance ? SeverancePalette.terminalLook(from: look)
            : silo ? SiloPalette.terminalLook(from: look, theme: siloTheme)
            : roadster ? PilotTones.roadster.terminalLook(from: look) : look
        let dark = workspaceLayout.chrome.isDark(with: look.preset)
        let selectedFont = NSFont(name: look.font, size: look.fontSize)
            ?? NSFontManager.shared.font(withFamily: look.font, traits: [], weight: 5, size: look.fontSize)
        let font = selectedFont?.familyName ?? "SF Mono"
        let cursor: TerminalCursorStyle = switch look.cursor {
        case .block: .block
        case .bar: .bar
        case .underline: .underline
        }
        let configuration = TerminalConfiguration { builder in
            builder.withFontFamily(font)
            builder.withFontSize(Float(look.fontSize))
            if let face = look.fontStyle, !face.isEmpty { builder.withCustom("font-style", face) }
            if let height = look.lineSpacing { builder.withCustom("adjust-cell-height", String(Int(height))) }
            if let width = look.letterSpacing { builder.withCustom("adjust-cell-width", String(Int(width))) }
            if let ligatures = look.ligatures {
                builder.withCustom("font-feature", ligatures ? "calt, liga" : "-calt, -liga, -dlig")
            }
            if let palette = look.ansiPalette {
                for (index, color) in palette.enumerated() { builder.withPalette(index, color: color) }
            } else if silo {
                for (index, color) in SiloPalette.terminal256Palette.enumerated() {
                    builder.withPalette(index, color: color)
                }
            } else if severance {
                builder.withPalette(1, color: SeverancePalette.terminalANSIRed)
            }
            builder.withCursorStyle(cursor)
            builder.withCursorStyleBlink(look.cursorBlinks)
            builder.withCursorColor(look.cursorColor)
            builder.withBackground(look.background)
            builder.withForeground(look.foreground)
            builder.withSelectionBackground(look.selectionBackground)
            builder.withSelectionForeground(look.selectionForeground)
            builder.withWindowPaddingX(Int(look.padding))
            builder.withWindowPaddingY(Int(look.padding))
            builder.withBackgroundOpacity(look.opacity)
            builder.withBackgroundBlur(Int(look.blur))
            // The host app owns Command-Comma (Settings) and Shift-Command-Comma (Looks). Remove engine bindings.
            builder.withCustom("keybind", "super+,=unbind")
            builder.withCustom("keybind", "super+shift+,=unbind")
            builder.withCustom("keybind", "super+f=unbind")
            builder.withCustom("keybind", "super+g=unbind")
            builder.withCustom("keybind", "super+shift+g=unbind")
            builder.withCustom("keybind", "super+t=unbind")
            builder.withCustom("keybind", "super+d=unbind")
            builder.withCustom("keybind", "super+shift+d=unbind")
            builder.withCustom("keybind", "super+alt+w=unbind")
            builder.withCustom("keybind", "super+p=unbind")
            builder.withCustom("keybind", "super+shift+o=unbind")
            builder.withCustom("keybind", "super+shift+m=unbind")
            builder.withCustom("keybind", "super+k=unbind")
            // The engine binds Command-Q to its own quit and Control-Command-F to its own full screen, and keeps the key
            // even though no engine action reaches the app, so neither did anything with a terminal focused. Unbound,
            // both go to the menu bar's Quit and Enter Full Screen, as in every Mac app.
            builder.withCustom("keybind", "super+q=unbind")
            builder.withCustom("keybind", "super+ctrl+f=unbind")
            // The engine reports any exit within 250 ms as a failed launch, in its own name and with its internal
            // launch line (#28). With 0 it never does: the program's own output shows, then "Process exited".
            builder.withCustom("abnormal-command-exit-runtime", "0")
            // Roadster marks search matches in the charge green; the current one is the red selection plate.
            builder.withCustom("search-background", severance ? SeverancePalette.secondary
                               : silo ? siloTokens.plate : roadster ? PilotTones.roadster.fill
                               : dark ? "#9BA3B4" : "#E3E5EA")
            builder.withCustom("search-foreground", severance ? SeverancePalette.glassEdge
                               : silo ? siloTokens.ground : roadster ? PilotTones.roadster.ground
                               : dark ? "#0D0F18" : "#14161A")
            // Programs keep their own ANSI colours on the Severance glass, the Silo phosphor and Roadster's black,
            // lifted where they would be too faint.
            if severance {
                builder.withMinimumContrast(SeverancePalette.terminalMinimumContrast)
                builder.withCustom("faint-opacity", "0.86")
                builder.withCustom("background-opacity-cells", "false")
            } else if silo {
                builder.withMinimumContrast(3.5)
                builder.withCustom("faint-opacity", "0.80")
                builder.withCustom("background-opacity-cells", "false")
            } else if roadster {
                builder.withMinimumContrast(3)
            }
            builder.withCustom("search-selected-background", look.selectionBackground)
            builder.withCustom("search-selected-foreground", look.selectionForeground)
            // D-050: ask only about a paste that would run by itself. A program that turned on bracketed paste
            // (zsh, the agent CLIs) runs nothing pasted until Return, so its pastes go straight in; one holding the
            // marker that ends a paste still asks, and a newline for any other program still asks.
            builder.withCustom("clipboard-paste-protection", "true")
            builder.withCustom("clipboard-paste-bracketed-safe", "true")
            builder.withCustom("clipboard-read", "deny")
            builder.withCustom("clipboard-write", "deny")
            // Copy once, on the completed selection, using the view's own pasteboard.
            builder.withCustom("copy-on-select", "false")
        }
        controller.setTheme(TerminalTheme(light: configuration, dark: configuration))
        controller.setColorScheme(dark ? .dark : .light)
        applyPhosphorGlow()
    }

    /// Gives every terminal the layout's phosphor glow at the strength the person set, and toggles Silo's
    /// true-colour blue harmoniser so other layouts stay completely untouched.
    private func applyPhosphorGlow() {
        let glow = phosphorGlowColor, spec = phosphorGlowSpec
        let harmonizeSilo = shouldHarmonizeSiloPhosphor
        for runtime in spaces {
            for pane in runtime.panes {
                guard let view = pane.state.attachedPlatformView as? ForeloopTerminalView else { continue }
                view.phosphorRadius = spec.radius
                view.phosphorOpacity = spec.opacity
                view.phosphorGlow = glow
                view.harmonizesBlueToSiloPhosphor = harmonizeSilo
                view.updateAgentColors(layout: workspaceLayout, look: look)
            }
        }
    }

    private var shouldHarmonizeSiloPhosphor: Bool {
        workspaceLayout == .silo && look.ansiPalette == nil
    }

    /// The phosphor glow's spread and opacity. Severance's follows its Screen glow setting (#94): at 100% the bloom
    /// stays close to the strokes so dim labels and neighbouring diff lines keep separate edges. Silo keeps a tight,
    /// crisp phosphor aura that preserves sharp terminal typography.
    var phosphorGlowSpec: (radius: CGFloat, opacity: Float) {
        if workspaceLayout == .silo { return (1.3, 0.34) }
        guard workspaceLayout == .severance else { return (3, 0.9) }
        let strength = CGFloat(severanceGlowPercent) / 100
        return (0.8 + 0.7 * strength, Float(0.46 * strength))
    }

    /// Phosphor bloom colour on live terminal glyphs for CRT layouts (Severance cyan, Silo active theme phosphor).
    private var phosphorGlowColor: NSColor? {
        switch workspaceLayout {
        case .severance: NSColor(Color(hex: SeverancePalette.bloom))
        case .silo: NSColor(Color(hex: SiloPalette.tokens(for: siloTheme).halo))
        case .workstation, .roadster: nil
        }
    }

    func finishAgentRestore() {
        followSelectedProject()
        objectWillChange.send()
        syncSurfaceVisibility()
    }

    private func syncSurfaceVisibility() {
        syncSurfaceVisibility(focusMounted: false)
    }

    /// Only terminals on screen draw. A page covers them all, and one at rest keeps taking its output.
    private func syncRenderers() {
        let covered = workspaceSheet?.isPage == true || pageBehind != nil
        for runtime in spaces {
            let visibleIDs = !covered && (showSpaceOverview || isVisibleSpace(runtime.id)) ? runtime.visiblePaneIDs(in: workspaceMode) : []
            for pane in runtime.panes {
                let visible = visibleIDs.contains(pane.id)
                if pane.state.isSurfaceVisible != visible {
                    if !visible, let view = pane.state.attachedPlatformView, view.window?.firstResponder === view {
                        view.window?.makeFirstResponder(nil)
                    }
                    pane.state.isSurfaceVisible = visible
                    // Wake a retained renderer without waiting for the SwiftUI update.
                    pane.state.attachedPlatformView?.setSurfaceVisible(visible)
                }
                // Only the terminal on screen takes a drop; the overview's scaled tiles take none.
                (pane.state.attachedPlatformView as? ForeloopTerminalView)?.acceptsDrops = visible && canChangeSpacePair
            }
        }
    }

    private func syncSurfaceVisibility(focusMounted: Bool) {
        calls.host.checkSource(self)
        syncRenderers()
        if let terminal = activeSpace.terminalState {
            if focusMounted, canChangeSpacePair, terminalIsFree, find == nil,
               let view = terminal.attachedPlatformView, view.window?.isKeyWindow == true,
               view.acquireProgrammaticFocus() {
                refreshSecureKeyboardEntry()
                return
            }
            DispatchQueue.main.async { [weak self, weak terminal] in
                guard let self, let terminal, terminal === self.activeSpace.terminalState,
                      self.find == nil, self.canChangeSpacePair, self.terminalIsFree else { return }
                if let view = terminal.attachedPlatformView, view.window != nil {
                    _ = view.acquireProgrammaticFocus()
                } else {
                    terminal.requestFocus()
                }
            }
        }
        refreshSecureKeyboardEntry()
    }

    private func updateDropTargets() {
        for runtime in spaces {
            for pane in runtime.panes {
                (pane.state.attachedPlatformView as? ForeloopTerminalView)?.acceptsDrops = pane.state.isSurfaceVisible && canChangeSpacePair
            }
        }
        (quickRuntime.terminalState?.attachedPlatformView as? ForeloopTerminalView)?.acceptsDrops = confirmation?.quick != true
    }

    private var lastRelayCheck: Date?
    private var metersWereVisible = false

    func refreshVisibleMeters(returning: Bool = false) {
        let visible = NSApp?.windows.contains { $0.isVisible && $0.occlusionState.contains(.visible) } ?? false
        defer { metersWereVisible = visible }
        guard visible else { return }
        refreshSystemMemory()
        if activeSpaceID == "codex" || activeSpaceID == "claude" {
            readUsageIfStale(returning: returning || !metersWereVisible)
        }
    }

    private func startMemoryMonitor() {
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] timer in
            guard self != nil else { timer.invalidate(); return }
            Task { @MainActor in
                self?.refreshVisibleMeters()
                let now = Date.now
                if let last = self?.lastRelayCheck, (0..<1.8).contains(now.timeIntervalSince(last)) { return }
                self?.lastRelayCheck = now
                self?.refreshClaudeContext()
                self?.refreshAntigravityMeters()
                self?.refreshClaudeTurns()
                self?.refreshAttention()
                // The terminal engine can retain a finished process's surface.
                self?.refreshAgentCheckpoint()
            }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        memoryTimer = timer
    }

    // Only diagnostics and probes use the app footprint. They request a fresh sample on demand.
    func refreshMemoryUsage() {
        if let megabytes = SystemMemory.footprintMegabytes() { memoryMegabytes = megabytes }
    }

    private static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
