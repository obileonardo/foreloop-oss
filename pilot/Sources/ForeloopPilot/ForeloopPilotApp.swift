import AppKit
import ForeloopPTY
import ForeloopCore
import GhosttyTerminal
import SwiftUI

@MainActor
final class PilotAppDelegate: NSObject, NSApplicationDelegate {
    weak var model: PilotModel?
    var showWorkspace: (() -> Void)?
    var quitQuestionOpen = false
    var allowsQuit = false
    var reviewedQuitSummaries = false
    var preparedQuitRecovery = false
    var finishingProbe = false
    /// The agents' face in the Dock and the menu bar (#101), made once the model exists.
    var facePresenter: AgentFacePresenter?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A background check has no Dock icon and no menu bar, so it cannot become the front app.
        let background = !BuildVariant.isDaily && ProcessInfo.processInfo.arguments.contains("--probe-background")
        NSApp.setActivationPolicy(background ? .accessory : .regular)
        InterfaceSounds.shared.play(.welcome)
        // Background probes capture their own window without taking keyboard focus from whoever is at the Mac.
        if BuildVariant.isDaily || !ProcessInfo.processInfo.arguments.contains("--probe-background") {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct ForeloopPilotApp: App {
    @NSApplicationDelegateAdaptor(PilotAppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @StateObject private var model: PilotModel
    @StateObject private var updates = ForeloopUpdates()
    @AppStorage("sessions.visible", store: BuildVariant.preferences) private var sessionsVisible = false
    @State private var probeStarted = false

    private let probeDirectory: URL?
    private let usesQuotaFixture: Bool
    private let showSetupAtLaunch: Bool

    init() {
        if !BuildVariant.isDaily, !Set(ProcessInfo.processInfo.arguments).isDisjoint(with: ["--probe-ui-audit", "--probe-component-sheet"]) {
            ProbeDisplay.drawAtTwoX()
        }
        if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-background") { ProbeDisplay.stayBehind() }
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.dropFirst().first == "--capture-shell-output" {
            exit(foreloop_capture_shell(CommandLine.argc, CommandLine.unsafeArgv))
        }
        if arguments.dropFirst().first == "--receive-claude-context" {
            exit(ClaudeContextRelay.receive(arguments: arguments))
        }
        if arguments.dropFirst().first == "--receive-antigravity-status" {
            exit(ClaudeContextRelay.receiveAntigravity(arguments: arguments))
        }
        if arguments.dropFirst().first == "--receive-claude-skill" {
            if arguments.count == 4, let session = UUID(uuidString: arguments[2]) {
                let candidate = URL(fileURLWithPath: arguments[3]).standardizedFileURL
                let expected = URL.applicationSupportDirectory
                    .appending(path: BuildVariant.dataFolder + "/SkillActivity.sqlite").standardizedFileURL
                let permitted = !BuildVariant.isDaily || candidate.path == expected.path
                if permitted, let data = try? ClaudeContext.readInput(from: .standardInput) {
                    try? SkillActivityStore(url: candidate).recordClaude(data, session: session)
                }
            }
            exit(EXIT_SUCCESS)
        }
        if arguments.dropFirst().first == "--receive-claude-turn" {
            exit(ClaudeContextRelay.receiveTurn(arguments: arguments))
        }
        if arguments.dropFirst().first == "--receive-attention" {
            exit(ClaudeContextRelay.receiveAttention(arguments: arguments))
        }
        if arguments.dropFirst().first == "--record-shell-history" {
            exit(ShellHistoryRelay.receive(arguments: arguments))
        }
        SeveranceFace.register()
        LookFonts.registerDefaults()
        if !BuildVariant.isDaily, let index = arguments.firstIndex(of: "--probe-dir"), index + 1 < arguments.count {
            probeDirectory = URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
        } else {
            probeDirectory = nil
        }
        let settings = probeDirectory?.appendingPathComponent("look.json")
            ?? URL.applicationSupportDirectory.appending(path: BuildVariant.dataFolder + "/Look.json")
        let projects = settings.deletingLastPathComponent().appendingPathComponent("Projects.json")
        let terminalSettings = settings.deletingLastPathComponent().appendingPathComponent("Terminal.json")
        showSetupAtLaunch = probeDirectory == nil && !FileManager.default.fileExists(atPath: settings.path)
            && !FileManager.default.fileExists(atPath: terminalSettings.path)
        usesQuotaFixture = probeDirectory != nil && arguments.contains("--probe-quota-fixture")
        // A probe reads usage on showing a Space only when it tests that read.
        let readsOnShow = probeDirectory == nil || usesQuotaFixture || arguments.contains("--probe-quota")
        let readsPlan = probeDirectory == nil
        if usesQuotaFixture {
            // A fixture can change while a single Space remains selected.
            let secondReading = arguments.contains("--probe-meter-refresh")
                ? probeDirectory?.appendingPathComponent("second-reading") : nil
            let highUsage = arguments.contains("--probe-quota-worst")
            let plan = arguments.contains("--probe-quota-weekly-only") ? "weekly" : highUsage ? "worst" : "both"
            _model = StateObject(wrappedValue: PilotModel(lookURL: settings, projectsURL: projects,
                                                         terminalSettingsURL: terminalSettings, usageReader: { space, _ in
                if space != "codex" { return Self.usageCommandFixture(spaceID: space, plan: highUsage ? "worst" : plan) }
                if let secondReading, FileManager.default.fileExists(atPath: secondReading.path) {
                    return UsageSample(quotaPercent: 46, windowMinutes: 10_080, reset: nil, sampledAt: .now, plan: .pro100)
                }
                return switch plan {
                case "weekly":
                    UsageSample(quotaPercent: highUsage ? 95 : 34, windowMinutes: 10_080,
                                reset: .now.addingTimeInterval(6 * 86_400 + 18_000),
                                sampledAt: highUsage ? .now.addingTimeInterval(-25 * 60) : .now, plan: .pro100)
                case "worst":
                    // Codex reports the weekly window first and past its limit; the 5-hour window sits at 0.
                    // Sampled 20 minutes ago, so every layout must say the reading is stale.
                    UsageSample(quotaPercent: 112, windowMinutes: 10_080, reset: .now.addingTimeInterval(6 * 86_400 + 86_340),
                                sampledAt: .now.addingTimeInterval(-20 * 60),
                                secondary: UsageSample.Window(quotaPercent: 0, windowMinutes: 300,
                                                              reset: .now.addingTimeInterval(17_940)))
                default:
                    UsageSample(quotaPercent: 73, windowMinutes: 300, reset: .now.addingTimeInterval(3600), sampledAt: .now,
                                secondary: UsageSample.Window(quotaPercent: 61, windowMinutes: 10_080,
                                                              reset: .now.addingTimeInterval(86_400)))
                }
            }, readsUsageOnShow: readsOnShow))
        } else {
            let budgetFixture = arguments.contains("--probe-managed-channel-run")
                ? probeDirectory?.appendingPathComponent("fixture-agent-budget.json") : nil
            _model = StateObject(wrappedValue: PilotModel(lookURL: settings, projectsURL: projects, terminalSettingsURL: terminalSettings,
                                                         readsUsageOnShow: readsOnShow, readsClaudePlan: readsPlan, managedBudgetReader: { _ in
                guard let budgetFixture, let input = try? FileHandle(forReadingFrom: budgetFixture) else { return nil }
                defer { try? input.close() }
                guard let data = try? input.read(upToCount: 513), data.count <= 512 else { return nil }
                return try? JSONDecoder().decode(AgentBudget.Share.self, from: data)
            }))
        }
    }

    var body: some Scene {
        Window(BuildVariant.appName, id: "workspace") {
            VStack(spacing: 0) {
                WorkspaceView(model: model)
                if !BuildVariant.isDaily {
                    CallStrip(model: model, call: model.calls.host, guest: false)
                    CallStrip(model: model, call: model.calls.guest, guest: true)
                }
            }
                .overlay(alignment: .topTrailing) {
                    if model.workspaceSheet == nil && model.confirmation == nil {
                        UpdateNotice(updates: updates, style: model.workspaceStyle)
                    }
                }
                .preferredColorScheme(WorkspaceStyle(look: model.look).isDark ? .dark : .light)
                .ignoresSafeArea(edges: .top)
                .onAppear {
                    appDelegate.model = model
                    if probeDirectory == nil { updates.start() }
                    appDelegate.showWorkspace = { openWindow(id: "workspace") }
                    _ = model.presentQuitRecovery()
                    model.installShortcuts()
                    model.installAppearanceObserver()
                }
                .onDisappear {
                    model.removeShortcuts()
                    model.removeAppearanceObserver()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in
                    model.refreshShortcutMenuItems()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    model.saveWorkspaceSnapshot()
                    model.quitProcessTracker.finish()
                    model.removeShortcuts()
                    model.removeAppearanceObserver()
                    model.releaseSecureKeyboardEntry()
                    model.clearClaudeContext()
                    model.clearAntigravityMeters()
                    model.clearClaudeTurnRelays()
                    model.clearHistoryRelay()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                    model.releaseSecureKeyboardEntry()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    model.refreshSecureKeyboardEntry()
                    model.clearBackgroundWait()
                    model.refreshVisibleMeters(returning: true)
                    updates.checkIfDue()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
                    model.refreshSecureKeyboardEntry()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                    model.refreshSecureKeyboardEntry()
                }
                .task {
                    if appDelegate.facePresenter == nil {
                        // Probe runs keep the menu bar as it is; the probe draws the glyphs itself.
                        appDelegate.facePresenter = AgentFacePresenter(model: model, showsMenuBarItem: probeDirectory == nil)
                    }
                    if showSetupAtLaunch, model.terminalSettings.setupCompleted != true {
                        model.showSetup()
                    }
                    guard let probeDirectory, !probeStarted else { return }
                    probeStarted = true
                    await runProbe(in: probeDirectory)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        .commands {
            CommandGroup(replacing: .appInfo) {
                AboutForeloopCommand()
                Button(InterfaceLanguage.text(updates.command)) { updates.check() }
                    .disabled(model.workspaceSheet != nil || model.confirmation != nil)
            }
            CommandGroup(replacing: .appSettings) {
                Button(InterfaceLanguage.text("Settings") + "…") { model.toggleSettings() }
                Button(InterfaceLanguage.text("Looks") + "…") { model.showThemeInspector.toggle() }
            }
            CommandGroup(after: .pasteboard) {
                Divider()
                Button(InterfaceLanguage.text("Find in Terminal") + "…", action: model.openFind)
                Button(InterfaceLanguage.text("Find Next")) { model.navigateFind(.next) }
                Button(InterfaceLanguage.text("Find Previous")) { model.navigateFind(.previous) }
            }
            CommandMenu(InterfaceLanguage.text("Spaces")) {
                Button(InterfaceLanguage.text("Switch Space") + "…", action: model.openCommandPalette)
                Button(InterfaceLanguage.text("Space Overview"), action: model.toggleSpaceOverview)
                Divider()
                ForEach(model.barSpaces) { space in
                    Button(InterfaceLanguage.switchTo(space.definition.name)) { model.selectSpace(id: space.id) }
                }
                Divider()
                Button(InterfaceLanguage.text("Explore Agents") + "…", action: model.showExploreAgents)
                Button(model.activeSpaceID == SpaceBar.permanentID ? InterfaceLanguage.text("Remove from Bar") : InterfaceLanguage.format("Remove %@ from Bar", model.activeSpace.definition.name)) {
                    model.removeSpace(id: model.activeSpaceID)
                }
                .disabled(model.activeSpaceID == SpaceBar.permanentID)
                Button(InterfaceLanguage.text("Add Custom Space") + "…", action: model.showCustomSpaceEditor)
                Button(InterfaceLanguage.text("Platform Accounts") + "…", action: model.showPlatformAccounts)
                Button(InterfaceLanguage.text("Previous Space")) { model.stepSpace(delta: -1) }
                Button(InterfaceLanguage.text("Next Space")) { model.stepSpace(delta: 1) }
            }
            CommandMenu(InterfaceLanguage.text("Layout")) {
                Button(InterfaceLanguage.text("Import or Export Look") + "…", action: model.showLookFileEditor)
                Divider()
                Picker(InterfaceLanguage.text("Workspace Mode"), selection: Binding(get: { model.workspaceMode }, set: model.setWorkspaceMode)) {
                    ForEach(WorkspaceMode.allCases) { mode in Text(mode.name).tag(mode) }
                }
                Divider()
                Picker(InterfaceLanguage.text("Terminal layout"), selection: Binding(get: { model.workspaceLayout }, set: model.selectLayout)) {
                    ForEach(WorkspaceLayout.allCases) { layout in Text(layout.name).tag(layout) }
                }
            }
            CommandMenu(InterfaceLanguage.text("Terminal")) {
                Toggle(InterfaceLanguage.text("Sessions Sidebar"), isOn: $sessionsVisible)
                Divider()
                Button(InterfaceLanguage.text("New Tab"), action: model.newTab)
                Button(InterfaceLanguage.text("Remote Hosts") + "…", action: model.showRemoteHosts)
                .disabled(!model.canChangeSpacePair)
                Button(InterfaceLanguage.text("Previous Tab")) { model.stepTab(forward: false) }.disabled(!model.canStepTab)
                Button(InterfaceLanguage.text("Next Tab")) { model.stepTab(forward: true) }.disabled(!model.canStepTab)
                Button(InterfaceLanguage.text("Split Right")) { model.splitPane(.right) }
                Button(InterfaceLanguage.text("Split Below")) { model.splitPane(.below) }
                PaneCommands(model: model, space: model.activeSpace)
                Divider()
                Button(InterfaceLanguage.text("Close Pane") + "…", action: model.closeActivePane)
                Button(InterfaceLanguage.text("Command History") + "…", action: model.openHistory)
                Button(InterfaceLanguage.text("Command Activity") + "…", action: model.openCommandActivity)
                Button(InterfaceLanguage.text("Quick Terminal"), action: model.toggleQuickTerminal)
                Divider()
                Button(InterfaceLanguage.text("Previous Shell Prompt")) { model.jumpToShellPrompt(-1) }
                Button(InterfaceLanguage.text("Next Shell Prompt")) { model.jumpToShellPrompt(1) }
            }
            CommandMenu(InterfaceLanguage.text("Workspace")) {
                if !BuildVariant.isDaily {
                    Button(InterfaceLanguage.text("Local Call") + "…") { model.calls.show(model) }
                    Button(InterfaceLanguage.text("Join Local Call") + "…") { model.calls.show(model, guest: true) }
                    Divider()
                }
                Button(InterfaceLanguage.text("Command Palette") + "…", action: model.openCommandPalette)
                Button(InterfaceLanguage.text("Open Space Beside") + "…", action: model.chooseSpaceBeside)
                    .disabled(!model.canChangeSpacePair)
                if model.spacePair != nil {
                    Button(InterfaceLanguage.text("Swap Spaces"), action: model.swapSpaceSides).disabled(!model.canChangeSpacePair)
                    Button(InterfaceLanguage.text("Exit Split"), action: model.closeSpacePair).disabled(!model.canChangeSpacePair)
                }
                Divider()
                Button(InterfaceLanguage.text("Search Workspace") + "…", action: model.openWorkspaceSearch)
                Button(InterfaceLanguage.text("Agents") + "…", action: model.showAgents)
                Button(InterfaceLanguage.text("Channels") + "…") { model.showWorkspacePage(.channels) }
                Button(InterfaceLanguage.text("Work") + "…") { model.showWorkspacePage(.projectWork) }
                Button(InterfaceLanguage.text("Activity") + "…") { model.showWorkspacePage(.agentActivity) }
                Divider()
                WorkspaceToolGroups(model: model)
            }
            CommandGroup(before: .help) {
                Button(InterfaceLanguage.text("Foreloop Diagnostics") + "…", action: model.showDiagnostics)
            }
        }
        Settings {
            ForeloopSettings(model: model)
        }
        Window("About \(BuildVariant.appName)", id: AboutForeloopView.windowID) {
            AboutForeloopView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
    }

    @MainActor
    private func probeDialogSpacing(in directory: URL, window: NSWindow) async throws {
        let desktop = NSSize(width: 1440, height: 900)
        let recorded = NSSize(width: 2310, height: 1272)
        let sizes = [("desktop", desktop), ("minimum", WorkspaceView.minimumWindowSize), ("recording", recorded)]
        window.makeKeyAndOrderFront(nil)
        model.setWorkspaceMode(.studio)
        for layout in WorkspaceLayout.allCases {
            model.selectLayout(layout)
            model.showExploreAgents()
            for (sizeName, size) in sizes where layout == .severance || sizeName != "recording" {
                window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
                for preset in [LookPreset.midnightGlass, .paperStudio] {
                    model.selectLook(preset)
                    try await Task.sleep(for: .milliseconds(420))
                    guard window.frame.size == size, model.openWindows.contains(.exploreAgents) else {
                        throw TerminalInteractionProbe.Failure("Explore Agents did not open at \(size) in \(layout.rawValue)")
                    }
                    try await ProbeWindowCapture.write(window, in: directory, as: "\(layout.rawValue)-\(sizeName)-\(preset.rawValue)")
                }
            }
            model.closeFloatingWindow(.exploreAgents)
        }
        model.selectLayout(.severance)
        model.selectLook(.midnightGlass)
        window.setFrame(NSRect(origin: window.frame.origin, size: desktop), display: true)
        for sheet in [WorkspaceSheet.customSpace, .platformAccounts, .spacePairPicker] {
            model.workspaceSheet = sheet
            try await Task.sleep(for: .milliseconds(400))
            try await ProbeWindowCapture.write(window, in: directory, as: "sheet-" + sheet.rawValue)
            model.workspaceSheet = nil
        }
    }

    @MainActor
    private func probeSeveranceAndWindows(in directory: URL, window: NSWindow) async throws {
        var lines: [String] = []
        window.setContentSize(NSSize(width: 1440, height: 900))
        model.setWorkspaceMode(.studio)
        model.selectLayout(.severance)
        model.selectSpace(id: "shell")
        model.showInlineMeters = false
        model.openWindows = []
        model.workspaceSheet = nil
        try await Task.sleep(for: .milliseconds(450))
        try capture(window, in: directory, as: "01-severance-main")
        lines.append("01-severance-main: captured")

        // Instruments expanded on curved meter bins
        model.showInlineMeters = true
        try await Task.sleep(for: .milliseconds(350))
        try capture(window, in: directory, as: "02-severance-instruments")
        lines.append("02-severance-instruments: captured")
        model.showInlineMeters = false

        // Start Claude placeholder full-width button
        model.selectSpace(id: "claude")
        try await Task.sleep(for: .milliseconds(350))
        try capture(window, in: directory, as: "03-severance-start-claude")
        lines.append("03-severance-start-claude: captured")

        // Back to Shell and open Severance Explore Agents inside CRT
        model.selectSpace(id: "shell")
        model.showExploreAgents()
        try await Task.sleep(for: .milliseconds(350))
        try capture(window, in: directory, as: "04-severance-explore-agents")
        lines.append("04-severance-explore-agents: open=\(model.openWindows.map(\.rawValue))")

        // Overlapping draggable windows inside Severance CRT: Looks + Settings
        model.closeFloatingWindow(.exploreAgents, restoreFocus: false)
        model.openFloatingWindow(.looks)
        model.openSettings()
        try await Task.sleep(for: .milliseconds(400))
        guard model.openWindows == [.looks, .settings] else {
            throw NSError(domain: "ForeloopProbe", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Expected [.looks, .settings], got \(model.openWindows)"])
        }
        try capture(window, in: directory, as: "05-severance-overlapping-windows")
        lines.append("05-severance-overlapping-windows: open=\(model.openWindows.map(\.rawValue))")

        // Verify Cmd+, is bound to Settings and Shift+Cmd+, to Looks
        let settingsKey = model.shortcut(.settings).label
        let looksKey = model.shortcut(.looks).label
        guard settingsKey == "⌘,", looksKey == "⇧⌘," else {
            throw NSError(domain: "ForeloopProbe", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Unexpected shortcuts: settings=\(settingsKey), looks=\(looksKey)"])
        }
        lines.append("shortcuts: settings=\(settingsKey), looks=\(looksKey)")

        // One Silo with theme logo + overlapping floating windows
        model.selectLayout(.silo)
        try await Task.sleep(for: .milliseconds(400))
        try capture(window, in: directory, as: "06-silo-windows")
        lines.append("06-silo-windows: captured")

        // Roadster with theme logo + Settings floating window
        model.closeFloatingWindow(.looks, restoreFocus: false)
        model.selectLayout(.roadster)
        try await Task.sleep(for: .milliseconds(400))
        try capture(window, in: directory, as: "07-roadster-windows")
        lines.append("07-roadster-windows: captured")

        // Workstation with theme logo + overlapping Looks & Settings floating windows
        model.openFloatingWindow(.looks)
        model.selectLayout(.workstation)
        try await Task.sleep(for: .milliseconds(400))
        try capture(window, in: directory, as: "08-workstation-windows")
        lines.append("08-workstation-windows: captured")

        // Escape closes frontmost window first, then second
        model.closeFrontFloatingWindow()
        guard model.openWindows == [.settings] else {
            throw NSError(domain: "ForeloopProbe", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "Expected [.settings] after closing front window, got \(model.openWindows)"])
        }
        model.closeFrontFloatingWindow()
        guard model.openWindows.isEmpty else {
            throw NSError(domain: "ForeloopProbe", code: 4,
                          userInfo: [NSLocalizedDescriptionKey: "Expected empty openWindows, got \(model.openWindows)"])
        }
        lines.append("window-z-order-close: verified")

        // Switch back to Severance to capture the 4 new show-authentic surfaces:
        // CONFIRM LIST? pop-up, ENTER SYSTEM COMMAND palette, MDR bin riser + prompt blocks, and Rolodex loader.
        model.selectLayout(.severance)
        model.selectSpace(id: "shell")
        model.showInlineMeters = false
        try await Task.sleep(for: .milliseconds(350))

        // 09: Quit Foreloop? confirmation pop-up in Retro-OS Dossier chrome over light, even whole-CRT tint
        let confirmQuestion = WorkspaceConfirmation(
            title: "Quit Foreloop?",
            message: "Quitting will end Antigravity and Codex.",
            confirmTitle: "Quit",
            cancelTitle: "Cancel",
            confirm: {},
            cancel: {}
        )
        _ = model.ask(confirmQuestion)
        try await Task.sleep(for: .milliseconds(380))
        try capture(window, in: directory, as: "09-severance-confirm-popup")
        model.answerConfirmation(confirmQuestion.id, allow: false)
        lines.append("09-severance-confirm-popup: captured")

        // 09b: Approvals Retro-OS floating window (+40% default size, fixed footer, free-resize ready)
        model.openFloatingWindow(.approvals)
        try await Task.sleep(for: .milliseconds(380))
        try capture(window, in: directory, as: "09b-severance-approvals-window")
        // Verify custom free-resize persistence
        model.windowSizes[.approvals] = CGSize(width: 980, height: 540)
        try await Task.sleep(for: .milliseconds(250))
        try capture(window, in: directory, as: "09c-severance-approvals-resized")
        model.windowSizes.removeValue(forKey: .approvals)
        model.closeFloatingWindow(.approvals, restoreFocus: false)
        lines.append("09b-severance-approvals-window: captured (default + custom resized)")

        // 10: ENTER SYSTEM COMMAND Command Palette over dimmed terminal
        model.workspaceSheet = .commandPalette
        try await Task.sleep(for: .milliseconds(380))
        try capture(window, in: directory, as: "10-severance-command-palette")
        model.workspaceSheet = nil
        lines.append("10-severance-command-palette: captured")

        // 11: MDR bin opening with rising inner [01]/[SH] chamber and descending glowing prompt blocks
        SeveranceBinLid.probe = .init(flapping: 0, selected: 1, fall: 0.42, riser: 1.0)
        model.activeSpace.objectWillChange.send()
        try await Task.sleep(for: .milliseconds(350))
        try capture(window, in: directory, as: "11-severance-bin-drop-riser")
        SeveranceBinLid.probe = nil
        model.activeSpace.objectWillChange.send()
        lines.append("11-severance-bin-drop-riser: captured")

        // 12: Animated Severance Rolodex flip-folder loader mid-flip inside the CRT aperture
        SeveranceRolodexLoader.probePhase = 0.50
        SeveranceRolodexLoader.probeLoadingOverlay = true
        model.objectWillChange.send()
        model.activeSpace.objectWillChange.send()
        try await Task.sleep(for: .milliseconds(350))
        try capture(window, in: directory, as: "12-severance-rolodex-loader")
        SeveranceRolodexLoader.probePhase = nil
        SeveranceRolodexLoader.probeLoadingOverlay = false
        model.objectWillChange.send()
        model.activeSpace.objectWillChange.send()
        lines.append("12-severance-rolodex-loader: captured")

        try lines.joined(separator: "\n").write(
            to: directory.appendingPathComponent("severance-windows-report.txt"),
            atomically: true, encoding: .utf8
        )
    }

    @MainActor
    private func finishProbe() {
        BuildVariant.finishProbePreferences()
        appDelegate.finishingProbe = true
        NSApp.terminate(nil)
    }

    @MainActor
    private func measureIdleSpaces(in directory: URL, background: Bool = false) async throws {
        let states = model.spaces.compactMap(\.terminalState)
        let started = ProcessInfo.processInfo.systemUptime
        let cpu = clock()
        var peak = 0.0
        var foreground = 0
        for _ in 0..<90 {
            try await Task.sleep(for: .seconds(2))
            guard states.count == 4, states.allSatisfy({ $0.surface != nil }),
                  states.filter(\.isSurfaceVisible).count == 1 else {
                throw TerminalInteractionProbe.Failure("Lost an idle terminal or exposed a hidden one")
            }
            if NSApp.isActive, let view = model.activeSpace.terminalState?.attachedPlatformView,
               view.window?.isKeyWindow == true, view.window?.occlusionState.contains(.visible) == true {
                foreground += 1
            }
            model.refreshMemoryUsage()
            peak = max(peak, model.memoryMegabytes)
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - started
        let fraction = Double(clock() - cpu) / Double(CLOCKS_PER_SEC) / elapsed
        let report = String(format: "Four idle shells, %.1f s. Peak memory footprint %.1f MiB. Mean process CPU %.2f%% of one core. Foreground %d of 90 samples.\n",
                            elapsed, peak, 100 * fraction, foreground)
        let filename = background ? "background-idle.txt" : "sustained.txt"
        try report.write(to: directory.appendingPathComponent(filename), atomically: true, encoding: .utf8)
        guard foreground == (background ? 0 : 90), peak > 0, peak < 300 else {
            throw TerminalInteractionProbe.Failure("Idle run exceeded the budget or changed focus")
        }
    }

    @MainActor
    private func runProbe(in directory: URL) async {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if ProcessInfo.processInfo.arguments.contains("--probe-input-readiness") {
                try await InputReadinessProbe(model: model, directory: directory).run()
                finishProbe()
                return
            }
            try await Task.sleep(for: .seconds(1.2))
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-local-call") {
                try await LocalCallProbe(model: model, directory: directory).run {
                    try capture($0, in: directory, as: $1)
                }
                finishProbe()
                return
            }
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-remote-hosts") {
                guard let menu = NSApp.mainMenu?.item(withTitle: InterfaceLanguage.text("Terminal"))?.submenu,
                      let window = model.activeSpace.terminalState?.attachedPlatformView?.window,
                      let item = menu.item(withTitle: InterfaceLanguage.text("Remote Hosts") + "…"), item.isEnabled else {
                    throw CocoaError(.fileReadUnknown)
                }
                let count = model.activeSpace.tabs.count
                menu.performActionForItem(at: menu.index(of: item))
                try await Task.sleep(for: .milliseconds(600))
                guard model.workspaceSheet == .remoteHosts else { throw CocoaError(.fileReadUnknown) }
                for preset in [LookPreset.midnightGlass, .paperStudio] {
                    model.selectLook(preset)
                    try await Task.sleep(for: .milliseconds(320))
                    try capture(window, in: directory, as: "ssh-\(preset.rawValue)")
                }
                model.closeSheet()
                guard model.activeSpace.tabs.count == count else { throw CocoaError(.userCancelled) }
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-background-idle") {
                guard !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-background"),
                      !usesQuotaFixture, !ProcessInfo.processInfo.arguments.contains("--probe-quota") else {
                    throw CocoaError(.userCancelled)
                }
                try await FourSpaceProbe(model: model, directory: directory).run()
                try await measureIdleSpaces(in: directory, background: true)
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-sustained") {
                guard !BuildVariant.isDaily, !ProcessInfo.processInfo.arguments.contains("--probe-background"),
                      let workspace = model.activeSpace.terminalState?.attachedPlatformView?.window else {
                    throw CocoaError(.userCancelled)
                }
                workspace.setContentSize(NSSize(width: 1440, height: 900))
                NSApp.activate()
                workspace.makeKeyAndOrderFront(nil)
                try await FourSpaceProbe(model: model, directory: directory).run()
                try await measureIdleSpaces(in: directory)
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-channel-reacquire") {
                try TerminalInteractionProbe.checkChannelReacquisition(in: directory)
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-quit-recovery") {
                try await QuitRecoveryProbe(model: model, directory: directory) { window, name in
                    try capture(window, in: directory, as: name)
                }.run()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-restore-verify") {
                try await verifyRestoredShellWorkspace(in: directory)
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-split-spaces-restore") {
                try SplitSpacesProbe.verifyRestored(model: model, directory: directory)
                finishProbe()
                return
            }
            guard let shell = model.activeSpace.terminalState,
                  let window = shell.attachedPlatformView?.window ?? NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else {
                throw CocoaError(.fileReadUnknown)
            }
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-channel-delivery") {
                let probe = TerminalInteractionProbe(model: model, shell: shell, window: window, directory: directory)
                try await probe.checkChannelDelivery { try capture(window, in: directory, as: $0) }
                finishProbe()
                return
            }
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-summary-preferences") {
                let probe = TerminalInteractionProbe(model: model, shell: shell, window: window, directory: directory)
                try await probe.checkSummaryPreferences { try capture(window, in: directory, as: $0) }
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-space-widths") {
                guard !BuildVariant.isDaily, usesQuotaFixture else { throw CocoaError(.userCancelled) }
                try await PilotProbe(model: model, window: window, directory: directory).checkSpaceWidths { target, name in
                    try capture(target, in: directory, as: name)
                }
                finishProbe()
                return
            }
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-sessions") {
                let previous = sessionsVisible
                defer { sessionsVisible = previous }
                let fixture = TerminalInteractionProbe(model: model, shell: shell, window: window, directory: directory)
                let space = try await fixture.prepareSessionScreens()
                guard let initial = space.activeTabID else { throw CocoaError(.fileReadUnknown) }
                model.splitPane(.right)
                try await Task.sleep(for: .milliseconds(500))
                guard let pane = space.activePane?.id, space.activeTab?.layout.paneIDs.count == 2 else {
                    throw CocoaError(.fileReadUnknown)
                }
                space.renameSession("Build", tab: initial, pane: nil)
                space.renameSession("Tests", tab: initial, pane: pane)
                model.newTab()
                try await Task.sleep(for: .milliseconds(400))
                guard space.tabs.count == 2, space.tabs.first?.name == "Build",
                      space.tabs.first?.paneNames?[pane] == "Tests" else { throw CocoaError(.fileReadUnknown) }
                try await fixture.checkSessionScreens(in: space)
                sessionsVisible = true
                model.selectPreviewPane(pane, tab: initial, in: space)
                let ui = ProbeControls(window: window)
                for layout in WorkspaceLayout.allCases {
                    model.selectLayout(layout)
                    for width in [1440, 1024] {
                        model.selectLook(width == 1440 ? .midnightGlass : .paperStudio)
                        let size = NSSize(width: width, height: width == 1440 ? 900 : 680)
                        window.setContentSize(size)
                        sessionsVisible = true
                        try await Task.sleep(for: .milliseconds(500))
                        let name = "sessions-" + (layout == .workstation ? "" : layout.rawValue + "-") + String(width)
                        try fixture.require(space.reportedDirectory == "/Projects/Orchard" && model.activeProjectName == "Orchard",
                                            "Unexpected Sessions screen location")
                        try capture(window, in: directory, as: name)
                        guard window.contentView?.bounds.size == size else { throw TerminalInteractionProbe.Failure(name + " changed window size") }
                        model.toggleSpaceOverview()
                        try await Task.sleep(for: .milliseconds(300))
                        try capture(window, in: directory, as: name + "-overview")
                        await ProbeControls.exposeNativeHierarchy()
                        try await ui.press("sessions.row." + pane.uuidString)
                        guard !model.showSpaceOverview, space.activePane?.id == pane else {
                            throw TerminalInteractionProbe.Failure("Session cannot exit overview " + name)
                        }
                    }
                }
                guard space.activePane?.id == pane, space.activeTabID == initial else {
                    throw CocoaError(.fileReadUnknown)
                }
                finishProbe()
                return
            }
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-channel-discussion") {
                try await DiscussionProbe(model: model, window: window, directory: directory).run {
                    try capture(window, in: directory, as: $0)
                }
                finishProbe()
                return
            }
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-channel-lead") {
                var registry = ProjectRegistry()
                var draft = AgentProfile()
                draft.name = "Builder"
                guard let project = registry.register(directory), let store = model.channelStore,
                      let agent = try model.saveAgent(draft) else { throw CocoaError(.fileReadUnknown) }
                let channel = try store.create(name: "Build", for: project)
                try store.setMember(agent.id, in: channel, included: true)
                try store.setLead(agent.id, in: channel, roster: model.agentRoster)
                try store.claim("Sources/Workspace.swift", for: agent.id, in: channel)
                model.inspectProject(.channels, for: project)
                try await model.submitChannelInput("Review the layout", channel: channel, project: project)
                guard try store.inbox(for: agent.id, in: channel).count == 1 else {
                    throw CocoaError(.fileReadUnknown)
                }
                for preset in [LookPreset.midnightGlass, .paperStudio] {
                    model.selectLook(preset)
                    window.setContentSize(preset == .midnightGlass ? NSSize(width: 1440, height: 900) : NSSize(width: 1024, height: 680))
                    try await Task.sleep(for: .milliseconds(550))
                    if preset == .midnightGlass {
                        await ProbeControls.exposeNativeHierarchy()
                        try await ProbeControls(window: window).press(InterfaceLanguage.text("Activity"))
                        try await Task.sleep(for: .milliseconds(320))
                    }
                    try capture(window, in: directory, as: "lead-\(preset.rawValue)")
                }
                finishProbe()
                return
            }
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-directory") {
                model.selectLayout(.workstation)
                model.selectLook(.paperStudio)
                let probe = TerminalInteractionProbe(model: model, shell: shell, window: window, directory: directory)
                var index = 0
                try await probe.checkAgentRoster { sheet in
                    index += 1
                    try capture(sheet, in: directory, as: "roster-\(index)")
                }
                try await probe.checkMCPInventory { try capture($0, in: directory, as: "connections") }
                try await probe.checkPlatformAccounts { try capture($0, in: directory, as: "accounts") }
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-pane-navigation") {
                guard !BuildVariant.isDaily, let workspace = shell.attachedPlatformView?.window else { throw CocoaError(.userCancelled) }
                let probe = TerminalInteractionProbe(model: model, shell: shell, window: workspace, directory: directory)
                try await probe.checkPaneNavigation { try capture(workspace, in: directory, as: $0) }
                finishProbe()
                return
            }
            let liveComputer = ProcessInfo.processInfo.arguments.contains("--probe-live-channel-computer")
            if liveComputer || ProcessInfo.processInfo.arguments.contains("--probe-channel-computer-staging") {
                guard let review = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain && $0.contentLayoutRect.width > 600 }) else {
                    throw CocoaError(.fileReadUnknown)
                }
                if !ProcessInfo.processInfo.arguments.contains("--probe-background") {
                    NSApp.activate()
                    review.makeKeyAndOrderFront(nil)
                }
                try await TerminalInteractionProbe(model: model, shell: shell, window: review,
                                                   directory: directory).stageChannelComputer(live: liveComputer)
                if !liveComputer { finishProbe() }
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-project-continuity") {
                try await TerminalInteractionProbe(model: model, shell: shell, window: window, directory: directory)
                    .checkProjectContinuity { try capture(window, in: directory, as: $0) }
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-look-gallery-context") {
                try await LookGalleryContextProbe(model: model, window: window, directory: directory).run {
                    try capture(window, in: directory, as: $0)
                }
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-idle-spaces") {
                // Measure a fresh foreground session separately from the full
                // interaction probe, which captures several full-window images.
                guard !BuildVariant.isDaily, !ProcessInfo.processInfo.arguments.contains("--probe-background"),
                      let workspace = shell.attachedPlatformView?.window else {
                    throw CocoaError(.userCancelled)
                }
                workspace.makeKeyAndOrderFront(nil)
                workspace.setContentSize(NSSize(width: 1440, height: 900))
                try await Task.sleep(for: .milliseconds(500))
                try await FourSpaceProbe(model: model, directory: directory).run(requiringForeground: true)
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-dialog-spacing") {
                try await probeDialogSpacing(in: directory, window: window)
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-language") {
                try await probeLanguage(in: directory, window: window)
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-silo-terminal") {
                let probe = SiloTerminalProbe(model: model, window: window, directory: directory)
                try await probe.run(liveCodex: ProcessInfo.processInfo.arguments.contains("--probe-silo-live-codex"))
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-codex-highlights") {
                try await CodexHighlightProbe(model: model, window: window, directory: directory)
                    .run(baseline: ProcessInfo.processInfo.arguments.contains("--capture-highlight-baseline"))
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-roadster-voiceover") {
                guard !BuildVariant.isDaily else { throw CocoaError(.userCancelled) }
                model.selectLayout(.roadster)
                model.showSidebar = true
                model.showThemeInspector = false
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                try await VoiceOverProbe(model: model, shell: shell, window: window, directory: directory).hold()
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-roadster-cockpit") {
                try await PilotProbe(model: model, window: window, directory: directory).run { target, name in
                    try capture(target, in: directory, as: name)
                }
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-roadster-band-glyphs") {
                try await PilotProbe(model: model, window: window, directory: directory).checkTitleBandGlyphs { target, name in
                    try capture(target, in: directory, as: name)
                }
                finishProbe()
                return
            }
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-sounds") {
                guard let window = model.activeSpace.terminalState?.attachedPlatformView?.window else {
                    throw CocoaError(.userCancelled)
                }
                let audio = InterfaceSounds.shared
                let prior = audio.enabled
                let controls = ProbeControls(window: window)
                defer { if audio.enabled != prior { audio.toggle() } }
                func pressSound() async throws {
                    let before = audio.enabled
                    await ProbeControls.exposeNativeHierarchy()
                    try await controls.press("foreloop.sound")
                    guard audio.enabled != before,
                          BuildVariant.preferences.object(forKey: "foreloop.interfaceSounds") as? Bool == audio.enabled
                    else { throw CocoaError(.fileWriteUnknown) }
                }
                if audio.enabled { audio.toggle() }
                for layout in WorkspaceLayout.allCases {
                    model.selectLayout(layout)
                    for width in [1440, 1024] {
                        if layout == .workstation { model.selectLook(width == 1440 ? .midnightGlass : .paperStudio) }
                        window.setContentSize(NSSize(width: width, height: width == 1440 ? 900 : 680))
                        try await Task.sleep(for: .milliseconds(400))
                        try await pressSound()
                        try capture(window, in: directory, as: "sound-\(layout.rawValue)-\(width)")
                    }
                }
                for mode in [WorkspaceMode.classic, .focus] {
                    model.setWorkspaceMode(mode)
                    try await Task.sleep(for: .milliseconds(300))
                    try await pressSound()
                    try capture(window, in: directory, as: "sound-\(mode.rawValue)-1024")
                }
                finishProbe()
                return
            }
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-updates") {
                guard let menu = NSApp.mainMenu?.items.first?.submenu,
                      let window = model.activeSpace.terminalState?.attachedPlatformView?.window else {
                    throw CocoaError(.fileNoSuchFile)
                }
                let index = menu.indexOfItem(withTitle: "Check for Updates…")
                guard index > 0, menu.items[index - 1].title.hasPrefix("About Foreloop"),
                      index < menu.indexOfItem(withTitle: "Settings…"), menu.items[index].isEnabled
                else { throw CocoaError(.validationMissingMandatoryProperty) }
                menu.performActionForItem(at: index)
                try await Task.sleep(for: .milliseconds(250))
                guard case .message = updates.status else { throw CocoaError(.userCancelled) }
                let digest = String(repeating: "0", count: 64)
                let json = #"{"tag_name":"v0.1.6","draft":false,"prerelease":false,"assets":[{"id":1,"state":"uploaded","name":"Foreloop-v0.1.6.zip","size":1,"digest":"sha256:\#(digest)"}]}"#
                guard let offer = try PrivateUpdate.available(in: Data(json.utf8), running: "0.1.5") else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                let focus = window.firstResponder
                updates.preview(offer)
                try await Task.sleep(for: .milliseconds(350))
                try capture(window, in: directory, as: "update")
                guard window.firstResponder === focus else { throw CocoaError(.userCancelled) }
                for layout in WorkspaceLayout.allCases {
                    model.selectLayout(layout)
                    for width in [1440, 1024] {
                        if layout == .workstation { model.selectLook(width == 1440 ? .midnightGlass : .paperStudio) }
                        window.setContentSize(NSSize(width: width, height: width == 1440 ? 900 : 680))
                        try await Task.sleep(for: .milliseconds(280))
                        try capture(window, in: directory, as: "offer-\(layout.rawValue)-\(width)")
                    }
                }
                try menu.items.prefix(5).map(\.title).joined(separator: "\n")
                    .write(to: directory.appendingPathComponent("menu.txt"), atomically: true, encoding: .utf8)
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-fullscreen-bar") {
                guard !BuildVariant.isDaily else { throw CocoaError(.userCancelled) }
                let probe = TerminalInteractionProbe(model: model, shell: shell, window: window, directory: directory)
                try await probe.checkFullScreenBar { try capture(window, in: directory, as: $0) }
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-split-spaces") {
                let probe = SplitSpacesProbe(model: model, window: window, directory: directory, shell: shell)
                try await probe.run { try capture(window, in: directory, as: $0) }
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-severance-program") {
                let probe = SeveranceProgramProbe(model: model, window: window, directory: directory)
                try await probe.run { try capture(window, in: directory, as: $0) }
                finishProbe()
                return
            }
            if let review = CRTDialogReviewProbe.Review.allCases.first(where: { ProcessInfo.processInfo.arguments.contains($0.rawValue) }) {
                guard let workspace = shell.attachedPlatformView?.window, workspace.isVisible, workspace.canBecomeMain else {
                    throw TerminalInteractionProbe.Failure("The foreground workspace is unavailable")
                }
                try await CRTDialogReviewProbe(model: model, window: workspace, directory: directory).run(review)
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-crt-icon-specimens") {
                try await probeLayoutIcons(in: directory, window: window)
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-workstation-compact") {
                let regression = WorkstationCompactProbe(model: model, window: window, directory: directory)
                try await regression.run { try capture(window, in: directory, as: $0) }
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-workstation-surfaces") {
                try await WorkstationSurfaceProbe(model: model, window: window, directory: directory).run {
                    try capture(window, in: directory, as: $0)
                }
                finishProbe()
                return
            }
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-project-work") {
                try await WorkspacePagesProbe(model: model, window: window, directory: directory).checkPrompt {
                    try capture(window, in: directory, as: $0)
                }
                finishProbe()
                return
            }
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-keeping-work") {
                try await WorkspacePagesProbe(model: model, window: window, directory: directory).checkKeepingWork {
                    try capture(window, in: directory, as: $0)
                }
                finishProbe()
                return
            }
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-design-controls") {
                try await WorkspacePagesProbe(model: model, window: window, directory: directory).captureControls {
                    try capture(window, in: directory, as: $0)
                }
                finishProbe()
                return
            }
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-component-sheet") {
                try await ComponentSheetProbe.run { try capture($0, in: directory, as: $1) }
                finishProbe()
                return
            }
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-ui-audit") {
                try await UIAuditProbe(model: model, window: window, directory: directory).run {
                    try capture(window, in: directory, as: $0)
                }
                try InterfaceLanguage.untranslated.withLock { $0.sorted().joined(separator: "\n") }
                    .write(to: directory.appendingPathComponent("untranslated.txt"), atomically: true, encoding: .utf8)
                finishProbe()
                return
            }
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-layout-picker") {
                let probe = TerminalInteractionProbe(model: model, shell: shell, window: window, directory: directory)
                try await probe.checkLayoutPickers { try capture(window, in: directory, as: $0) }
                finishProbe()
                return
            }
            if !BuildVariant.isDaily, usesQuotaFixture, ProcessInfo.processInfo.arguments.contains("--probe-quota-only") {
                try await probeQuota(in: directory, window: window)
                finishProbe()
                return
            }
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-agent-preview") {
                try await WorkspacePagesProbe(model: model, window: window, directory: directory).checkLaunchPreview {
                    try capture(window, in: directory, as: $0)
                }
                finishProbe()
                return
            }
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-workspace-pages") {
                try await WorkspacePagesProbe(model: model, window: window, directory: directory).run {
                    try capture(window, in: directory, as: $0)
                }
                finishProbe()
                return
            }
            if !BuildVariant.isDaily, ProcessInfo.processInfo.arguments.contains("--probe-workstation-actions") {
                model.selectLayout(.workstation)
                model.selectLook(.paperStudio)
                window.setContentSize(WorkspaceView.minimumWindowSize)
                try await Task.sleep(for: .milliseconds(500))
                await ProbeControls.exposeNativeHierarchy()
                let controls = ProbeControls(window: window)
                try capture(window, in: directory, as: "workstation-entry")
                try await controls.press("workspace.agents")
                guard model.workspaceSheet == .agents else { throw TerminalInteractionProbe.Failure("Agents rail") }
                try await Task.sleep(for: .milliseconds(450))
                try capture(window, in: directory, as: "workstation-agents")
                model.workspaceSheet = nil
                try await Task.sleep(for: .milliseconds(400))
                try await controls.press("workspace.channels")
                guard model.workspaceSheet == .channels else { throw TerminalInteractionProbe.Failure("Channels rail") }
                try await Task.sleep(for: .milliseconds(450))
                try capture(window, in: directory, as: "workstation-channels")
                model.workspaceSheet = nil
                try await Task.sleep(for: .milliseconds(400))
                model.calls.show(model)
                guard model.openWindows.contains(.call) else { throw TerminalInteractionProbe.Failure("Call rail") }
                model.closeFloatingWindow(.call)
                finishProbe()
                return
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-workstation-drawing") {
                try await probeWorkstationDrawing(in: directory, window: window)
                finishProbe()
                return
            }
            if !ProcessInfo.processInfo.arguments.contains("--probe-background") { window.makeKeyAndOrderFront(nil) }
            window.setContentSize(NSSize(width: 1440, height: 900))
            model.look = WorkspaceLook(.midnightGlass)
            try verifyTerminalColor(model.look.background)
            shell.paste(text: "foreloop_probe_pid=$$; printf 'Foreloop PTY | Shell=%s | Space=%s\\n' \"$0\" \"$FORELOOP_SPACE\"")
            shell.sendKey(.enter)
            try await Task.sleep(for: .milliseconds(500))
            try capture(window, in: directory, as: "midnight-glass")
            model.showThemeInspector = true
            try await Task.sleep(for: .milliseconds(250))
            try capture(window, in: directory, as: "midnight-glass-looks")
            model.lookCategory = .palette
            model.expandedLookColor = "Terminal background"
            try await Task.sleep(for: .milliseconds(150))
            try capture(window, in: directory, as: "midnight-glass-palette")

            model.look.background = "#101114"
            try verifyTerminalColor("#101114")
            model.look = WorkspaceLook(.midnightGlass)
            model.lookCategory = .presets
            model.expandedLookColor = nil

            model.selectLook(.paperStudio)
            model.look.icons = .line
            try verifyTerminalColor(model.look.background)
            try await Task.sleep(for: .milliseconds(350))
            try capture(window, in: directory, as: "paper-studio-looks")
            model.showThemeInspector = false
            model.showInlineMeters = true
            try await Task.sleep(for: .milliseconds(250))
            try capture(window, in: directory, as: "paper-studio")

            model.selectLook(.monoGrid)
            try verifyTerminalColor(model.look.background)
            try await Task.sleep(for: .milliseconds(200))
            try capture(window, in: directory, as: "mono-grid")
            model.selectLook(.paperStudio)

            let switchStart = ContinuousClock.now
            model.selectSpace(id: "claude")
            guard !shell.isSurfaceVisible, model.activeSpace.terminalState == nil else {
                throw CocoaError(.fileReadUnknown)
            }
            model.selectSpace(id: "shell")
            let switchDuration = switchStart.duration(to: .now)
            guard model.activeSpace.terminalState === shell, shell.isSurfaceVisible,
                  try WorkspaceLook.read(from: directory.appendingPathComponent("look.json")) == model.look else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let proof = directory.appendingPathComponent("pty-proof-\(UUID()).txt")
            let quotedPath = "'" + proof.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
            shell.paste(text: "[ \"$foreloop_probe_pid\" = \"$$\" ] && printf retained > \(quotedPath)")
            shell.sendKey(.enter)
            for _ in 0..<20 where !FileManager.default.fileExists(atPath: proof.path) {
                try await Task.sleep(for: .milliseconds(100))
            }
            guard try String(contentsOf: proof, encoding: .utf8) == "retained" else {
                throw CocoaError(.fileReadCorruptFile)
            }
            model.refreshMemoryUsage()

            let report = """
            Foreloop workspace probe
            Round-trip Space selection (synchronous): \(switchDuration)
            App memory footprint with a started Shell: \(model.memoryMegabytes) MB
            Shell process and surface retained after Looks edits and a Space round-trip.
            Terminal engine loaded the configured backgrounds in both Looks.
            Looks JSON round-trip verified.
            """
            try report.write(to: directory.appendingPathComponent("probe-report.txt"), atomically: true, encoding: .utf8)
            // Capture the empty Approvals panel before the terminal checks add paste decisions.
            if ProcessInfo.processInfo.arguments.contains("--probe-layout-icons") {
                try await probeLayoutIcons(in: directory, window: window)
            }
            let interaction = TerminalInteractionProbe(model: model, shell: shell, window: window, directory: directory)
            try await interaction.run()
            if ProcessInfo.processInfo.arguments.contains("--probe-find") {
                try await interaction.checkFind()
                try capture(window, in: directory, as: "terminal-find")
                model.closeFind()
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-input-safety") {
                try await interaction.checkInputSafety()
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-paste-queue") {
                try await interaction.checkPasteQueue()
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-terminal-type") {
                try await interaction.checkTerminalType()
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-remembered-paste") {
                try await interaction.checkRememberedPaste { try capture(window, in: directory, as: $0) }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-selection-reply") {
                try await SelectionReplyProbe(model: model, window: window, directory: directory).run {
                    try capture(window, in: directory, as: $0)
                }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-agent-input") {
                try await AgentInputProbe(model: model, window: window, directory: directory).run()
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-dictation-paste") {
                try await DictationPasteProbe(model: model, window: window, directory: directory).run()
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-tabs") {
                try await interaction.checkTabs { try capture(window, in: directory, as: "terminal-tabs") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-console") {
                try await probeConsole(in: directory, shell: shell, window: window)
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-voiceover") {
                try await VoiceOverProbe(model: model, shell: shell, window: window, directory: directory).run()
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-voiceover-hold") {
                try await VoiceOverProbe(model: model, shell: shell, window: window, directory: directory).hold()
            }
            let checkRenderedSwitch = ProcessInfo.processInfo.arguments.contains("--probe-rendered-switch")
            let checkDrops = ProcessInfo.processInfo.arguments.contains("--probe-drops")
            let checkAttention = ProcessInfo.processInfo.arguments.contains("--probe-attention")
            let checkSpaceOverview = ProcessInfo.processInfo.arguments.contains("--probe-space-overview")
            if checkRenderedSwitch || checkDrops || checkAttention || checkSpaceOverview
                || ProcessInfo.processInfo.arguments.contains("--probe-four-spaces") {
                try await FourSpaceProbe(model: model, directory: directory).run()
            }
            if checkDrops {
                try await DropProbe(model: model, directory: directory).run()
            }
            if checkAttention {
                try await AttentionProbe(model: model, window: window, directory: directory) {
                    try capture($0, in: directory, as: $1)
                }.run()
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-about") {
                try AboutProbe(directory: directory).run()
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-face") {
                try await FaceProbe(model: model, directory: directory).run()
            }
            if checkRenderedSwitch {
                try await RenderedSpaceProbe(model: model, window: window, directory: directory).run()
            }
            if usesQuotaFixture || ProcessInfo.processInfo.arguments.contains("--probe-quota") {
                try await probeQuota(in: directory, window: window)
            }
            if usesQuotaFixture && ProcessInfo.processInfo.arguments.contains("--probe-workstation") {
                try await probeWorkstation(in: directory, window: window)
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-layouts") {
                try await probeLayouts(in: directory, window: window)
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-meters") {
                try await MeterProbe(model: model, window: window, directory: directory).run {
                    try capture($0, in: directory, as: $1)
                }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-severance-glass") {
                try await SeveranceGlassProbe(model: model, window: window, directory: directory)
                    .run { try capture(window, in: directory, as: $0) }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-severance-windows") {
                try await probeSeveranceAndWindows(in: directory, window: window)
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-silo") {
                try await SiloProbe(model: model, window: window, directory: directory).run { target, name in
                    if ProcessInfo.processInfo.arguments.contains("--probe-background") {
                        try capture(target, in: directory, as: name)
                    } else {
                        try await ProbeWindowCapture.write(target, in: directory, as: name)
                    }
                }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-agents") {
                try await AgentBarProbe(model: model, window: window, directory: directory).run { target, name in
                    try capture(target, in: directory, as: name)
                }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-confirmations") {
                try await ConfirmationProbe(model: model, window: window, directory: directory).run { target, name in
                    try capture(target, in: directory, as: name)
                }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-pilot") {
                try await PilotProbe(model: model, window: window, directory: directory).run { target, name in
                    try capture(target, in: directory, as: name)
                }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-accessibility") {
                try await AccessibilityProbe(model: model, window: window, directory: directory).run()
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-contrast") {
                try AccessibilityProbe(model: model, window: window, directory: directory).checkContrast()
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-context-fixture") {
                try await probeContext(in: directory, window: window)
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-visual-review") {
                try await probeNarrowWorkspace(in: directory, window: window)
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-projects") {
                try await interaction.checkProjects { try capture(window, in: directory, as: $0) }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-profiles") {
                try await interaction.checkProfiles { window in try capture(window, in: directory, as: "terminal-settings") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-history") {
                try await interaction.checkHistory { sheet in try capture(sheet, in: directory, as: "shell-history") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-links") {
                try await interaction.checkTerminalLinks()
            }
            // --probe-space-picker is the name past proof cites for the Command-K check (#66).
            if ProcessInfo.processInfo.arguments.contains("--probe-space-picker")
                || ProcessInfo.processInfo.arguments.contains("--probe-command-palette") {
                try await interaction.checkCommandPaletteKeys { sheet in try capture(sheet, in: directory, as: "command-palette") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-command-palette") {
                try await interaction.checkCommandPalette { target, name in try capture(target, in: directory, as: name) }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-shortcuts") {
                try await interaction.checkShortcuts()
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-look-resets") {
                try await interaction.checkLookResets { try capture(window, in: directory, as: $0) }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-look-controls") {
                try await interaction.checkLookControls { try capture(window, in: directory, as: $0) }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-handoff") {
                try await interaction.checkHandoff { sheet in try capture(sheet, in: directory, as: "project-handoff") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-project-context") {
                try await interaction.checkProjectContext { sheet in try capture(sheet, in: directory, as: "project-context") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-project-memory") {
                try await interaction.checkProjectMemory { sheet in try capture(sheet, in: directory, as: "project-memory") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-project-files") {
                try await interaction.checkProjectFiles { target, name in try capture(target, in: directory, as: name) }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-skills") {
                try await interaction.checkSkills { sheet in try capture(sheet, in: directory, as: "skills-library") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-custom-space") {
                try await interaction.checkCustomSpace { target, name in try capture(target, in: directory, as: name) }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-workspace-modes") {
                try await interaction.checkWorkspaceModes { try capture(window, in: directory, as: $0) }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-command-summaries") {
                try await interaction.checkCommandSummaries { name in try capture(window, in: directory, as: name) }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-command-activity") {
                try await interaction.checkCommandActivity { sheet in try capture(sheet, in: directory, as: "command-activity") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-project-overview") {
                try await interaction.checkProjectOverview { sheet in try capture(sheet, in: directory, as: "project-overview") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-transcripts") {
                try await interaction.checkTranscripts { sheet in try capture(sheet, in: directory, as: "project-transcripts") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-new-project") {
                try await interaction.checkNewProject { sheet in try capture(sheet, in: directory, as: "new-work-method-project") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-global-rules") {
                try await interaction.checkGlobalRules { sheet in try capture(sheet, in: directory, as: "global-rules") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-platform-accounts") {
                try await interaction.checkPlatformAccounts { sheet in try capture(sheet, in: directory, as: "platform-accounts") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-mcp-inventory") {
                try await interaction.checkMCPInventory { sheet in try capture(sheet, in: directory, as: "mcp-inventory") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-command-notifications") {
                try await interaction.checkCommandNotifications()
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-restore-seed") {
                try await interaction.seedShellWorkspace()
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-look-file") {
                try await interaction.checkLookFile { target, name in try capture(target, in: directory, as: name) }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-workspace-export") {
                try await interaction.checkWorkspaceExport { sheet in try capture(sheet, in: directory, as: "workspace-export") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-diagnostics") {
                try await interaction.checkDiagnostics { sheet in try capture(sheet, in: directory, as: "workspace-diagnostics") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-agent-roster") {
                try await interaction.checkAgentRoster { sheet in try capture(sheet, in: directory, as: "agent-roster") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-channels") {
                try await interaction.checkChannels { sheet in try capture(sheet, in: directory, as: "project-channels") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-approvals") {
                try await interaction.checkApprovals { sheet in try capture(sheet, in: directory, as: "approvals") }
            }
            let checkManagedRun = ProcessInfo.processInfo.arguments.contains("--probe-managed-channel-run")
            let checkManagedEdit = ProcessInfo.processInfo.arguments.contains("--probe-managed-channel-edit")
            let checkCoordination = ProcessInfo.processInfo.arguments.contains("--probe-channel-coordination")
            if ProcessInfo.processInfo.arguments.contains("--probe-agent-worktrees") || checkManagedRun || checkManagedEdit || checkCoordination {
                let captureRun: (approval: (NSWindow) throws -> Void, history: (NSWindow) throws -> Void, usage: (NSWindow) throws -> Void)? = checkManagedRun
                    ? ({ sheet in try capture(sheet, in: directory, as: "managed-run-approval") },
                       { sheet in try capture(sheet, in: directory, as: "channel-run-history") },
                       { sheet in try capture(sheet, in: directory, as: "daily-usage-history") }) : nil
                let captureEdit: (approval: (NSWindow) throws -> Void, history: (NSWindow) throws -> Void)? = checkManagedEdit
                    ? ({ sheet in try capture(sheet, in: directory, as: "managed-edit-approval") },
                       { sheet in try capture(sheet, in: directory, as: "managed-edit-history") }) : nil
                try await interaction.checkAgentWorktrees(capture: { sheet in
                    try capture(sheet, in: directory, as: "agent-worktree-approval")
                }, captureManaged: captureRun, captureEdit: captureEdit,
                   captureCoordination: checkCoordination ? { sheet, name in try capture(sheet, in: directory, as: name) } : nil)
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-live-codex-edit") {
                try await interaction.checkLiveCodexEdit()
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-install-helper") {
                try await interaction.checkInstallHelper { sheet in try capture(sheet, in: directory, as: "cli-install-approval") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-quick-terminal") {
                var shots = ["quick-terminal", "quick-terminal-paste-confirmation"]
                try await interaction.checkQuickTerminal { panel in
                    try capture(panel, in: directory, as: shots.isEmpty ? "quick-terminal-extra" : shots.removeFirst())
                }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-workspace-search") {
                try await interaction.checkWorkspaceSearch { sheet in try capture(sheet, in: directory, as: "workspace-search") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-project-timeline") {
                try await interaction.checkProjectTimeline { sheet in try capture(sheet, in: directory, as: "project-timeline") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-project-git-approval") {
                try await interaction.checkProjectGitApproval { sheet in try capture(sheet, in: directory, as: "project-git-approval") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-first-run") {
                try await interaction.checkFirstRun { sheet in try capture(sheet, in: directory, as: "foreloop-setup") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-mcp-auth") {
                try await interaction.checkMCPAuthentication { sheet in try capture(sheet, in: directory, as: "mcp-sign-in-approval") }
            }
            if checkSpaceOverview {
                try await interaction.checkSpaceOverview { try capture(window, in: directory, as: "space-overview") }
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-claude-turn-notifications") {
                try await interaction.checkClaudeTurnNotifications()
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-claude") {
                try await ClaudeLiveProbe(
                    model: model,
                    directory: directory,
                    trustEmptyScratch: ProcessInfo.processInfo.arguments.contains("--probe-claude-trust-empty")
                ).run()
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-codex") {
                try await probeCodex(in: directory, window: window)
            }
            if ProcessInfo.processInfo.arguments.contains("--probe-agent-launch") {
                try await probeAgentLaunch(in: directory, window: window)
            }
            finishProbe()
            // A probe must never linger. After a person used a probe window, terminate has been seen to do nothing,
            // leaving a lookalike window that can still start real CLIs. Exit if it hasn't quit within five seconds.
            try await Task.sleep(for: .seconds(5))
            FileHandle.standardError.write(Data("Foreloop probe finished but the app did not quit; exiting.\n".utf8))
            exit(EXIT_SUCCESS)
        } catch {
            model.clearHistoryRelay()
            FileHandle.standardError.write(Data("Foreloop probe failed: \(error.localizedDescription)\n".utf8))
            BuildVariant.finishProbePreferences()
            exit(EXIT_FAILURE)
        }
    }

    @MainActor
    private func verifyRestoredShellWorkspace(in directory: URL) async throws {
        guard model.activeSpaceID == "codex", model.activeSpace.terminalState == nil,
              let shell = model.spaces.first(where: { $0.id == "shell" }),
              let file = model.shellWorkspaceURL, let saved = ShellWorkspaceSnapshot.read(from: file),
              shell.tabs.map(\.id) == saved.tabs.map(\.id),
              shell.tabs.map(\.layout.paneIDs) == saved.tabs.map(\.layout.paneIDs),
              shell.activeTabID == saved.selectedTabID,
              shell.panes.count >= 3 && shell.tabs.count >= 2 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        model.selectSpace(id: "shell")
        guard let terminal = shell.terminalState,
              let window = NSApp.windows.first(where: \.isVisible) else { throw CocoaError(.fileReadCorruptFile) }
        let marker = directory.appendingPathComponent("restored-shell-directory.txt")
        let destination = "'" + marker.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        for _ in 0..<30 where terminal.surface == nil { try await Task.sleep(for: .milliseconds(100)) }
        guard terminal.paste(text: "pwd -P > \(destination)"), terminal.sendKey(.enter) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        for _ in 0..<30 where !FileManager.default.fileExists(atPath: marker.path) { try await Task.sleep(for: .milliseconds(100)) }
        let folder = try String(contentsOf: marker, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        guard URL(fileURLWithPath: folder).lastPathComponent == "Nested Directory",
              shell.activeTab?.layout.paneIDs.count == 2 else { throw CocoaError(.fileReadCorruptFile) }
        try capture(window, in: directory, as: "restored-shell-workspace")
        try "A second Foreloop process restored Shell tabs, the split layout, the selected pane and its live working directory. Codex was selected with no agent process started. The restored shell wrote its actual working directory for verification.\n"
            .write(to: directory.appendingPathComponent("shell-workspace-restore-report.txt"), atomically: true, encoding: .utf8)
    }

    @MainActor
    private func probeConsole(in directory: URL, shell: TerminalViewState, window: NSWindow) async throws {
        let fixture = directory.appendingPathComponent("console-\(UUID())", isDirectory: true)
        let worktree = fixture.appendingPathComponent("worktree", isDirectory: true)
        let metadata = fixture.appendingPathComponent("git-metadata", isDirectory: true)
        let head = metadata.appendingPathComponent("HEAD")
        try FileManager.default.createDirectory(at: worktree, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: metadata, withIntermediateDirectories: false)
        try "gitdir: ../git-metadata\n".write(to: worktree.appendingPathComponent(".git"), atomically: true, encoding: .utf8)
        try "ref: refs/heads/foreloop-review\n".write(to: head, atomically: true, encoding: .utf8)

        model.selectSpace(id: "shell")
        model.showThemeInspector = false
        model.showInlineMeters = false
        let space = model.activeSpace
        let escaped = "'" + worktree.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        guard shell.paste(text: "cd \(escaped)"), shell.sendKey(.enter) else {
            throw CocoaError(.fileWriteUnknown)
        }
        for _ in 0..<30 where space.reportedDirectory != worktree.path {
            try await Task.sleep(for: .milliseconds(100))
        }
        guard space.reportedDirectory == worktree.path, space.terminalStatus == .open,
              TerminalBranch.head(in: worktree.path, launchedIn: directory.path)?.path == head.path,
              TerminalBranch.read(head) == "foreloop-review" else {
            throw NSError(domain: "Foreloop console probe", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "The terminal did not report its changed directory and Git worktree."
            ])
        }

        model.selectLook(.midnightGlass)
        try await Task.sleep(for: .milliseconds(300))
        try capture(window, in: directory, as: "midnight-glass-console")
        try "ref: refs/heads/branch-changed\n".write(to: head, atomically: true, encoding: .utf8)
        guard TerminalBranch.read(head) == "branch-changed" else { throw CocoaError(.fileReadCorruptFile) }
        try await Task.sleep(for: .milliseconds(1150))
        try capture(window, in: directory, as: "midnight-glass-branch-changed")

        model.selectSpace(id: "gemini")
        guard model.activeSpace.reportedDirectory == nil, !shell.isSurfaceVisible else { throw CocoaError(.fileReadCorruptFile) }
        model.selectSpace(id: "shell")
        guard model.activeSpace.reportedDirectory == worktree.path, model.activeSpace.terminalState === shell,
              shell.isSurfaceVisible else { throw CocoaError(.fileReadCorruptFile) }
        model.selectLook(.paperStudio)
        try await Task.sleep(for: .milliseconds(350))
        try capture(window, in: directory, as: "paper-studio-console")

        let report = "Shell cd reported the new directory. A linked worktree HEAD and its branch change resolved. Switching Spaces preserved the Shell surface and directory.\n"
        try report.write(to: directory.appendingPathComponent("console-probe-report.txt"), atomically: true, encoding: .utf8)
    }

    @MainActor
    private func probeWorkstationDrawing(in directory: URL, window: NSWindow) async throws {
        try AccessibilityProbe(model: model, window: window, directory: directory).checkContrast()
        model.selectLayout(.workstation)
        model.selectSpace(id: SpaceBar.permanentID)
        model.showSidebar = true
        model.showThemeInspector = false
        model.showInlineMeters = false
        guard let terminal = model.activeSpace.terminalState, let view = terminal.attachedPlatformView,
              terminal.paste(text: "clear"), terminal.sendKey(.enter) else {
            throw CocoaError(.fileReadUnknown)
        }
        try await Task.sleep(for: .milliseconds(120))
        guard terminal.paste(text: "git status --short --branch"), terminal.sendKey(.enter) else {
            throw CocoaError(.fileWriteUnknown)
        }
        var report: [String] = []
        for size in [NSSize(width: 1440, height: 900), WorkspaceView.minimumWindowSize] {
            window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
            guard window.frame.size == size else { throw TerminalInteractionProbe.Failure("Wrong Workstation window size") }
            for look in LookPreset.allCases {
                model.selectLook(look)
                try await Task.sleep(for: .milliseconds(350))
                guard await terminalShows(model.look.background, view: view, in: window),
                      model.activeSpace.terminalState === terminal,
                      let grid = terminal.surfaceSize, grid.columns > 0, grid.rows > 0 else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                let name = "drafting-\(look.rawValue)-\(Int(size.width))"
                try await verifyDrawingRulers(terminal: terminal, in: window, scene: name)
                try capture(window, in: directory, as: name)
                report.append("\(name) | \(grid.columns) columns, \(grid.rows) rows")
            }
        }
        // Give the working-session capture real repository output, then restore the short comparison scene.
        let desktop = NSSize(width: 1440, height: 900)
        window.setFrame(NSRect(origin: window.frame.origin, size: desktop), display: true)
        model.selectLook(.midnightGlass)
        try await verifyDrawingRulers(terminal: terminal, in: window, scene: "populated single pane")
        for command in ["export GIT_OPTIONAL_LOCKS=0", "clear", "git status --short --branch", "git --no-pager log -4 --oneline --stat=70,38,2 --no-color", "git --no-pager diff --stat"] {
            guard terminal.paste(text: command), terminal.sendKey(.enter) else {
                throw TerminalInteractionProbe.Failure("Could not send the read-only repository commands")
            }
            try await Task.sleep(for: .milliseconds(120))
        }
        guard let reader = view as? ForeloopTerminalView else { throw CocoaError(.fileReadUnknown) }
        var hasRepositoryOutput = false
        for _ in 0..<30 {
            let lines = reader.screenRows?()?.rows ?? []
            let history = lines.contains { $0.range(of: #"^\s*[0-9a-f]{7,40}\s"#, options: .regularExpression) != nil }
            let empty = lines.contains { $0.contains("No commits yet") || $0.contains("does not have any commits yet") }
            hasRepositoryOutput = (history || empty) && lines.contains { $0.contains("diff --stat") }
            if hasRepositoryOutput { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard hasRepositoryOutput else { throw TerminalInteractionProbe.Failure("The repository fixture did not render in the terminal") }
        try capture(window, in: directory, as: "drafting-single-project-1440")
        report.append("drafting-single-project-1440 | real repository status, commit history and file statistics in the retained terminal")
        for command in ["clear", "git status --short --branch"] {
            guard terminal.paste(text: command), terminal.sendKey(.enter) else { throw CocoaError(.fileWriteUnknown) }
            try await Task.sleep(for: .milliseconds(120))
        }
        window.setFrame(NSRect(origin: window.frame.origin, size: WorkspaceView.minimumWindowSize), display: true)
        try await verifyDrawingRulers(terminal: terminal, in: window, scene: "restored minimum comparison")
        guard let openWidth = terminal.surfaceSize?.columns, let original = model.activeSpace.activePane else {
            throw CocoaError(.fileReadUnknown)
        }
        model.toggleInstruments()
        try await Task.sleep(for: .milliseconds(350))
        guard let closedWidth = terminal.surfaceSize?.columns, closedWidth > openWidth else {
            throw CocoaError(.fileReadCorruptFile)
        }
        model.selectLook(.midnightGlass)
        try await verifyDrawingRulers(terminal: terminal, in: window, scene: "single, Instruments hidden")

        model.splitPane(.right)
        guard let right = model.activeSpace.activePane, right.id != original.id else {
            throw TerminalInteractionProbe.Failure("Could not create the right fixture pane")
        }
        try await verifyDrawingRulers(terminal: right.state, in: window, scene: "right split")
        guard let secondWidth = right.state.surfaceSize?.columns, secondWidth < closedWidth else {
            throw TerminalInteractionProbe.Failure("Splitting did not narrow the active terminal")
        }
        model.focusPane(original.id)
        try await verifyDrawingRulers(terminal: terminal, in: window, scene: "left split")
        try capture(window, in: directory, as: "drafting-split")

        model.focusPane(right.id)
        model.splitPane(.below)
        guard let below = model.activeSpace.activePane, below.id != right.id else {
            throw TerminalInteractionProbe.Failure("Could not create the lower fixture pane")
        }
        func spokenGrid(for pane: TerminalPane) throws -> String {
            guard let tab = model.activeSpace.activeTab, let size = pane.state.surfaceSize,
                  let index = [original.id, right.id, below.id].firstIndex(of: pane.id) else {
                throw TerminalInteractionProbe.Failure("The fixture pane has no grid or ordinal")
            }
            let expected = "Pane \(index + 1) of 3, \(size.columns) columns, \(size.rows) rows"
            guard TerminalProjection.spokenGrid(for: tab, grid: size) == expected else {
                throw TerminalInteractionProbe.Failure("Wrong selected pane ordinal or grid, expected \(expected)")
            }
            return expected
        }
        for size in [WorkspaceView.minimumWindowSize, NSSize(width: 1440, height: 900)] {
            window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
            guard window.frame.size == size else { throw TerminalInteractionProbe.Failure("Wrong split window size") }
            for (name, pane) in [("lower-right", below), ("upper-right", right), ("left", original)] {
                model.focusPane(pane.id)
                let scene = "drafting-\(Int(size.width))-\(name)"
                try await verifyDrawingRulers(terminal: pane.state, in: window, scene: scene)
                _ = try spokenGrid(for: pane)
                try capture(window, in: directory, as: scene)
                report.append("\(scene) | both ruler endpoints and values match this native pane within 1 pt")
            }
        }
        model.toggleInstruments()
        guard model.showSidebar, !model.showThemeInspector else { throw TerminalInteractionProbe.Failure("Instruments did not reopen") }
        for size in [desktop, WorkspaceView.minimumWindowSize] {
            window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
            guard window.frame.size == size else { throw TerminalInteractionProbe.Failure("Wrong diagram window size") }
            for (name, pane) in [("lower-right", below), ("left", original)] {
                model.focusPane(pane.id)
                let scene = "drafting-diagram-\(Int(size.width))-\(name)"
                guard model.activeSpace.activeTab?.selectedPaneID == pane.id, pane.state.surface != nil else {
                    throw TerminalInteractionProbe.Failure("The diagram tab did not select its fixture pane")
                }
                try await verifyDrawingRulers(terminal: pane.state, in: window, scene: scene)
                let expected = try spokenGrid(for: pane)
                func readout(in view: NSView) -> String? {
                    if view.accessibilityLabel() == "Focused terminal grid", view.accessibilityRole() == .staticText {
                        return view.accessibilityValue() as? String
                    }
                    return view.subviews.lazy.compactMap(readout(in:)).first
                }
                guard let content = window.contentView, readout(in: content) == expected else {
                    throw TerminalInteractionProbe.Failure("The Instruments diagram did not expose \(expected)")
                }
                report.append("\(scene) | native accessibility readout: \(expected)")
                try capture(window, in: directory, as: scene)
                report.append("\(scene) | Instruments visible, diagram tab focused, both native rulers match the selected terminal within 1 pt")
            }
        }
        guard model.activeSpace.terminalState === terminal, terminal.surface != nil else {
            throw TerminalInteractionProbe.Failure("Split focus did not return to the original terminal")
        }
        report.append("Retained the original PTY across all Looks. Hiding Instruments widened its grid from \(openWidth) to \(closedWidth). Splitting produced a \(secondWidth)-column second pane. Focus returned to the original pane.")
        try report.joined(separator: "\n").write(to: directory.appendingPathComponent("drafting-report.txt"), atomically: true, encoding: .utf8)
    }

    /// Compare the drawing that AppKit actually rendered with the Ghostty NSView, independently of SwiftUI anchors.
    @MainActor
    private func verifyDrawingRulers(terminal: TerminalViewState, in window: NSWindow, scene: String) async throws {
        func rulers(in view: NSView) -> [DrawingRulerView] {
            if let ruler = view as? DrawingRulerView, !ruler.isHiddenOrHasHiddenAncestor { return [ruler] }
            return view.subviews.flatMap { rulers(in: $0) }
        }
        var detail = "waiting for native rulers or terminal"
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(75))
            guard model.activeSpace.terminalState === terminal else {
                detail = "the selected pane changed"
                continue
            }
            guard let content = window.contentView, let view = terminal.attachedPlatformView,
                  let size = terminal.surfaceSize else {
                detail = "pane selected but its native view or grid was unavailable"
                continue
            }
            let marks = rulers(in: content)
            guard let columns = marks.first(where: { $0.axis == .horizontal }),
                  let rows = marks.first(where: { $0.axis == .vertical }) else {
                detail = "found \(marks.count) native rulers"
                continue
            }
            let horizontal = columns.convert(columns.bounds, to: nil)
            let vertical = rows.convert(rows.bounds, to: nil)
            let pane = view.convert(view.bounds, to: nil)
            detail = "pane \(pane), horizontal \(horizontal) (\(columns.count)), vertical \(vertical) (\(rows.count))"
            if pane.width > 0, pane.height > 0, columns.count == Int(size.columns), rows.count == Int(size.rows),
               abs(horizontal.minX - pane.minX) <= 1, abs(horizontal.maxX - pane.maxX) <= 1,
               abs(vertical.minY - pane.minY) <= 1, abs(vertical.maxY - pane.maxY) <= 1,
               horizontal.midY > pane.maxY, vertical.midX < pane.minX { return }
        }
        throw TerminalInteractionProbe.Failure("Ruler registration failed in \(scene): \(detail)")
    }

    @MainActor
    private func probeWorkstation(in directory: URL, window: NSWindow) async throws {
        guard let index = model.spaces.firstIndex(where: { $0.id == "codex" }) else {
            throw CocoaError(.fileReadUnknown)
        }
        model.spaces[index] = SpaceRuntime(definition: model.spaces[index].definition,
                                           resolution: CLIResolution(binaryPath: "/bin/zsh"))
        model.selectSpace(id: "codex")
        model.showSidebar = true
        model.showThemeInspector = false
        model.showInlineMeters = true
        model.selectLook(.midnightGlass)
        model.startSpace(id: "codex", overrideArguments: ["-f"])
        let space = model.activeSpace
        for _ in 0..<30 where space.terminalStatus != .open {
            try await Task.sleep(for: .milliseconds(100))
        }
        try await Task.sleep(for: .milliseconds(350))
        guard let terminal = space.terminalState, space.terminalStatus == .open,
              terminal.paste(text: "git status --short --branch --untracked-files=no; printf '\\n'; git log -4 --oneline --no-color"),
              terminal.sendKey(.enter) else { throw CocoaError(.fileReadUnknown) }
        try await Task.sleep(for: .milliseconds(450))
        try capture(window, in: directory, as: "midnight-glass-workstation")

        guard let instrumentColumns = terminal.surfaceSize?.columns else { throw CocoaError(.fileReadUnknown) }
        model.toggleInstruments()
        for _ in 0..<20 where (terminal.surfaceSize?.columns ?? 0) <= instrumentColumns {
            try await Task.sleep(for: .milliseconds(100))
        }
        guard !model.showSidebar, model.activeSpace.terminalState === terminal,
              (terminal.surfaceSize?.columns ?? 0) > instrumentColumns else {
            throw CocoaError(.fileReadCorruptFile)
        }
        model.toggleInstruments()
        model.selectLook(.paperStudio)
        try await Task.sleep(for: .milliseconds(300))
        try capture(window, in: directory, as: "paper-studio-workstation")
        try "The active zsh grid widened when Instruments closed and its PTY was retained. Both Looks rendered local output alongside sample meters.\n"
            .write(to: directory.appendingPathComponent("workstation-probe-report.txt"), atomically: true, encoding: .utf8)
    }

    @MainActor
    /// The Bins lids' motion (#98, #105), on Housing + Bins: held frames showing the selected lid open beside a
    /// flapping neighbour, the outer right bin open beside a flapping neighbour, a prompt half fallen, half-open lids,
    /// Reduce Motion, and live prompt shut / turn-end reopen; plus a daily-window (~2310 by 1300) capture.
    private func probeSeveranceLids(_ name: String, window: NSWindow, in directory: URL,
                                    _ observations: inout [String]) async throws {
        let shell = model.activeSpace
        let barSpaces = model.barSpaces
        let neighbour = barSpaces.dropFirst().first
        let outerRight = barSpaces.last
        let outerRightNeighbour = barSpaces.count >= 2 ? barSpaces[barSpaces.count - 2] : nil
        let waiting = [neighbour, model.spaces.first(where: { $0.id == "grok" })].compactMap { $0 }
        for space in waiting { space.attention = space.id == neighbour?.id ? .approval : .question }
        defer {
            SeveranceBinLid.probe = nil
            for space in model.spaces { space.attention = nil }
            if model.activeSpaceID != shell.id { model.selectSpace(id: shell.id) }
        }
        let frames: [(String, SeveranceBinLid.ProbeFrame)] = [
            ("open-pair", .init(flapping: 1, selected: 1, fall: nil)),
            ("fall", .init(flapping: 1, selected: 1, fall: 0.5)),
            ("half", .init(flapping: 0.5, selected: 0.5, fall: nil)),
            ("reduced", .init(flapping: 1, selected: 0, fall: nil, reduced: true)),
        ]
        for (label, frame) in frames {
            SeveranceBinLid.probe = frame
            // The held frame is static, so each Space is told to redraw its lid.
            for space in model.spaces { space.objectWillChange.send() }
            try await Task.sleep(for: .milliseconds(350))
            try capture(window, in: directory, as: name + "-lid-" + label)
        }
        if let outerRight, outerRight.id != shell.id {
            for space in model.spaces { space.attention = nil }
            outerRightNeighbour?.attention = .approval
            model.selectSpace(id: outerRight.id)
            SeveranceBinLid.probe = .init(flapping: 1, selected: 1, fall: nil)
            for space in model.spaces { space.objectWillChange.send() }
            try await Task.sleep(for: .milliseconds(400))
            try capture(window, in: directory, as: name + "-lid-outer-right")
            // Daily window (~2310 by 1300, #105): open neighbour pair and outer bins at Elvis's daily size.
            let savedSize = window.contentLayoutRect.size
            window.setContentSize(NSSize(width: 2310, height: 1300))
            try await Task.sleep(for: .milliseconds(400))
            let dailySize = window.contentLayoutRect.size
            try capture(window, in: directory, as: name + "-daily-outer-right")
            for space in model.spaces { space.attention = nil }
            neighbour?.attention = .approval
            model.selectSpace(id: shell.id)
            for space in model.spaces { space.objectWillChange.send() }
            try await Task.sleep(for: .milliseconds(400))
            try capture(window, in: directory, as: name + "-daily-open-pair")
            window.setContentSize(savedSize)
            try await Task.sleep(for: .milliseconds(350))
            observations.append("\(name) | daily capture at \(Int(dailySize.width)) by \(Int(dailySize.height))")
        }
        SeveranceBinLid.probe = nil
        for space in model.spaces { space.attention = nil }
        for space in waiting { space.attention = space.id == neighbour?.id ? .approval : .question }
        let pane = UUID()
        shell.beginTurn(in: pane)
        try await Task.sleep(for: .milliseconds(600))
        try capture(window, in: directory, as: name + "-lid-working")
        shell.endTurn(in: pane)
        try await Task.sleep(for: .milliseconds(500))
        try capture(window, in: directory, as: name + "-lid-your-turn")
        guard !shell.turnInProgress, shell.promptsSent > 0 else { throw CocoaError(.fileReadCorruptFile) }
        observations.append("\(name) | Bins lids: open-pair, fall, half, reduced, outer-right, daily, working and your-turn captured")
    }

    /// `--probe-layout-icons` (D-054): verifies each bundled glyph and captures the icon styles on live surfaces.
    private func probeLayoutIcons(in directory: URL, window: NSWindow) async throws {
        let originalLook = model.look
        let originalCategory = model.lookCategory
        let originalSidebar = model.showSidebar
        let originalInspector = model.showThemeInspector
        defer {
            model.look = originalLook
            model.lookCategory = originalCategory
            model.showSidebar = originalSidebar
            model.showThemeInspector = originalInspector
        }
        var observations: [String] = []
        for pack in CapsaGlyph.Pack.allCases {
            for iconStyle in pack.variants {
                let bundled = CapsaGlyph.images(pack, iconStyle)
                let missing = WorkspaceIcon.allCases.filter { bundled[$0] == nil }
                guard missing.isEmpty else {
                    throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey:
                        "Missing icons in \(pack.rawValue)/\(iconStyle.rawValue): \(missing.map(\.rawValue))"])
                }
                observations.append("\(pack.rawValue)/\(iconStyle.rawValue): \(bundled.count) bundled, all \(WorkspaceIcon.allCases.count) resolved")
            }
        }
        window.setContentSize(NSSize(width: 1440, height: 900))
        model.selectLook(.midnightGlass)
        model.look.icons = .automatic
        model.showSidebar = true
        model.showThemeInspector = false
        for (layout, prefix) in [(WorkspaceLayout.severance, "sev"), (WorkspaceLayout.silo, "silo")] {
            model.selectLayout(layout)
            model.workspaceSheet = nil
            try await Task.sleep(for: .milliseconds(450))
            try capture(window, in: directory, as: "icons-\(prefix)-desktop")

            model.lookCategory = .icons
            model.showThemeInspector = true
            for variant in [WorkspaceLook.IconStyle.duotone, .line, .solid] {
                model.look.icons = variant
                try await Task.sleep(for: .milliseconds(300))
                try capture(window, in: directory, as: "icons-\(prefix)-looks-\(variant.rawValue)")
            }
            model.look.icons = .automatic
            model.showThemeInspector = false
            model.openCommandPalette()
            try await Task.sleep(for: .milliseconds(400))
            try capture(window, in: directory, as: "icons-\(prefix)-command-palette")
            model.workspaceSheet = nil

            model.showApprovals()
            try await Task.sleep(for: .milliseconds(400))
            guard model.approvals.isEmpty, model.openWindows.last == .approvals else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey:
                    "The empty Approvals capture requires an open panel and zero decisions."])
            }
            try capture(window, in: directory, as: "icons-\(prefix)-approvals-empty")
            observations.append("\(layout.name): empty Approvals panel captured with zero decisions")
            model.closeFloatingWindow(.approvals)

            model.workspaceSheet = .history
            try await Task.sleep(for: .milliseconds(400))
            try capture(window, in: directory, as: "icons-\(prefix)-history-empty")

            model.workspaceSheet = nil
            model.showExploreAgents()
            try await Task.sleep(for: .milliseconds(400))
            try capture(window, in: directory, as: "icons-\(prefix)-explore-agents")

            model.closeFloatingWindow(.exploreAgents)
            try await Task.sleep(for: .milliseconds(250))
        }
        try (observations.joined(separator: "\n") + "\n")
            .write(to: directory.appendingPathComponent("layout-icons-report.txt"), atomically: true, encoding: .utf8)
    }

    /// Use -AppleLanguages '(fr)' (or es, zh-Hans, en) on a disposable test launch.
    private func probeLanguage(in directory: URL, window: NSWindow) async throws {
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        let commands: [WorkspaceCommand] = [.newTab, .commandPalette, .settings]
        model.refreshShortcutMenuItems()
        let items = NSApp.mainMenu?.items.compactMap(\.submenu).flatMap(\.items) ?? []
        for command in commands {
            guard items.contains(where: { item in
                item.title.trimmingCharacters(in: CharacterSet(charactersIn: "…")) == command.title &&
                    item.keyEquivalent == model.shortcut(command).key
            }) else {
                throw CocoaError(.fileReadUnknown, userInfo: [NSLocalizedDescriptionKey: "Shortcut missing for " + command.title])
            }
        }
        guard let terminal = model.activeSpace.terminalState, let surface = terminal.surface else {
            throw CocoaError(.fileReadUnknown)
        }
        for layout in WorkspaceLayout.allCases {
            model.selectLayout(layout)
            for width in [1440, 1024] {
                let size = NSSize(width: width, height: width == 1440 ? 900 : 680)
                window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
                try await Task.sleep(for: .milliseconds(450))
                let name = language + "-" + layout.rawValue + "-" + String(width)
                try capture(window, in: directory, as: name)
                model.openFloatingWindow(.settings)
                try await Task.sleep(for: .milliseconds(420))
                try capture(window, in: directory, as: name + "-settings")
                model.closeFloatingWindow(.settings)
                try await Task.sleep(for: .milliseconds(200))
                guard terminal.surface === surface else { throw CocoaError(.fileReadUnknown) }
            }
        }
        try ([language] + commands.map(\.title)).joined(separator: "\n")
            .write(to: directory.appendingPathComponent("language.txt"), atomically: true, encoding: .utf8)
    }

    private func probeLayouts(in directory: URL, window: NSWindow) async throws {
        // On the Shell Space, whichever Space an earlier probe left showing.
        if model.activeSpaceID != SpaceBar.permanentID {
            model.selectSpace(id: SpaceBar.permanentID)
            try await Task.sleep(for: .milliseconds(400))
        }
        let space = model.activeSpace
        guard let terminal = space.terminalState,
              let platformView = terminal.attachedPlatformView,
              let surface = terminal.surface,
              terminal.paste(text: "foreloop_layout_pid=$$"), terminal.sendKey(.enter) else {
            throw CocoaError(.fileReadUnknown)
        }
        var observations: [String] = []
        // The Shell Space's meter is this Mac's memory in every layout, and agrees with a fresh read.
        guard space.id == SpaceBar.permanentID, let memory = model.activeMemory, let fresh = SystemMemory.read(),
              abs(memory.usedPercent - fresh.usedPercent) < 5, model.spaceMeter(for: space.id)?.kind == .memory else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [
                NSLocalizedDescriptionKey: "The Shell Space doesn't show this Mac's memory."
            ])
        }
        let memoryLine = "Shell meter | \(memory.spoken) | fresh read \(fresh.spoken)"
        let sizes = [NSSize(width: 1440, height: 900), WorkspaceView.minimumWindowSize]
        let cases = sizes.flatMap { size in LookPreset.allCases.map { (size, $0) } }
        for (size, preset) in cases {
            let isMinimum = size == WorkspaceView.minimumWindowSize
            model.selectLook(preset)
            for layout in WorkspaceLayout.allCases {
                model.selectLayout(layout)
                window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
                try await Task.sleep(for: .milliseconds(300))
                let name = "\(layout.rawValue)-\(preset.rawValue)" + (isMinimum ? "-minimum" : "-desktop")
                guard let frameView = window.contentView?.superview, frameView.bounds.size == size else {
                    throw CocoaError(.validationMultipleErrors, userInfo: [NSLocalizedDescriptionKey:
                        "\(name) requested \(size) but captured \(window.frame.size)."])
                }
                // Severance and Silo render clear terminals over glowing CRT glass, so wait for text in the screen's ink.
                let repainted = switch layout {
                case .severance: await terminalShowsText(SeverancePalette.ink, view: platformView, in: window)
                case .silo: await terminalShowsText(SiloPalette.tokens(for: model.siloTheme).ink, view: platformView, in: window)
                // Roadster's terminal is the car's black in every Look (D-043), not the Look's background.
                case .roadster: await terminalShows(PilotTones.roadster.terminal, view: platformView, in: window)
                case .workstation: await terminalShows(model.look.background, view: platformView, in: window)
                }
                if !repainted {
                    observations.append("\(name) | terminal repaint not confirmed within 4 seconds")
                }
                if layout == .severance || layout == .silo {
                    // The glass overlay lies above the terminal; a click on the terminal must still reach it.
                    let frame = platformView.convert(platformView.bounds, to: nil)
                    guard let content = window.contentView, let frameView = content.superview,
                          let hit = content.hitTest(frameView.convert(NSPoint(x: frame.midX, y: frame.midY), from: nil)),
                          hit === platformView || hit.isDescendant(of: platformView) else {
                        throw CocoaError(.fileReadCorruptFile, userInfo: [
                            NSLocalizedDescriptionKey: "A click on the \(layout.name) terminal did not reach it in \(name)."
                        ])
                    }
                    observations.append("\(name) | a click on the terminal reaches it under the glass")
                }
                let savedLook = try WorkspaceLook.read(from: directory.appendingPathComponent("look.json"))
                guard model.activeSpaceID == space.id, model.activeSpace.terminalState === terminal,
                      terminal.attachedPlatformView === platformView, terminal.surface === surface,
                      platformView.window === window, terminal.isSurfaceVisible,
                      let grid = terminal.surfaceSize, grid.columns > 0, grid.rows > 0,
                      (savedLook.layout ?? .workstation) == layout else {
                    throw CocoaError(.fileReadCorruptFile, userInfo: [
                        NSLocalizedDescriptionKey: "The live terminal or saved layout changed unexpectedly in \(name)."
                    ])
                }
                try capture(window, in: directory, as: name)
                observations.append("\(name) | \(grid.columns) by \(grid.rows) characters at \(Int(size.width)) by \(Int(size.height)) pt")
                observations.append(try checkTitleBar(window, in: name))
                if layout == .severance {
                    let expanded = model.showInlineMeters
                    model.showInlineMeters = !expanded
                    try await Task.sleep(for: .milliseconds(250))
                    guard model.activeSpace.terminalState === terminal, terminal.isSurfaceVisible else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    try capture(window, in: directory, as: name + (expanded ? "-collapsed" : "-expanded"))
                    model.showInlineMeters = expanded
                    if preset == .midnightGlass && !isMinimum {
                        try await probeSeveranceLids(name, window: window, in: directory, &observations)
                    }
                    if preset == .midnightGlass && isMinimum {
                        // Minimum size with a neighbour flapping beside Shell, so lid clearance is checked there too.
                        let neighbour = model.barSpaces.dropFirst().first
                        neighbour?.attention = .approval
                        SeveranceBinLid.probe = .init(flapping: 1, selected: 1, fall: nil)
                        for space in model.spaces { space.objectWillChange.send() }
                        try await Task.sleep(for: .milliseconds(350))
                        try capture(window, in: directory, as: name + "-lid-open-pair")
                        SeveranceBinLid.probe = nil
                        neighbour?.attention = nil
                        for space in model.spaces { space.objectWillChange.send() }
                        try await Task.sleep(for: .milliseconds(200))
                    }
                    // The narrowest Space bar: Looks open beside the minimum window (#72).
                    if isMinimum {
                        model.showThemeInspector = true
                        try await Task.sleep(for: .milliseconds(300))
                        guard model.activeSpace.terminalState === terminal, terminal.isSurfaceVisible else {
                            throw CocoaError(.fileReadCorruptFile)
                        }
                        try capture(window, in: directory, as: name + "-with-looks")
                        model.showThemeInspector = false
                    }
                }
            }
        }
        let proof = directory.appendingPathComponent("layout-pty-\(UUID()).txt")
        let quotedPath = "'" + proof.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        guard terminal.paste(text: "[ \"$foreloop_layout_pid\" = \"$$\" ] && printf retained > \(quotedPath)"),
              terminal.sendKey(.enter) else { throw CocoaError(.fileWriteUnknown) }
        for _ in 0..<20 where !FileManager.default.fileExists(atPath: proof.path) {
            try await Task.sleep(for: .milliseconds(100))
        }
        guard try String(contentsOf: proof, encoding: .utf8) == "retained" else {
            throw CocoaError(.fileReadCorruptFile)
        }
        model.selectLayout(.workstation)
        model.selectLook(.midnightGlass)
        let previousCompact = model.look.compactTitleBar
        for compact in [true, false] {
            model.look.compactTitleBar = compact
            try await Task.sleep(for: .milliseconds(300))
            let name = compact ? "traffic-lights-compact" : "traffic-lights-regular"
            observations.append(try checkTitleBar(window, in: name))
            try capture(window, in: directory, as: name)
        }
        model.look.compactTitleBar = previousCompact
        window.setContentSize(NSSize(width: 1440, height: 900))
        observations.append("The selected Space, AppKit view, libghostty surface and zsh PID survived every layout and Look change.")
        observations.insert(memoryLine, at: 0)
        try observations.joined(separator: "\n").write(to: directory.appendingPathComponent("layout-probe-report.txt"),
                                                       atomically: true, encoding: .utf8)
    }

    /// The traffic lights sit where `WindowLights` puts them, macOS's own place in a window with a toolbar, and a click
    /// on the title row still reaches the layout's controls through the taller title bar macOS keeps over the window.
    @MainActor
    private func checkTitleBar(_ window: NSWindow, in name: String) throws -> String {
        guard let close = window.standardWindowButton(.closeButton), let frameView = window.contentView?.superview,
              let content = window.contentView else { throw CocoaError(.fileReadUnknown) }
        let inset = WindowLights.inset(compact: model.look.compactTitleBar == true)
        let height = frameView.bounds.height
        let lights = close.convert(close.bounds, to: nil)
        let top = height - lights.maxY
        guard abs(lights.minX - inset.left) < 0.5, abs(top - inset.top) < 0.5 else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey:
                "In \(name) the close button is \(lights.minX) in and \(top) down, not \(inset.left) and \(inset.top)."])
        }
        let kinds: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        var buttonFrames: [NSRect] = []
        for kind in kinds {
            guard let button = window.standardWindowButton(kind) else { throw CocoaError(.fileReadUnknown) }
            let bounds = button.convert(button.bounds, to: frameView)
            let point = NSPoint(x: bounds.midX, y: bounds.midY)
            guard let hit = frameView.hitTest(point), hit === button || hit.isDescendant(of: button) else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey:
                    "In \(name) window button \(kind.rawValue) did not own its centre hit target."])
            }
            buttonFrames.append(bounds)
        }
        let firstGap = buttonFrames[1].minX - buttonFrames[0].maxX
        let secondGap = buttonFrames[2].minX - buttonFrames[1].maxX
        guard firstGap > 0, abs(secondGap - firstGap) < 0.5 else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey:
                "In \(name) the two traffic light gaps are \(firstGap) and \(secondGap) pt."])
        }
        // Where the last control on the title row sits, near the window's right edge, on the lights' centre line.
        let point = NSPoint(x: frameView.bounds.width - 60, y: height - top - lights.height / 2)
        guard let hit = frameView.hitTest(point), hit.isDescendant(of: content) else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey:
                "In \(name) a click on the title row's right end reached the title bar, not the layout."])
        }
        return "\(name) | traffic lights \(Int(lights.minX)) pt in and \(Int(top)) pt down, \(firstGap) pt gaps, three distinct hit targets | title row reaches the layout"
    }

    @MainActor
    private func probeNarrowWorkspace(in directory: URL, window: NSWindow) async throws {
        model.selectSpace(id: "shell")
        model.showThemeInspector = true
        model.showSidebar = true
        model.showInlineMeters = true
        model.lookCategory = .palette
        model.expandedLookColor = "Terminal background"
        let previousFrame = window.frame
        let minimum = WorkspaceView.minimumWindowSize
        window.setFrame(NSRect(x: previousFrame.minX, y: previousFrame.maxY - minimum.height,
                               width: minimum.width, height: minimum.height), display: true)
        for preset in [LookPreset.midnightGlass, .paperStudio] {
            model.selectLook(preset)
            try await Task.sleep(for: .milliseconds(300))
            guard let grid = model.activeSpace.terminalState?.surfaceSize, grid.columns > 0, grid.rows > 0 else {
                throw CocoaError(.fileReadUnknown)
            }
            try capture(window, in: directory, as: "\(preset.rawValue)-minimum-with-looks")
        }
        model.showSidebar = false
        try await Task.sleep(for: .milliseconds(300))
        try capture(window, in: directory, as: "paperStudio-minimum-collapsed-sidebar")
        if usesQuotaFixture {
            model.showSidebar = true
            model.selectSpace(id: "codex")
            try await Task.sleep(for: .milliseconds(300))
            try capture(window, in: directory, as: "paperStudio-minimum-with-quota")
        }
        model.selectSpace(id: "openclaw")
        try await Task.sleep(for: .milliseconds(350))
        try capture(window, in: directory, as: "paperStudio-minimum-last-space")
    }

    @MainActor
    private func probeContext(in directory: URL, window: NSWindow) async throws {
        model.selectSpace(id: "claude")
        model.useClaudeContext = true
        let settings = try model.prepareClaudeContext()
        defer { model.clearClaudeContext() }
        let flags = try JSONDecoder().decode([String: [String: String]].self, from: Data(settings.utf8))
        guard let command = flags["statusLine"]?["command"], model.activeContext == nil else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let now = Date.now.timeIntervalSince1970
        let fixture = """
        {"context_window":{"used_percentage":42.5},"session_id":"local-fixture","rate_limits":{
        "five_hour":{"used_percentage":31,"resets_at":\(now + 3600)},
        "seven_day":{"used_percentage":48,"resets_at":\(now + 604800)}}}
        """
        try await Self.sendContextFixture(fixture, to: command)
        model.refreshClaudeContext()
        guard model.activeContext?.usedPercent == 42.5, model.activeUsage?.quotaPercent == 31,
              model.activeUsage?.secondary?.quotaPercent == 48, model.activeMeterSource == "Claude status line" else {
            throw CocoaError(.fileReadCorruptFile)
        }
        model.showInlineMeters = true
        model.selectLook(.midnightGlass)
        try await Task.sleep(for: .milliseconds(300))
        try capture(window, in: directory, as: "midnight-glass-context-fixture")
        model.selectLook(.paperStudio)
        try await Task.sleep(for: .milliseconds(300))
        try capture(window, in: directory, as: "paper-studio-context-fixture")
        model.selectSpace(id: "shell")
        guard model.activeUsage == nil, model.activeContext == nil else { throw CocoaError(.fileReadCorruptFile) }
        if usesQuotaFixture {
            guard model.usage(for: "claude")?.headroom(at: .now) == 52, model.usage(for: "codex")?.headroom(at: .now) == 27 else {
                throw CocoaError(.fileReadCorruptFile)
            }
            model.showProjectHandoff()
            try await Task.sleep(for: .milliseconds(350))
            guard let sheet = window.openModal else { throw CocoaError(.fileReadUnknown) }
            try capture(sheet, in: directory, as: "handoff-headroom")
            model.workspaceSheet = nil
            try await Task.sleep(for: .milliseconds(250))
        }
        model.selectSpace(id: "codex")
        guard model.activeContext == nil, model.activeUsage == model.usage(for: "codex") else { throw CocoaError(.fileReadCorruptFile) }
        model.selectSpace(id: "claude")
        try await Self.sendContextFixture(#"{"context_window":{"used_percentage":null}}"#, to: command)
        model.refreshClaudeContext()
        guard let latest = model.activeContext, latest.usedPercent == nil, model.activeUsage == nil else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let own = try await probeOwnStatusLine(command: command)
        try ("Claude's status-line command delivered the documented context and two quota windows through the native session relay. Shell and Codex kept their own meter states, and a null update cleared Claude's readings. No Claude process or model turn ran.\n" + own)
            .write(to: directory.appendingPathComponent("context-probe-report.txt"), atomically: true, encoding: .utf8)
    }

    /// "Show both" (#61): Foreloop's status-line command runs the person's own status line, here a fixture in a fixture
    /// Claude config folder, and still reads the meters. No real settings file is read or written.
    @MainActor
    private func probeOwnStatusLine(command: String) async throws -> String {
        // Outside any repository, so the lookup can only find the fixture's own settings.
        let fixture = URL.temporaryDirectory.appending(path: "Foreloop-own-status-line-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: fixture) }
        let project = fixture.appending(path: "project")
        let userSettings = fixture.appending(path: "config/settings.json")
        let pidFile = fixture.appending(path: "own-child.pid")
        func session(_ percent: Int) -> String {
            #"{"context_window":{"used_percentage":\#(percent)},"workspace":{"project_dir":"\#(project.path)"}}"#
        }
        func ownLine(_ line: String, in file: URL) throws {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: ["statusLine": ["type": "command", "command": line]]).write(to: file)
        }
        func reading(_ percent: Double) -> Bool {
            model.refreshClaudeContext()
            return model.activeContext?.usedPercent == percent
        }
        func childStopped() async throws -> Bool {
            let text = try String(contentsOf: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let child = pid_t(text) else { return false }
            for _ in 0..<40 {
                if kill(child, 0) == -1, errno == ESRCH { return true }
                try await Task.sleep(for: .milliseconds(50))
            }
            return false
        }
        let text = { (data: Data) in String(decoding: data, as: UTF8.self) }

        // No status line of their own: Foreloop's prints nothing, as before.
        var run = try await Self.runClaudeCommand(command, input: session(11), settings: fixture)
        guard run.status == 0, run.output.isEmpty, reading(11) else { throw CocoaError(.fileReadCorruptFile) }

        // Their own line gets the same input and environment, and what it prints is what Claude Code shows.
        try ownLine(#"printf 'own line, %s bytes, %s columns\n' "$(wc -c | tr -d ' ')" "$COLUMNS""#, in: userSettings)
        let input = session(22)
        run = try await Self.runClaudeCommand(command, input: input, settings: fixture)
        let printed = text(run.output)
        guard run.status == 0, printed == "own line, \(input.utf8.count) bytes, 96 columns\n", reading(22) else {
            throw CocoaError(.fileReadCorruptFile)
        }

        // The project's line outranks the user's, as in Claude Code.
        try ownLine("echo project line", in: project.appending(path: ".claude/settings.json"))
        run = try await Self.runClaudeCommand(command, input: session(27), settings: fixture)
        guard run.status == 0, text(run.output) == "project line\n", reading(27) else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.removeItem(at: project.appending(path: ".claude"))

        // A failing line of theirs leaves the line blank, and the reading still arrives.
        try ownLine("echo broken; exit 2", in: userSettings)
        run = try await Self.runClaudeCommand(command, input: session(30), settings: fixture)
        guard run.status != 0, run.output.isEmpty, reading(30) else { throw CocoaError(.fileReadCorruptFile) }

        // A hanging line of theirs: the reading arrives at once, and the line is stopped at the time limit together
        // with everything it started.
        try ownLine("sleep 60 & echo $! > '\(pidFile.path)'; wait", in: userSettings)
        let clock = ContinuousClock()
        let started = clock.now
        async let hung = Self.runClaudeCommand(command, input: session(33), settings: fixture)
        var readingAfter: Duration?
        while readingAfter == nil, started.duration(to: clock.now) < .seconds(4) {
            try await Task.sleep(for: .milliseconds(20))
            if reading(33) { readingAfter = started.duration(to: clock.now) }
        }
        run = try await hung
        let finished = started.duration(to: clock.now)
        let limit = Duration.seconds(ClaudeOwnStatusLine.timeLimit)
        guard let readingAfter, readingAfter < .seconds(1), run.status != 0, run.output.isEmpty,
              finished >= limit, finished < limit + .seconds(2), try await childStopped() else {
            throw CocoaError(.fileReadCorruptFile)
        }

        // Claude Code cancels a status line still running when a newer update comes: theirs stops with it.
        try FileManager.default.removeItem(at: pidFile)
        let cancelStarted = clock.now
        run = try await Self.runClaudeCommand(command, input: session(44), settings: fixture, cancelAfter: .milliseconds(500))
        let cancelled = cancelStarted.duration(to: clock.now)
        guard run.status != 0, cancelled < .seconds(2), reading(44), try await childStopped() else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let seconds = { (duration: Duration) in String(format: "%.2f s", Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18) }
        return "Own status line (#61), from a fixture Claude config folder: with none, Foreloop's printed nothing; a fixture line printed \"\(printed.trimmingCharacters(in: .newlines))\" (the same \(input.utf8.count) input bytes, COLUMNS passed on); a project line outranked the user's; a failing line left the line blank. A hanging line: the reading arrived after \(seconds(readingAfter)), the relay stopped it at \(seconds(finished)) with its child process. Cancelling the relay after 0.5 s stopped the line's child too (\(seconds(cancelled))). Every update still reached the meters.\n"
    }

    /// What `grok usage --json` and `agy usage --json` print, in their own shape with made-up values, decoded by the
    /// same code as a real read. Grok reports one weekly window (past its limit in the worst plan); Antigravity two
    /// model groups, so the meters must keep the group nearest its limit and never mix the two.
    nonisolated static func usageCommandFixture(spaceID: String, plan: String) -> UsageSample? {
        let iso = { (seconds: TimeInterval) in ISO8601DateFormatter().string(from: .now.addingTimeInterval(seconds)) }
        switch spaceID {
        case "grok":
            let used = plan == "worst" ? "140.0" : "42.5"
            return GrokUsage.decode(Data("""
            {"status":"ok","plan":"fixture","period":"weekly","usedPercent":\(used),"resetsAt":"\(iso(2 * 86_400 + 9_000))",
            "payAsYouGo":{"mode":"fixture","usedCents":0},"partialFailure":null}
            """.utf8))
        case "antigravity":
            return AntigravityUsage.decode(Data("""
            {"conversation_id":"","status":"fixture","response":"fixture","duration_seconds":0,"num_turns":0,
            "usage":{"input_tokens":0,"output_tokens":0,"thinking_tokens":0,"cache_read_tokens":0,"total_tokens":0},
            "command":{"name":"usage","data":{"description":"fixture","groups":[
            {"name":"Group A","description":"fixture","buckets":[
            {"id":"gemini-weekly","name":"Weekly","description":"fixture","window":"weekly","remaining_fraction":0.8,
            "reset_time":"\(iso(5 * 86_400))"},
            {"id":"gemini-5h","name":"Five hours","description":"fixture","window":"5h","remaining_fraction":0.35,
            "reset_time":"\(iso(7_200))"}]},
            {"name":"Group B","description":"fixture","buckets":[
            {"id":"other-weekly","name":"Weekly","description":"fixture","window":"weekly","remaining_fraction":0.5,
            "reset_time":"\(iso(3 * 86_400))"},
            {"id":"other-5h","name":"Five hours","description":"fixture","window":"5h","disabled":true,
            "remaining_fraction":1}]}]}}}
            """.utf8))
        default:
            return nil
        }
    }

    nonisolated static func sendContextFixture(_ json: String, to command: String) async throws {
        guard try await runClaudeCommand(command, input: json).status == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    /// Runs a Claude status-line or hook command as Claude Code would: through the shell, with `json` on standard
    /// input. It runs inside `settings`, a fixture folder holding `home`, `config` (the Claude config folder) and
    /// `project`, so the person's own status line (#61) is never looked up in their real settings; with none given, an
    /// empty one is made for the run. `cancelAfter` stops it as Claude Code cancels a status line that is still running.
    nonisolated static func runClaudeCommand(_ command: String, input json: String, settings: URL? = nil,
                                             cancelAfter: Duration? = nil) async throws -> (status: Int32, output: Data) {
        try await Task.detached(priority: .utility) {
            let folder = settings ?? URL.temporaryDirectory.appending(path: "Foreloop-claude-fixture-\(UUID().uuidString)")
            defer { if settings == nil { try? FileManager.default.removeItem(at: folder) } }
            for name in ["home", "config", "project"] {
                try FileManager.default.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true)
            }
            let helper = Process()
            let input = Pipe()
            let output = Pipe()
            var environment = ProcessInfo.processInfo.environment
            environment["HOME"] = folder.appending(path: "home").path
            environment["CLAUDE_CONFIG_DIR"] = folder.appending(path: "config").path
            environment["COLUMNS"] = "96"
            helper.environment = environment
            helper.currentDirectoryURL = folder.appending(path: "project")
            helper.executableURL = URL(fileURLWithPath: "/bin/sh")
            helper.arguments = ["-c", command]
            helper.standardInput = input
            helper.standardOutput = output
            helper.standardError = FileHandle.nullDevice
            try helper.run()
            try input.fileHandleForWriting.write(contentsOf: Data(json.utf8))
            try input.fileHandleForWriting.close()
            if let cancelAfter {
                try await Task.sleep(for: cancelAfter)
                helper.terminate()
            }
            let printed = output.fileHandleForReading.readDataToEndOfFile()
            helper.waitUntilExit()
            return (helper.terminationStatus, printed)
        }.value
    }

    @MainActor
    private func probeQuota(in directory: URL, window: NSWindow) async throws {
        let arguments = ProcessInfo.processInfo.arguments
        let staleFixture = usesQuotaFixture && arguments.contains("--probe-quota-worst")
        guard model.activeUsage == nil, model.spaces.first(where: { $0.id == "codex" })?.terminalState == nil else {
            throw CocoaError(.executableNotLoadable)
        }
        // Showing the Codex Space reads its usage by itself: the same no-prompt `account/rateLimits/read` as Refresh.
        model.selectSpace(id: "codex")
        guard model.isRefreshingUsage || model.activeUsage != nil else { throw CocoaError(.executableNotLoadable) }
        for _ in 0..<60 where model.isRefreshingUsage {
            try await Task.sleep(for: .milliseconds(250))
        }
        guard !model.isRefreshingUsage, !model.usageRefreshFailed, let sample = model.activeUsage,
              sample.isStale(at: .now) == staleFixture, model.activeSpace.terminalState == nil else {
            throw URLError(.resourceUnavailable)
        }
        model.selectSpace(id: "shell")
        guard model.activeUsage == nil, model.activeMemory != nil else { throw CocoaError(.fileReadCorruptFile) }
        // An immediate round trip coalesces with the previous read.
        model.selectSpace(id: "codex")
        guard model.activeUsage == sample, !model.isRefreshingUsage else { throw CocoaError(.fileReadCorruptFile) }
        let windows = sample.windows.map { "\(UsageWindowName.full(minutes: $0.windowMinutes)) \($0.quotaPercent)%" }
        // Grok and Antigravity read their own documented usage commands on showing their Spaces, the same way.
        var others: [String] = []
        for id in ["grok", "antigravity"] where model.spaces.first(where: { $0.id == id })?.resolution.isInstalled == true {
            model.selectSpace(id: id)
            guard model.isRefreshingUsage || model.activeUsage != nil else { throw CocoaError(.executableNotLoadable) }
            for _ in 0..<100 where model.isRefreshingUsage {
                try await Task.sleep(for: .milliseconds(250))
            }
            guard !model.isRefreshingUsage, model.activeSpace.terminalState == nil else {
                throw CocoaError(.executableNotLoadable)
            }
            let read = model.activeUsage.map {
                $0.windows.map { "\(UsageWindowName.full(minutes: $0.windowMinutes)) \($0.quotaPercent)%" }
                    .joined(separator: ", ")
            }
            if usesQuotaFixture {
                let expected = id == "antigravity" ? "5-hour 65.0%, Weekly 20.0%"
                    : staleFixture ? "Weekly 100.0%" : "Weekly 42.5%"
                guard read == expected, model.activeMeterSource == (id == "grok" ? "grok usage"
                                                                    : "agy usage, group nearest limit") else {
                    throw CocoaError(.fileReadCorruptFile)
                }
            }
            others.append("\(id == "grok" ? "grok usage --json" : "agy usage --json"): "
                          + (read ?? (model.usageRefreshFailed ? "no reading, the command failed" : "no reading")))
        }
        model.selectSpace(id: "codex")
        guard model.activeUsage == sample, !model.isRefreshingUsage else { throw CocoaError(.fileReadCorruptFile) }
        if usesQuotaFixture {
            let expected = arguments.contains("--probe-quota-weekly-only") ? [staleFixture ? "Weekly 95.0%" : "Weekly 34.0%"]
                : staleFixture ? ["5-hour 0.0%", "Weekly 100.0%"] : ["5-hour 73.0%", "Weekly 61.0%"]
            guard windows == expected else { throw CocoaError(.fileReadCorruptFile) }
            if !arguments.contains("--probe-quota-weekly-only") && !staleFixture {
                guard sample.quotaPercent == 73, sample.windowMinutes == 300, sample.secondary?.quotaPercent == 61,
                      sample.secondary?.windowMinutes == 10_080 else { throw CocoaError(.fileReadCorruptFile) }
            }
            if arguments.contains("--probe-meter-refresh") {
                guard model.activePlan == .pro100, sample.quotaPercent == 34 else { throw CocoaError(.fileReadCorruptFile) }
                try Data().write(to: directory.appendingPathComponent("second-reading"))
                model.readUsageIfStale(at: .now.addingTimeInterval(31), returning: false)
                for _ in 0..<50 where model.isRefreshingUsage { try await Task.sleep(for: .milliseconds(100)) }
                guard model.activeUsage?.quotaPercent == 46, model.activePlan == .pro100,
                      model.activeSpace.terminalState == nil else { throw CocoaError(.fileReadCorruptFile) }
            }
            model.showInlineMeters = true
            model.selectLook(.midnightGlass)
            try await Task.sleep(for: .milliseconds(300))
            try capture(window, in: directory, as: "midnight-glass-quota-fixture")
            model.selectLook(.paperStudio)
            try await Task.sleep(for: .milliseconds(300))
            try capture(window, in: directory, as: "paper-studio-quota-fixture")
            return
        }
        try ("Showing the Codex Space read its usage by itself and produced a fresh sample scoped to the Codex Space; "
             + "showing it again read nothing more. Windows reported, by length: \(windows.joined(separator: ", ")). "
             + "Read the same way on showing each Space, by length: \(others.joined(separator: "; ")). "
             + "No terminal or model turn was started.\n")
            .write(to: directory.appendingPathComponent("quota-probe-report.txt"), atomically: true, encoding: .utf8)
    }

    @MainActor
    private func probeCodex(in directory: URL, window: NSWindow) async throws {
        let workspace = directory.appendingPathComponent("codex-smoke-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        let replyURL = workspace.appendingPathComponent("reply.txt")
        let expected = "FORELOOP_PTY_OK"
        model.selectSpace(id: "codex")
        model.startSpace(id: "codex", overrideArguments: [
            "exec", "--ephemeral", "--ignore-user-config", "--sandbox", "read-only",
            "--skip-git-repo-check", "--color", "never", "-o", replyURL.path,
            "Reply with exactly \(expected). Do not call tools."
        ], workingDirectory: workspace.path)

        guard model.activeSpace.terminalState != nil else {
            throw CocoaError(.executableNotLoadable)
        }
        for _ in 0..<180 {
            if let reply = try? String(contentsOf: replyURL, encoding: .utf8), !reply.isEmpty {
                try capture(window, in: directory, as: "codex-smoke")
                guard reply.trimmingCharacters(in: .whitespacesAndNewlines) == expected else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                try "Codex Space returned the expected reply to one prompt.\n"
                    .write(to: directory.appendingPathComponent("codex-smoke-report.txt"), atomically: true, encoding: .utf8)
                return
            }
            try await Task.sleep(for: .milliseconds(250))
        }
        try capture(window, in: directory, as: "codex-smoke-timeout")
        throw URLError(.timedOut)
    }

    /// Starts the Codex Space with `--version`: no network, no quota. Opened with `open`, the app has launchd's bare
    /// PATH, as from the Dock (#28). Passes when Codex prints its version, node is found and the engine's failed-launch
    /// notice never shows.
    private func probeAgentLaunch(in directory: URL, window: NSWindow) async throws {
        let appPath = ProcessInfo.processInfo.environment["PATH"] ?? ""
        guard let binary = model.spaces.first(where: { $0.id == "codex" })?.resolution.binaryPath else {
            throw CocoaError(.executableNotLoadable)
        }
        model.selectSpace(id: "codex")
        model.startSpace(id: "codex", overrideArguments: ["--version"])
        var screen = ""
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(250))
            if let state = model.activeSpace.terminalState, let grid = state.surfaceSize, grid.columns > 0, grid.rows > 0 {
                let columns = Int(grid.columns)
                screen = state.surface?.readCells(0...(columns * Int(grid.rows) - 1), columns: columns, viewport: true)?.text ?? ""
            }
            if screen.contains("Process exited") || screen.contains("failed to launch") { break }
        }
        try capture(window, in: directory, as: "agent-launch")
        let lines = screen.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let checks: [(String, Bool)] = [
            ("Engine configuration accepted", model.controller.lastConfigurationIssue == nil),
            ("Codex printed its version", lines.contains { $0.hasPrefix("codex-cli ") }),
            ("node was found", !screen.contains("No such file or directory")),
            ("No engine failed-launch notice", !screen.contains("failed to launch")),
        ]
        let report = (["App PATH: \(appPath)", "Codex: \(binary)", "Screen:"] + lines.map { "  " + $0 } + [""]
            + checks.map { "\($0.1 ? "Passed" : "Failed"): \($0.0)" }).joined(separator: "\n") + "\n"
        try report.write(to: directory.appendingPathComponent("agent-launch-report.txt"), atomically: true, encoding: .utf8)
        guard checks.allSatisfy(\.1) else { throw CocoaError(.executableLoad) }
    }

    @MainActor
    private func verifyTerminalColor(_ hex: String) throws {
        guard let rgb = ContrastChecker.rgbComponents(from: hex),
              model.controller.lastConfigurationIssue == nil,
              model.controller.backgroundColor == TerminalColor(red: UInt8((rgb.r * 255).rounded()),
                                                                 green: UInt8((rgb.g * 255).rounded()),
                                                                 blue: UInt8((rgb.b * 255).rounded())) else {
            throw CocoaError(.fileReadCorruptFile)
        }
    }

    /// The terminal renders on its own thread, so a Look change reaches its pixels later than its configuration.
    /// Waits up to 4 seconds for the terminal's lower right corner, where no text sits, to show `hex` in the window.
    @MainActor
    private func terminalShows(_ hex: String, view: NSView, in window: NSWindow) async -> Bool {
        guard let rgb = ContrastChecker.rgbComponents(from: hex),
              let content = window.contentView?.superview ?? window.contentView else { return false }
        let target = [rgb.r, rgb.g, rgb.b].map { $0 * 255 }
        for _ in 0..<40 {
            let frame = view.convert(view.bounds, to: content)
            if frame.width > 16, frame.height > 16,
               let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
                content.cacheDisplay(in: content.bounds, to: bitmap)
                let scale = CGFloat(bitmap.pixelsWide) / content.bounds.width
                let x = Int((frame.maxX - 8) * scale)
                let y = Int((content.bounds.height - (content.isFlipped ? content.bounds.height - frame.maxY : frame.minY) - 8) * scale)
                if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) {
                    let seen = [color.redComponent, color.greenComponent, color.blueComponent].map { $0 * 255 }
                    if zip(seen, target).allSatisfy({ abs($0 - $1) <= 12 }) { return true }
                }
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    /// Waits up to 4 seconds for text in `hex` near the terminal's top left, where the prompt is.
    @MainActor
    private func terminalShowsText(_ hex: String, view: NSView, in window: NSWindow) async -> Bool {
        guard let rgb = ContrastChecker.rgbComponents(from: hex),
              let content = window.contentView?.superview ?? window.contentView else { return false }
        let target = [rgb.r, rgb.g, rgb.b].map { $0 * 255 }
        for _ in 0..<40 {
            let frame = view.convert(view.bounds, to: content)
            if frame.width > 300, frame.height > 80,
               let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
                content.cacheDisplay(in: content.bounds, to: bitmap)
                let scale = CGFloat(bitmap.pixelsWide) / content.bounds.width
                let top = content.isFlipped ? frame.minY : content.bounds.height - frame.maxY
                for y in stride(from: Int((top + 6) * scale), to: Int((top + 70) * scale), by: 1) {
                    for x in stride(from: Int((frame.minX + 6) * scale), to: Int((frame.minX + 280) * scale), by: 1) {
                        guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                        let seen = [color.redComponent, color.greenComponent, color.blueComponent].map { $0 * 255 }
                        if zip(seen, target).allSatisfy({ abs($0 - $1) <= 36 }) { return true }
                    }
                }
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    @MainActor
    private func capture(_ window: NSWindow, in directory: URL, as name: String) throws {
        guard let content = window.contentView?.superview ?? window.contentView,
              let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        content.cacheDisplay(in: content.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: directory.appendingPathComponent(name + ".png"))
    }
}
