import AppKit
import ForeloopCore
import SwiftUI

/// Settings, the same in every layout: where you are down the side, the settings as rows beside it. Everything applies
/// at once, so there is nothing to save or confirm.
struct ForeloopSettings: View {
    @ObservedObject var model: PilotModel
    var style: WorkspaceStyle? = nil

    @State private var selectedID: UUID?
    @State private var draft = ShellProfile()
    @State private var environment = ""
    @State private var draftError: String?
    @Environment(\.embeddedInFloatingWindow) private var embedded

    private static let picker: CGFloat = 220

    enum SectionKind: String, CaseIterable, Identifiable {
        case terminal = "Terminal"
        case display = "Display"
        case notifications = "Notifications"
        case profiles = "Shell Profiles"
        case shortcuts = "Shortcuts"

        var id: Self { self }

        var cue: RetroCue {
            switch self {
            case .terminal: .terminalPreferences
            case .display: .displayPreferences
            case .notifications: .notificationPreferences
            case .profiles: .profiles
            case .shortcuts: .shortcuts
            }
        }

        var icon: WorkspaceIcon {
            switch self {
            case .terminal: .terminal
            case .display: .looks
            case .notifications: .bell
            case .profiles: .folder
            case .shortcuts: .command
            }
        }
    }

    var body: some View {
        let style = style ?? model.workspaceStyle
        SettingsFrame(label: "Settings", selection: $model.settingsSection,
                      options: SectionKind.allCases.map { .init(value: $0, title: InterfaceLanguage.text($0.rawValue), icon: $0.icon) },
                      cue: \.cue) {
            section
        } foot: { EmptyView() }
        .surfaceChrome(style)
        .frame(minWidth: embedded ? 420 : 620, minHeight: embedded ? 0 : 480)
        .onAppear { model.reloadTerminalSettings() }
        .onChange(of: selectedID) { _, id in load(id) }
        .onChange(of: model.terminalSettings.profiles) { _, _ in
            if selectedID != nil { load(selectedID) }
        }
    }

    @ViewBuilder private var section: some View {
        switch model.settingsSection {
        case .terminal: terminal
        case .display: display
        case .notifications: notifications
        case .profiles: ProfileForm(model: model, selectedID: $selectedID, draft: $draft, environment: $environment,
                                    error: draftError ?? model.settingsError, save: save, open: open)
        case .shortcuts: ShortcutSettings(model: model)
        }
    }

    private func saved(_ value: @escaping (TerminalSettings) -> Bool, _ set: @escaping (Bool) -> Void) -> Binding<Bool> {
        Binding(get: { value(model.terminalSettings) }, set: { set($0) })
    }

    // MARK: Terminal

