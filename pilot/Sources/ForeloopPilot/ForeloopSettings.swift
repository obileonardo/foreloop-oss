import AppKit
import ForeloopCore
import SwiftUI

/// Theme-integrated Foreloop Settings: organized into clear categories (Terminal, Display, Notifications,
/// Shell Profiles, Shortcuts) using Foreloop's own layout-consistent controls so it looks native inside
/// Severance, One Silo, Roadster and Workstation alike. Triggered by Cmd+,.
struct ForeloopSettings: View {
    @ObservedObject var model: PilotModel
    var style: WorkspaceStyle? = nil

    private var section: SectionKind { model.settingsSection }
    @State private var selectedID: UUID?
    @State private var draft = ShellProfile()
    @State private var environment = ""
    @State private var draftError: String?
    @Environment(\.embeddedInFloatingWindow) private var embedded

    private var activeStyle: WorkspaceStyle { style ?? model.workspaceStyle }

    enum SectionKind: String, CaseIterable, Identifiable {
        case terminal = "Terminal"
        case display = "Display"
        case notifications = "Notifications"
        case profiles = "Shell Profiles"
        case shortcuts = "Shortcuts"

        var id: Self { self }

        var shortLabel: String {
            switch self {
            case .terminal: InterfaceLanguage.text("Terminal")
            case .display: InterfaceLanguage.text("Display")
            case .notifications: InterfaceLanguage.text("Alerts")
            case .profiles: InterfaceLanguage.text("Profiles")
            case .shortcuts: InterfaceLanguage.text("Keys")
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
        let s = activeStyle
        VStack(spacing: 0) {
            if s.onCRT {
                SeveranceDossierBanner(
                    title: InterfaceLanguage.text("Settings"),
                    subtitle: InterfaceLanguage.text("Workspace & Terminal Configuration"),
                    badgeCode: InterfaceLanguage.text("STATUS: SYNCED"),
                    useCrestMark: true,
                    iconStyle: s.look.icons
                ) {
                    SeveranceDossierActionButton(title: InterfaceLanguage.text("Looks"), icon: .looks, iconStyle: s.look.icons) {
                        model.openFloatingWindow(.looks)
                    }
                    .help(InterfaceLanguage.text("Open Looks") + " (\(model.shortcut(.looks).label))")
                }
                SeveranceDossierTabBar(
                    tabs: SectionKind.allCases,
                    selection: $model.settingsSection,
                    label: \.shortLabel
                )
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        SeveranceDossierSectionHeader(
                            title: InterfaceLanguage.text(section.rawValue),
                            detail: sectionDetail
                        )
                        sectionContent(style: s)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                SeveranceDossierFooter(status: InterfaceLanguage.text("Config synced · terminal.json")) {
                    HStack(spacing: 10) {
                        SeveranceDossierActionButton(title: InterfaceLanguage.text("Reload"), icon: .refresh, iconStyle: s.look.icons, action: model.reloadTerminalSettings)
                        if let file = model.terminalSettingsURL {
                            SeveranceDossierActionButton(title: InterfaceLanguage.text("File"), icon: .externalLink, iconStyle: s.look.icons) {
                                NSWorkspace.shared.activateFileViewerSelecting([file])
                            }
                            .disabled(!FileManager.default.fileExists(atPath: file.path))
                        }
                        if embedded {
                            SeveranceDossierActionButton(title: InterfaceLanguage.text("Done"), primary: true, iconStyle: s.look.icons) {
                                model.closeFloatingWindow(.settings)
                            }
                        }
                    }
                }
            } else {
                if !embedded {
                    HStack(spacing: 10) {
                        SurfaceTitle(InterfaceLanguage.text("Settings"), style: s, size: 15, icon: .settings)
                        Spacer()
                        AgentActionButton(title: InterfaceLanguage.text("Open Looks") + "…", icon: .looks, kind: .secondary, style: s) {
                            model.openFloatingWindow(.looks)
                        }
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 48)
                    SurfaceRule(style: s)
                }

                HStack(alignment: .top, spacing: 0) {
                    sidebar(style: s)
                    Rectangle().fill(s.border).frame(width: 1)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            sectionHeader(style: s)
                            sectionContent(style: s)
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .foregroundStyle(s.ink)
        .background(backgroundFill(style: s))
        .surfaceChrome(s)
        .frame(minWidth: embedded ? 420 : 620, minHeight: embedded ? 0 : 480)
        .onAppear { model.reloadTerminalSettings() }
        .onChange(of: section) { _, next in
            let cue: RetroCue = switch next {
            case .terminal: .terminalPreferences
            case .display: .displayPreferences
            case .notifications: .notificationPreferences
            case .profiles: .profiles
            case .shortcuts: .shortcuts
            }
            InterfaceSounds.shared.play(cue)
        }
        .onChange(of: selectedID) { _, id in load(id) }
        .onChange(of: model.terminalSettings.profiles) { _, _ in
            if selectedID != nil { load(selectedID) }
        }
    }

    private var sectionDetail: String {
        switch section {
        case .terminal: InterfaceLanguage.text("Session & Shell")
        case .display: model.workspaceLayout.name
        case .notifications: model.useSpaceAttention ? InterfaceLanguage.text("Attention On") : InterfaceLanguage.text("Attention Off")
        case .profiles: InterfaceLanguage.format("%@ saved", String(model.terminalSettings.profiles.count))
        case .shortcuts: InterfaceLanguage.text("Key Bindings")
        }
    }

    private func backgroundFill(style s: WorkspaceStyle) -> Color {
        switch s.chrome {
        case .severanceHousing: SeveranceDossierPalette.body
        case .siloRegister: SiloColors(s.siloTheme).ground
        case .pilotHUD: Color(hex: s.pilot.panel)
        case .controlPanel: Color(hex: s.panelTones.panel)
        }
    }

    private func sidebar(style s: WorkspaceStyle) -> some View {
        let onSilo = s.chrome == .siloRegister
        let inverse = s.onCRT || s.chrome == .pilotHUD
        let siloColors = SiloColors(s.siloTheme)
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(SectionKind.allCases) { item in
                let selected = section == item
                Button { model.settingsSection = item } label: {
                    HStack(spacing: onSilo ? 9 : s.chrome == .pilotHUD ? 17 : 8) {
                        CapsaGlyph(
                            icon: item.icon,
                            style: s.look.icons,
                            size: onSilo ? 20 : s.chrome == .pilotHUD ? 18 : (s.onCRT ? 15 : 14),
                            layout: s.layout,
                            framed: onSilo
                        )
                        .foregroundStyle(s.chrome == .pilotHUD && !selected ? s.focus : selected ? (inverse ? s.accentInk : s.ink) : s.secondary)
                        Text(s.onCRT || onSilo ? InterfaceLanguage.text(item.rawValue).uppercased() : InterfaceLanguage.text(item.rawValue))
                            .font(s.onCRT ? SeveranceFace.font(12) : s.uiFont(size: onSilo ? 11.5 : 12, weight: selected ? .semibold : .medium))
                            .tracking(s.onCRT || onSilo ? 0.55 : 0)
                            .lineLimit(1).minimumScaleFactor(s.chrome == .pilotHUD ? 0.81 : 1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, onSilo ? 8 : s.chrome == .pilotHUD ? 7 : 9)
                    .frame(height: onSilo || s.chrome == .pilotHUD ? 36 : 32)
                    .foregroundStyle(selected ? (inverse ? s.accentInk : s.ink) : s.secondary)
                    .background(
                        selected ? (inverse ? (s.onCRT ? s.ink : .clear) : onSilo ? siloColors.bandFill : s.elevated) : .clear,
                        in: .rect(cornerRadius: s.controlRadius)
                    )
                    .overlay(alignment: .leading) {
                        if selected && onSilo {
                            Rectangle()
                                .fill(siloColors.ink.opacity(0.9))
                                .frame(width: 2)
                                .accessibilityHidden(true)
                        }
                    }
                    .overlay {
                        if selected && onSilo {
                            RoundedRectangle(cornerRadius: s.controlRadius)
                                .strokeBorder(onSilo ? siloColors.rule.opacity(0.75) : s.border, lineWidth: 1)
                        }
                    }
                    .modifier(PilotMenuKey(style: s, selected: selected))
                    .workstationRegister(s, selected: selected)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .surfaceFocusRing(s)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }

            Spacer(minLength: 12)

            if let file = model.terminalSettingsURL {
                VStack(alignment: .leading, spacing: 6) {
                    Rectangle().fill(s.border).frame(height: 1)
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([file])
                    } label: {
                        HStack(spacing: 6) {
                            CapsaGlyph(icon: .externalLink, style: s.look.icons, size: onSilo ? 14 : 12, layout: s.layout)
                            Text(s.onCRT || onSilo ? InterfaceLanguage.text("Settings File").uppercased() : InterfaceLanguage.text("Show Settings File"))
                                .font(s.onCRT ? SeveranceFace.font(11) : s.uiFont(size: 11, weight: .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(s.secondary)
                        .padding(.horizontal, 6)
                        .frame(height: 26, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!FileManager.default.fileExists(atPath: file.path))
                }
            }
        }
        .padding(10)
        .frame(width: onSilo ? 196 : 184)
        .background(onSilo ? siloColors.panel : .clear)
    }

    private func sectionHeader(style s: WorkspaceStyle) -> some View {
        let onSilo = s.chrome == .siloRegister
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                CapsaGlyph(icon: section.icon, style: s.look.icons, size: onSilo ? 22 : 16, layout: s.layout, framed: onSilo)
                    .foregroundStyle(s.ink)
                Text(s.onCRT || onSilo ? InterfaceLanguage.text(section.rawValue).uppercased() : InterfaceLanguage.text(section.rawValue))
                    .font(s.onCRT ? SeveranceFace.font(15) : s.surfaceFont(size: 15, weight: .semibold))
                    .tracking(s.onCRT || onSilo ? 0.9 : 0)
                    .accessibilityAddTraits(.isHeader)
            }
            Rectangle().fill(s.border).frame(height: 1)
        }
    }

    @ViewBuilder
    private func sectionContent(style s: WorkspaceStyle) -> some View {
        switch section {
        case .terminal:
            terminalSection(style: s)
        case .display:
            displaySection(style: s)
        case .notifications:
            notificationsSection(style: s)
        case .profiles:
            profilesSection(style: s)
        case .shortcuts:
            ShortcutSettings(model: model, style: s)
        }
    }

    private func terminalSection(style s: WorkspaceStyle) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            settingCard(style: s) {
                SessionSummarySettings(model: model, style: s)
            }
            settingCard(style: s) {
                Toggle(InterfaceLanguage.text("Track agent requests in Project Work"),
                       isOn: Binding(get: { model.terminalSettings.tracksTasks }, set: model.setTaskTracking))
                    .accessibilityIdentifier("settings.trackProjectTasks")
                Text(InterfaceLanguage.text("Saves visible requests in registered folders on this Mac. Apple Intelligence can split them into tasks. You decide what is done."))
                    .font(s.uiFont(size: 11)).foregroundStyle(s.secondary).fixedSize(horizontal: false, vertical: true)
                cardDivider(style: s)
                Toggle(InterfaceLanguage.text("Save local versions when drafting a prompt"),
                       isOn: Binding(get: { model.terminalSettings.keepsCheckpoints }, set: model.setAutomaticCheckpoints))
                    .accessibilityIdentifier("settings.automaticCheckpoints")
                Text(InterfaceLanguage.text("Keeps copies of eligible project files on this Mac. Open Work to see coverage and restore changes."))
                    .font(s.uiFont(size: 11)).foregroundStyle(s.secondary).fixedSize(horizontal: false, vertical: true)
            }
            settingCard(style: s) {
                Toggle(InterfaceLanguage.text("Copy selected terminal text"), isOn: Binding(
                    get: { model.terminalSettings.copyOnSelect },
                    set: model.setCopyOnSelect
                ))
                cardDivider(style: s)
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(InterfaceLanguage.text("Show Quote Reply on selection"), isOn: Binding(
                        get: { model.terminalSettings.showsQuoteOnSelect },
                        set: model.setQuoteOnSelect
                    ))
                    .accessibilityIdentifier("settings.quoteOnSelect")
                    Text(InterfaceLanguage.text("Hold Shift while dragging to select text in an app that uses the mouse."))
                        .font(s.uiFont(size: 11)).foregroundStyle(s.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                cardDivider(style: s)
                Toggle(InterfaceLanguage.text("Record history in new zsh sessions"), isOn: Binding(
                    get: { model.terminalSettings.recordShellHistory == true },
                    set: model.setShellHistoryRecording
                ))
                cardDivider(style: s)
                Toggle(InterfaceLanguage.text("Ask before quitting with running sessions"), isOn: Binding(
                    get: { model.terminalSettings.confirmQuitWithSessions != false },
                    set: model.setConfirmQuitWithSessions
                ))
                cardDivider(style: s)
                Toggle(InterfaceLanguage.text("Restore folders, tabs and splits at launch"), isOn: Binding(
                    get: { model.terminalSettings.restoresWorkspace },
                    set: model.setRestoreShellWorkspace
                ))
                .help("Shell panes reopen automatically. Restarting agents always needs your approval.")
                cardDivider(style: s)
                Toggle(InterfaceLanguage.text("Enable the global Quick Terminal shortcut"), isOn: Binding(
                    get: { model.terminalSettings.globalQuickTerminal == true },
                    set: model.setGlobalQuickTerminal
                ))
            }

            settingCard(style: s) {
                Toggle(InterfaceLanguage.text("Claude Code usage and context meters"), isOn: $model.useClaudeContext)
                    .help("Enabled by default. Uses Foreloop's session status line to read Claude Code usage and context while preserving your own status line.")
                cardDivider(style: s)
                Toggle(InterfaceLanguage.text("Antigravity usage and context meters"), isOn: $model.useAntigravityMeters)
                    .help("Enabled by default. Uses Foreloop's session status line to read Antigravity usage and context.")
            }

            if !s.onCRT {
                HStack(spacing: 10) {
                    AgentActionButton(title: InterfaceLanguage.text("Reload Settings"), icon: .refresh, kind: .secondary, style: s, action: model.reloadTerminalSettings)
                    if let file = model.terminalSettingsURL {
                        AgentActionButton(title: InterfaceLanguage.text("Reveal Config File"), icon: .externalLink, kind: .quiet, style: s) {
                            NSWorkspace.shared.activateFileViewerSelecting([file])
                        }
                        .disabled(!FileManager.default.fileExists(atPath: file.path))
                    }
                }
            }
        }
    }

    private func displaySection(style s: WorkspaceStyle) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            settingCard(style: s) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(s.onCRT ? InterfaceLanguage.text("Active layout").uppercased() : InterfaceLanguage.text("Active layout"))
                            .font(s.onCRT ? SeveranceFace.font(14) : s.uiFont(size: 13.5, weight: .semibold))
                        Spacer()
                        Text(s.onCRT ? model.workspaceLayout.name.uppercased() : model.workspaceLayout.name)
                            .font(s.onCRT ? SeveranceFace.font(13.5) : s.monoFont(size: 13, weight: .medium))
                            .foregroundStyle(s.secondary)
                    }
                    HStack(spacing: 8) {
                        ForEach(WorkspaceLayout.allCases) { layout in
                            let current = model.workspaceLayout == layout
                            Button { model.selectLayout(layout) } label: {
                                HStack(spacing: 7) {
                                    ThemeLogoMark(layout: layout, color: current ? s.accentInk : s.ink,
                                                  secondary: current ? s.accentInk.opacity(0.6) : s.secondary, size: 16)
                                    Text(s.onCRT ? layout.name.uppercased() : layout.name)
                                        .font(s.onCRT ? SeveranceFace.font(13) : s.uiFont(size: 12.5, weight: current ? .semibold : .medium))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(current ? s.accentInk : s.ink)
                                .padding(.horizontal, 12)
                                .frame(height: 32)
                                .background(current ? s.accent : s.terminal, in: .rect(cornerRadius: s.controlRadius))
                                .overlay(RoundedRectangle(cornerRadius: s.controlRadius).strokeBorder(current ? s.focus : s.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .surfaceFocusRing(s)
                        }
                    }
                }
            }

            settingCard(style: s) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(s.onCRT ? InterfaceLanguage.text("Severance screen glow").uppercased() : InterfaceLanguage.text("Severance screen glow"))
                            .font(s.onCRT ? SeveranceFace.font(14) : s.uiFont(size: 13.5, weight: .semibold))
                        Spacer()
                        Text("\(model.severanceGlowPercent)%")
                            .font(s.onCRT ? SeveranceFace.font(13.5) : s.monoFont(size: 13, weight: .medium))
                            .foregroundStyle(s.secondary)
                    }
                    WorkspaceSlider(
                        label: InterfaceLanguage.text("Screen glow"),
                        value: Binding(
                            get: { Double(model.severanceGlowPercent) },
                            set: { model.setSeveranceGlow(Int($0.rounded())) }
                        ),
                        range: 0...100,
                        step: 5,
                        valueText: "\(model.severanceGlowPercent)%",
                        style: s
                    )
                    Text(InterfaceLanguage.text("Controls phosphor bloom, curved glass radiance and scanlines on the Severance CRT. Increase Contrast and Reduce Transparency turn them off."))
                        .font(s.onCRT ? SeveranceFace.font(12.5) : s.uiFont(size: 12.5))
                        .foregroundStyle(s.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            settingCard(style: s) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s.onCRT ? "LOOKS & TYPOGRAPHY" : InterfaceLanguage.text("Looks and Typography"))
                            .font(s.onCRT ? SeveranceFace.font(12.5) : s.uiFont(size: 12.5, weight: .semibold))
                        Text(InterfaceLanguage.text("Edit palettes, terminal fonts, cursor shape and custom icon styles live."))
                            .font(s.uiFont(size: 11.5))
                            .foregroundStyle(s.secondary)
                    }
                    Spacer()
                    AgentActionButton(title: "Open Looks (\(model.shortcut(.looks).label))", icon: .looks, kind: .primary, style: s) {
                        model.openFloatingWindow(.looks)
                    }
                }
            }
        }
    }