    @ViewBuilder private var terminal: some View {
        SettingsGroup("Sessions") {
            SettingSwitch("Restore folders, tabs and splits at launch", note: "Shell panes reopen by themselves. Agents always ask first.",
                          isOn: saved(\.restoresWorkspace, model.setRestoreShellWorkspace))
            SettingSwitch("Ask before quitting with running sessions",
                          isOn: saved({ $0.confirmQuitWithSessions != false }, model.setConfirmQuitWithSessions))
            SettingSwitch("Record history in new zsh sessions",
                          isOn: saved({ $0.recordShellHistory == true }, model.setShellHistoryRecording))
            SettingSwitch("Enable the global Quick Terminal shortcut",
                          isOn: saved({ $0.globalQuickTerminal == true }, model.setGlobalQuickTerminal))
        }
        SettingsGroup("Selection") {
            SettingSwitch("Copy selected terminal text", isOn: saved(\.copyOnSelect, model.setCopyOnSelect))
            SettingSwitch("Show Quote Reply on selection", note: "Hold Shift while dragging to select text in an app that uses the mouse.",
                          isOn: saved(\.showsQuoteOnSelect, model.setQuoteOnSelect))
                .accessibilityIdentifier("settings.quoteOnSelect")
        }
        SettingsGroup("Work") {
            SessionSummarySettings(model: model, width: Self.picker)
            SettingSwitch("Track agent requests in Work",
                          note: "Saves visible requests in registered folders on this Mac. Apple Intelligence can split them into tasks. You decide what is done.",
                          isOn: saved(\.tracksTasks, model.setTaskTracking))
                .accessibilityIdentifier("settings.trackProjectTasks")
            SettingSwitch("Save local versions when drafting a prompt",
                          note: "Keeps copies of eligible project files on this Mac. Open Work to see coverage and restore changes.",
                          isOn: saved(\.keepsCheckpoints, model.setAutomaticCheckpoints))
                .accessibilityIdentifier("settings.automaticCheckpoints")
        }
        SettingsGroup("Usage") {
            SettingSwitch("Claude Code usage and context meters", note: "Read from Claude Code’s status line. Yours is kept.",
                          isOn: $model.useClaudeContext)
            SettingSwitch("Antigravity usage and context meters", note: "Read from Antigravity’s status line.",
                          isOn: $model.useAntigravityMeters)
        }
        if let file = model.terminalSettingsURL {
            SettingsGroup("Settings file") {
                SettingRow(file.lastPathComponent, note: InterfaceLanguage.text("Read again each time Settings opens.")) {
                    HStack(spacing: Gap.close) {
                        WorkspaceButton("Reload", icon: .refresh) {
                            model.reloadTerminalSettings()
                            InterfaceSounds.shared.play(.refresh)
                        }
                        WorkspaceButton("Show in Finder", icon: .externalLink) { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                            .disabled(!FileManager.default.fileExists(atPath: file.path))
                    }
                }
            }
        }
    }

    // MARK: Display

    @ViewBuilder private var display: some View {
        let style = style ?? model.workspaceStyle
        SettingsGroup("Layout") {
            FairRow(spacing: Gap.close) {
                ForEach(WorkspaceLayout.allCases) { layout in
                    let current = model.workspaceLayout == layout
                    Button { model.selectLayout(layout) } label: {
                        HStack(spacing: Gap.close) {
                            let ink = style.controlInk(.secondary, ControlState(selected: current))
                            ThemeLogoMark(layout: layout, color: ink, secondary: current ? ink : style.secondary, size: style.glyphs.control)
                            Text(verbatim: layout.name)
                        }
                    }
                    .buttonStyle(WorkspaceButtonStyle(size: .large, selected: current, fills: true))
                    .accessibilityLabel(layout.name)
                    .accessibilityAddTraits(current ? .isSelected : [])
                }
            }
            .settingRow()
        }
        if model.workspaceLayout == .severance {
            SettingsGroup("Severance screen glow") {
                VStack(alignment: .leading, spacing: Gap.close) {
                    WorkspaceSlider(
                        label: InterfaceLanguage.text("Screen glow"),
                        value: Binding(get: { Double(model.severanceGlowPercent) }, set: { model.setSeveranceGlow(Int($0.rounded())) }),
                        range: 0...100, step: 5, valueText: "\(model.severanceGlowPercent)%", style: style
                    )
                    Text(InterfaceLanguage.text("The bloom, curve and scanlines of the screen. Increase Contrast and Reduce Transparency turn them off."))
                        .font(style.uiFont(.label)).lineSpacing(style.scale.lineSpacing(.label)).foregroundStyle(style.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, Gap.tight)
                .settingRow()
            }
        }
    }

    // MARK: Notifications

    @ViewBuilder private var notifications: some View {
        SettingsGroup("Agents") {
            SettingSwitch("Show when a Space needs you", note: "A Space out of sight signals when its agent needs approval, asks a question or finishes.",
                          isOn: Binding(get: { model.useSpaceAttention }, set: model.setSpaceAttention))
            if model.useSpaceAttention {
                SettingSwitch("Notify when a background agent needs you or finishes",
                              isOn: saved({ $0.notifyOnAgentAttention == true }) { enabled in Task { await model.setAgentNotices(enabled) } })
                    .disabled(model.requestingNotifications)
            }
            SettingSwitch("Notify when Claude finishes a turn",
                          isOn: saved({ $0.notifyOnClaudeTurns == true }) { enabled in Task { await model.setClaudeTurnNotifications(enabled) } })
                .disabled(model.requestingNotifications)
        }
        SettingsGroup("Commands and usage") {
            SettingSwitch("Notify when a long shell command finishes",
                          isOn: saved({ $0.notifyOnLongCommands == true }) { enabled in Task { await model.setLongCommandNotifications(enabled) } })
                .disabled(model.requestingNotifications)
            if model.terminalSettings.notifyOnLongCommands == true {
                SettingRow(InterfaceLanguage.text("Minimum duration")) {
                    amounts("Minimum duration", [5, 10, 15, 30, 45, 60, 90, 120], model.longCommandSeconds,
                            say: { Duration.seconds($0).formatted(.units(allowed: [.minutes, .seconds], width: .wide)) }, set: model.setLongCommandSeconds)
                }
            }
            SettingSwitch("Show a quota warning in Foreloop",
                          isOn: Binding(get: { model.usageWarningPercent != nil }, set: { model.setQuotaWarning($0 ? 80 : nil) }))
            if let threshold = model.usageWarningPercent {
                SettingRow(InterfaceLanguage.text("Warn at")) {
                    amounts("Warn at", [50, 60, 70, 80, 90, 95], threshold,
                            say: { InterfaceLanguage.format("%@ used", "\($0)%") }, set: { model.setQuotaWarning($0) })
                }
            }
        }
        if model.useSpaceAttention { WorkerSettings() }
    }

    /// The amounts people pick, and whatever was set before them.
    private func amounts(_ label: String, _ usual: [Int], _ now: Int, say: @escaping (Int) -> String, set: @escaping (Int) -> Void) -> some View {
        WorkspacePicker(label: label, selection: Binding(get: { now }, set: { set($0) }),
                        options: Set(usual + [now]).sorted().map { .init(value: $0, title: say($0)) }, fills: true)
            .frame(width: Self.picker)
    }

    // MARK: Profiles

    private func load(_ id: UUID?) {
        draft = model.terminalSettings.profiles.first { $0.id == id } ?? ShellProfile()
        environment = draft.environment.keys.sorted().map { "\($0)=\(draft.environment[$0, default: ""])" }.joined(separator: "\n")
        draftError = nil
    }

    private func validatedDraft() -> ShellProfile? {
        do {
            var profile = draft
            profile.environment = try ShellProfile.parseEnvironment(environment)
            let validated = try profile.validated()
            draftError = nil
            return validated
        } catch {
            draftError = error.localizedDescription
            return nil
        }
    }

    private func open() {
        if let profile = validatedDraft() { model.openShell(using: profile) }
    }

    private func save() {
        guard let profile = validatedDraft() else { return }
        do {
            if try model.saveShellProfile(profile) {
                selectedID = profile.id
                InterfaceSounds.shared.play(.saved)
            }
        } catch {
            draftError = error.localizedDescription
        }
    }
}

/// A shell set up once and opened by name: where it starts, what it runs and what it is told.
private struct ProfileForm: View {
    @ObservedObject var model: PilotModel
    @Binding var selectedID: UUID?
    @Binding var draft: ShellProfile
    @Binding var environment: String
    let error: String?
    let save: () -> Void
    let open: () -> Void
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: style.gaps.group) {
            field("Profile") {
                WorkspacePicker(label: "Profile", selection: $selectedID,
                                options: [.init(value: nil, title: InterfaceLanguage.text("New Profile"))]
                                    + model.terminalSettings.profiles.map { .init(value: Optional($0.id), title: $0.name) }, fills: true)
            }
            WorkspaceRule()
            HStack(alignment: .top, spacing: style.grid.gutter) {
                field("Name") { WorkspaceField("Project shell", text: $draft.name, name: "Name") }
                field("Shell") { WorkspaceField("/bin/zsh", text: $draft.shell, name: "Shell") }
            }
            field("Directory") { WorkspaceField("Current project", text: $draft.workingDirectory, name: "Directory") }
            HStack(alignment: .top, spacing: style.grid.gutter) {
                field("Environment") { WorkspaceEditor("Environment", prompt: "NAME=value", text: $environment, code: true).frame(height: 96) }
                field("Startup command") { WorkspaceEditor("Startup command", text: $draft.startupCommand, code: true).frame(height: 96) }
            }
            if let error { Text(verbatim: error).foregroundStyle(style.alert).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: Gap.close) {
                Spacer(minLength: 0)
                WorkspaceButton("Save Profile", action: save)
                WorkspaceButton("Open New Shell", icon: .terminal, role: .primary, action: open)
            }
        }
    }

    private func field(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Gap.tight) { FieldLabel(label); content() }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