    private func notificationsSection(style s: WorkspaceStyle) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            settingCard(style: s) {
                Toggle(InterfaceLanguage.text("Show when a Space needs you"), isOn: Binding(
                    get: { model.useSpaceAttention },
                    set: model.setSpaceAttention
                ))
                .help("A Space tab out of sight pulses or flaps its lid when its agent needs approval, asks a question or finishes.")
                cardDivider(style: s)
                if model.useSpaceAttention {
                    Toggle(InterfaceLanguage.text("Notify when a background agent needs you or finishes"), isOn: Binding(
                        get: { model.terminalSettings.notifyOnAgentAttention == true },
                        set: { enabled in Task { await model.setAgentNotices(enabled) } }
                    ))
                    .disabled(model.requestingNotifications)
                    cardDivider(style: s)
                    WorkerSettings(style: s)
                    cardDivider(style: s)
                }
                Toggle(InterfaceLanguage.text("Notify when Claude finishes a turn"), isOn: Binding(
                    get: { model.terminalSettings.notifyOnClaudeTurns == true },
                    set: { enabled in Task { await model.setClaudeTurnNotifications(enabled) } }
                ))
                .disabled(model.requestingNotifications)
                cardDivider(style: s)
                Toggle(InterfaceLanguage.text("Notify when a long shell command finishes"), isOn: Binding(
                    get: { model.terminalSettings.notifyOnLongCommands == true },
                    set: { enabled in Task { await model.setLongCommandNotifications(enabled) } }
                ))
                .disabled(model.requestingNotifications)

                if model.terminalSettings.notifyOnLongCommands == true {
                    HStack {
                        Text(InterfaceLanguage.text("Minimum duration"))
                            .font(s.uiFont(size: 12))
                            .foregroundStyle(s.secondary)
                        Spacer()
                        stepperControl(
                            valueText: "\(model.longCommandSeconds)s",
                            canDecrement: model.longCommandSeconds > 5,
                            canIncrement: model.longCommandSeconds < 120,
                            style: s,
                            decrement: { model.setLongCommandSeconds(max(5, model.longCommandSeconds - 5)) },
                            increment: { model.setLongCommandSeconds(min(120, model.longCommandSeconds + 5)) }
                        )
                    }
                    .padding(.leading, 22)
                }

                cardDivider(style: s)
                Toggle(InterfaceLanguage.text("Show a quota warning in Foreloop"), isOn: Binding(
                    get: { model.usageWarningPercent != nil },
                    set: { model.setQuotaWarning($0 ? 80 : nil) }
                ))
                if let threshold = model.usageWarningPercent {
                    HStack {
                        Text(InterfaceLanguage.text("Warn at"))
                            .font(s.uiFont(size: 12))
                            .foregroundStyle(s.secondary)
                        Spacer()
                        stepperControl(
                            valueText: "\(threshold)% used",
                            canDecrement: threshold > 5,
                            canIncrement: threshold < 100,
                            style: s,
                            decrement: { model.setQuotaWarning(max(5, threshold - 5)) },
                            increment: { model.setQuotaWarning(min(100, threshold + 5)) }
                        )
                    }
                    .padding(.leading, 22)
                }
            }
        }
    }

    private func profilesSection(style s: WorkspaceStyle) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            settingCard(style: s) {
                VStack(alignment: .leading, spacing: 10) {
                    let options: [WorkspaceMenuPicker<UUID?>.Option] =
                        [.init(value: nil, title: InterfaceLanguage.text("New Profile"))]
                        + model.terminalSettings.profiles.map { .init(value: Optional($0.id), title: $0.name) }
                    WorkspaceMenuPicker(label: InterfaceLanguage.text("Profile"), selection: $selectedID, options: options, style: s, showsLabel: true, fillWidth: true)

                    fieldRow(label: InterfaceLanguage.text("Name"), placeholder: InterfaceLanguage.text("Project shell"), text: $draft.name, style: s)
                    fieldRow(label: "Shell", placeholder: "/bin/zsh", text: $draft.shell, style: s)
                    fieldRow(label: InterfaceLanguage.text("Directory"), placeholder: InterfaceLanguage.text("Current project"), text: $draft.workingDirectory, style: s)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(InterfaceLanguage.text("Environment (NAME=value per line)"))
                            .font(s.uiFont(size: 11.5, weight: .medium))
                            .foregroundStyle(s.secondary)
                        TextEditor(text: $environment)
                            .font(s.monoFont(size: 12))
                            .scrollContentBackground(.hidden)
                            .padding(6)
                            .frame(height: 52)
                            .background(s.terminal, in: .rect(cornerRadius: s.controlRadius))
                            .overlay(RoundedRectangle(cornerRadius: s.controlRadius).strokeBorder(s.border, lineWidth: 1))
                            .accessibilityLabel("Environment, one NAME=value per line")
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(InterfaceLanguage.text("Startup command"))
                            .font(s.uiFont(size: 11.5, weight: .medium))
                            .foregroundStyle(s.secondary)
                        TextEditor(text: $draft.startupCommand)
                            .font(s.monoFont(size: 12))
                            .scrollContentBackground(.hidden)
                            .padding(6)
                            .frame(height: 52)
                            .background(s.terminal, in: .rect(cornerRadius: s.controlRadius))
                            .overlay(RoundedRectangle(cornerRadius: s.controlRadius).strokeBorder(s.border, lineWidth: 1))
                            .accessibilityLabel("Startup Command")
                    }

                    if let error = draftError ?? model.settingsError {
                        Text(error)
                            .font(s.uiFont(size: 11.5))
                            .foregroundStyle(s.alert)
                    }

                    HStack(spacing: 8) {
                        Spacer()
                        AgentActionButton(title: InterfaceLanguage.text("Save Profile"), kind: .secondary, style: s, action: save)
                        AgentActionButton(title: InterfaceLanguage.text("Open New Shell"), icon: .terminal, kind: .primary, style: s) {
                            if let profile = validatedDraft() { model.openShell(using: profile) }
                        }
                    }
                }
            }
        }
    }

    private func settingCard<Card: View>(style s: WorkspaceStyle, @ViewBuilder content: () -> Card) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(s.chrome == .pilotHUD ? .clear : s.onCRT ? SeveranceDossierPalette.card : s.terminal.opacity(0.85), in: .rect(cornerRadius: s.controlRadius))
        .overlay(RoundedRectangle(cornerRadius: s.controlRadius).strokeBorder(s.chrome == .pilotHUD ? .clear : s.onCRT ? SeveranceDossierPalette.divider : s.border, lineWidth: 1))
        .modifier(PilotRegisterCard(style: s))
    }

    private func cardDivider(style s: WorkspaceStyle) -> some View {
        Rectangle().fill((s.onCRT ? SeveranceDossierPalette.divider : s.border).opacity(0.75)).frame(height: 1)
    }

    private func fieldRow(label: String, placeholder: String, text: Binding<String>, style s: WorkspaceStyle) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(s.uiFont(size: 11.5, weight: .medium))
                .foregroundStyle(s.secondary)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(s.monoFont(size: 12))
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(s.terminal, in: .rect(cornerRadius: s.controlRadius))
                .overlay(RoundedRectangle(cornerRadius: s.controlRadius).strokeBorder(s.border, lineWidth: 1))
        }
    }

    private func stepperControl(
        valueText: String,
        canDecrement: Bool,
        canIncrement: Bool,
        style s: WorkspaceStyle,
        decrement: @escaping () -> Void,
        increment: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 6) {
            Text(valueText)
                .font(s.monoFont(size: 12, weight: .medium))
                .foregroundStyle(s.ink)
            Button("-", action: decrement)
                .buttonStyle(.plain)
                .frame(width: 24, height: 22)
                .background(s.elevated, in: .rect(cornerRadius: s.controlRadius))
                .overlay(RoundedRectangle(cornerRadius: s.controlRadius).strokeBorder(s.border, lineWidth: 1))
                .disabled(!canDecrement)
            Button("+", action: increment)
                .buttonStyle(.plain)
                .frame(width: 24, height: 22)
                .background(s.elevated, in: .rect(cornerRadius: s.controlRadius))
                .overlay(RoundedRectangle(cornerRadius: s.controlRadius).strokeBorder(s.border, lineWidth: 1))
                .disabled(!canIncrement)
        }
    }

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

    private func save() {
        guard let profile = validatedDraft() else { return }
        do {
            if try model.saveShellProfile(profile) { selectedID = profile.id }
        } catch {
            draftError = error.localizedDescription
        }
    }
}
