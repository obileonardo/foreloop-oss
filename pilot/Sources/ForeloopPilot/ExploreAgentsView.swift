import ForeloopCore
import SwiftUI

/// Every agent Foreloop knows, with its place in the bar and whether its CLI is installed.
/// Adding or removing changes only the bar: CLIs stay installed and custom Spaces keep their definitions.
struct ExploreAgentsView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @Environment(\.severanceProgramSize) private var programSize
    @Environment(\.embeddedInFloatingWindow) private var embedded

    var body: some View {
        if style.chrome == .siloRegister && model.pendingInstall == nil {
            SiloExploreAgents(model: model, style: style)
        } else if style.chrome == .severanceHousing && model.pendingInstall == nil {
            SeveranceExploreAgents(model: model, style: style)
        } else {
            standard
        }
    }

    private var standard: some View {
        Group {
            if let plan = model.pendingInstall {
                InstallConfirmationView(model: model, plan: plan, style: style)
            } else {
                catalogue
            }
        }
        .foregroundStyle(style.ink)
        .background {
            switch style.chrome {
            case .pilotHUD: Color(hex: style.pilot.panel)
            case .controlPanel: Color(hex: style.panelTones.panel)
            case .siloRegister, .severanceHousing: style.sidebar
            }
        }
        .frame(maxWidth: embedded ? .infinity : min(640, max(560, programSize?.width ?? 640)),
               maxHeight: embedded ? .infinity : min(640, max(220, programSize?.height ?? 640)))
        .onExitCommand {
            if model.pendingInstall != nil { model.cancelInstall() } else { close() }
        }
    }

    private var catalogue: some View {
        VStack(spacing: 0) {
            if !embedded {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        if style.chrome == .pilotHUD { PilotOverline(text: "Spaces", style: style) }
                        SurfaceTitle("Explore agents", style: style, icon: .bot)
                        Text("Choose the agents in your bar, or install the ones you don’t have yet.")
                            .surfaceSubtitle(style)
                    }
                    Spacer(minLength: 12)
                    WorkspaceIconButton(icon: .close, label: "Close Explore Agents", style: style, size: 27, action: close)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
                .frame(minHeight: 72)
                SurfaceRule(style: style)
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(model.agentCatalogue.enumerated()), id: \.element.id) { index, space in
                        AgentRow(model: model, space: space, style: style.forSpace(space.id))
                            .workstationRegister(style, selected: false)
                        if index < model.agentCatalogue.count - 1 && style.chrome != .controlPanel {
                            rule.padding(.leading, 72).padding(.trailing, 24)
                        }
                    }
                }
                .padding(.vertical, 8)
            }
            SurfaceRule(style: style)
            HStack(spacing: 12) {
                // The screen's monospace runs wider, so on the CRT the note may take a second line.
                Text("Shell always stays in the bar. Removing an agent never uninstalls it.")
                    .font(style.uiFont(size: 11.5))
                    .foregroundStyle(style.secondary)
                    .lineLimit(style.onCRT ? 2 : 1)
                    .fixedSize(horizontal: false, vertical: style.onCRT)
                Spacer(minLength: 8)
                AgentActionButton(title: "Add Custom Space…", icon: .plus,
                                  kind: style.chrome == .pilotHUD ? .secondary : .quiet, style: style,
                                  action: model.showCustomSpaceEditor)
            }
            .padding(.leading, 24)
            .padding(.trailing, 28)
            .padding(.vertical, 10)
            .frame(minHeight: 52)
        }
    }

    private func close() { model.closeWindowOrSheet(.exploreAgents) }
    private var rule: some View {
        Rectangle().fill(style.chrome == .pilotHUD ? style.rim : style.border).frame(height: 1)
    }
}

/// Bespoke Severance MDR Explore Agents roster: uses the same cyan-on-navy CRT visual language as the tube,
/// with a filled title chip, bowed double rules, numbered agent dossiers, Severance bin keys and subtle
/// curved-glass geometry so the sheet reads as an authentic program running inside the monitor.
private struct SeveranceExploreAgents: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @Environment(\.severanceProgramSize) private var programSize
    @Environment(\.severanceProgramStrength) private var strength
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.embeddedInFloatingWindow) private var embedded

    @Environment(\.severanceModalExpanded) private var modalExpanded

    private let ink = Color(hex: SeverancePalette.ink)
    private let secondary = Color(hex: SeverancePalette.secondary)
    private let line = Color(hex: SeverancePalette.line)
    private let dialog = Color(hex: SeverancePalette.dialog)
    private let dialogBar = Color(hex: SeverancePalette.dialogBar)
    private let halo = Color(hex: SeverancePalette.halo)

    var body: some View {
        let agents = model.agentCatalogue
        let installedCount = agents.filter(\.resolution.isInstalled).count
        let inBarCount = agents.filter { model.isInBar($0.id) }.count

        VStack(spacing: 0) {
            SeveranceDossierBanner(
                title: "Explore Agents",
                subtitle: String(format: "%02d Installed · %02d Active In Bar", installedCount, inBarCount),
                badgeCode: "ROSTER: LIVE",
                useCrestMark: true,
                iconStyle: style.look.icons
            )

            // Numbered MDR agent dossier rows with generous breathing rhythm
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(agents.enumerated()), id: \.element.id) { index, space in
                        SeveranceAgentRow(
                            index: index + 1,
                            model: model,
                            space: space,
                            style: style.forSpace(space.id)
                        )
                        if index < agents.count - 1 {
                            Rectangle()
                                .fill(SeveranceDossierPalette.divider.opacity(0.55))
                                .frame(height: 1)
                                .padding(.horizontal, 24)
                        }
                    }
                }
                .padding(.vertical, 10)
            }
            .background(SeveranceDossierPalette.body)

            SeveranceDossierFooter(status: "Shell always stays in bar") {
                HStack(spacing: 10) {
                    SeveranceDossierActionButton(
                        title: "Add Custom Space…",
                        icon: .plus,
                        iconStyle: style.look.icons,
                        action: model.showCustomSpaceEditor
                    )
                    if embedded {
                        SeveranceDossierActionButton(title: "Done", primary: true, iconStyle: style.look.icons, action: close)
                    }
                }
            }
        }
        .foregroundStyle(ink)
        .background(SeveranceDossierPalette.body)
        .frame(
            maxWidth: embedded ? .infinity : min(modalExpanded ? 960 : 780, max(540, (programSize?.width ?? 780) - 16)),
            maxHeight: embedded ? .infinity : min(646, max(260, (programSize?.height ?? 646) - 16))
        )
        .onExitCommand(perform: close)
    }

    private func close() {
        model.closeWindowOrSheet(.exploreAgents)
    }
}

private struct SeveranceAgentRow: View {
    let index: Int
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle

    private let ink = Color(hex: SeverancePalette.ink)
    private let secondary = Color(hex: SeverancePalette.secondary)
    private let line = Color(hex: SeverancePalette.line)
    private let dialog = Color(hex: SeverancePalette.dialog)

    var body: some View {
        let installed = space.resolution.isInstalled
        let inBar = model.isInBar(space.id)
        let name = space.definition.name

        HStack(spacing: 16) {
            Text(String(format: "%02d", index))
                .font(SeveranceFace.font(13))
                .tracking(0.6)
                .foregroundStyle(secondary)
                .frame(width: 28, alignment: .leading)

            ZStack {
                Rectangle()
                    .fill(inBar ? ink.opacity(0.14) : Color.clear)
                Rectangle()
                    .strokeBorder(inBar ? ink : line.opacity(0.7), lineWidth: 1)
                SpaceMark(spaceID: space.id, size: 20, iconStyle: style.look.icons)
                    .foregroundStyle(installed ? ink : secondary)
            }
            .frame(width: 40, height: 40)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Text(name.uppercased())
                        .font(SeveranceFace.font(15))
                        .tracking(0.85)
                        .foregroundStyle(ink)
                    Text(inBar ? "ACTIVE" : installed ? "READY" : "MISSING")
                        .font(SeveranceFace.font(11.5))
                        .tracking(0.7)
                        .foregroundStyle(inBar ? dialog : secondary)
                        .padding(.horizontal, 7)
                        .frame(height: 20)
                        .background(inBar ? ink.opacity(0.88) : Color.clear, in: .rect(cornerRadius: 1.5))
                        .overlay {
                            if !inBar {
                                RoundedRectangle(cornerRadius: 1.5)
                                    .strokeBorder(line.opacity(0.65), lineWidth: 0.9)
                            }
                        }
                }
                if !space.definition.summary.isEmpty {
                    Text(space.definition.summary)
                        .font(SeveranceFace.font(13))
                        .foregroundStyle(secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .accessibilityElement(children: .combine)

            Spacer(minLength: 14)

            HStack(spacing: 10) {
                if model.installingSpaceIDs.contains(space.id) {
                    ProgressView().controlSize(.small).tint(ink)
                    Text("INSTALLING").font(SeveranceFace.font(11)).foregroundStyle(secondary)
                } else if !installed, model.installPlan(for: space.id) != nil {
                    AgentActionButton(
                        title: "Install…",
                        icon: .download,
                        kind: inBar ? .primary : .secondary,
                        style: style,
                        accessibilityLabel: "Install \(space.definition.cliName)"
                    ) {
                        model.requestInstall(spaceID: space.id)
                    }
                } else if !installed, let guide = CLIInstallPlan.guide(for: space.id) {
                    AgentActionButton(
                        title: "Install Guide",
                        icon: .externalLink,
                        style: style,
                        accessibilityLabel: "Open the \(space.definition.cliName) install guide"
                    ) {
                        model.openTerminalLink(.browser(guide))
                    }
                }

                if inBar {
                    AgentActionButton(
                        title: "Remove",
                        style: style,
                        accessibilityLabel: "Remove \(name) from the bar"
                    ) {
                        model.removeSpace(id: space.id)
                    }
                } else {
                    AgentActionButton(
                        title: "Add to Bar",
                        icon: .plus,
                        kind: installed ? .primary : .secondary,
                        style: style,
                        accessibilityLabel: "Add \(name) to the bar"
                    ) {
                        model.addSpace(id: space.id)
                    }
                }
            }
            .fixedSize()
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .frame(minHeight: 70)
    }
}

private struct AgentRow: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle

    var body: some View {
        let installed = space.resolution.isInstalled
        let inBar = model.isInBar(space.id)
        let name = space.definition.name
        HStack(spacing: 14) {
            AgentMarkTile(spaceID: space.id, style: style, size: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(style.chrome == .pilotHUD ? PilotType.tab(13.5, weight: .semibold) : style.uiFont(size: 13.5, weight: .semibold))
                if !space.definition.summary.isEmpty {
                    Text(space.definition.summary)
                        .font(style.uiFont(size: 12))
                        .foregroundStyle(style.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(status(installed: installed, inBar: inBar))
                    .font(style.chrome == .pilotHUD ? PilotType.value(10.5) : style.chrome == .controlPanel
                          ? style.monoFont(size: 10.5, weight: .medium) : style.uiFont(size: 11, weight: .medium))
                    .foregroundStyle(style.chrome == .pilotHUD || style.chrome == .controlPanel ? style.mist : style.secondary)
                    .help(space.resolution.binaryPath.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? space.definition.installHint)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                if model.installingSpaceIDs.contains(space.id) {
                    ProgressView().controlSize(.small)
                    Text("Installing").font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                } else if !installed, model.installPlan(for: space.id) != nil {
                    AgentActionButton(title: "Install…", icon: .download,
                                      kind: (inBar || style.chrome == .pilotHUD) ? .primary : .secondary, style: style,
                                      accessibilityLabel: "Install \(space.definition.cliName)") {
                        model.requestInstall(spaceID: space.id)
                    }
                } else if !installed, let guide = CLIInstallPlan.guide(for: space.id) {
                    AgentActionButton(title: "Install Guide", icon: .externalLink, style: style,
                                      accessibilityLabel: "Open the \(space.definition.cliName) install guide") {
                        model.openTerminalLink(.browser(guide))
                    }
                }
                if inBar {
                    AgentActionButton(title: "Remove", style: style, accessibilityLabel: "Remove \(name) from the bar") {
                        model.removeSpace(id: space.id)
                    }
                } else {
                    AgentActionButton(title: "Add to Bar", icon: .plus, kind: installed ? .primary : .secondary, style: style,
                                      accessibilityLabel: "Add \(name) to the bar") {
                        model.addSpace(id: space.id)
                    }
                }
            }
            .frame(minWidth: 196, alignment: .trailing)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 13)
        .frame(minHeight: 74)
    }

    private func status(installed: Bool, inBar: Bool) -> String {
        [installed ? "Installed" : "Not installed", inBar ? "In the bar" : "Not in the bar"].joined(separator: " · ")
    }
}

/// A Space's mark on a quiet tile, for lists and cards.
struct AgentMarkTile: View {
    let spaceID: String
    let style: WorkspaceStyle
    var size: CGFloat = 34

    var body: some View {
        if style.chrome == .pilotHUD {
            PilotMarkTile(spaceID: spaceID, style: style, size: size)
        } else {
            standard
        }
    }

    private var standard: some View {
        let controlPanel = style.chrome == .controlPanel
        let shape = RoundedRectangle(cornerRadius: style.controlRadius)
        return SpaceMark(spaceID: spaceID, size: size * 0.53, iconStyle: style.look.icons)
            .foregroundStyle(style.ink)
            .frame(width: size, height: size)
            .background {
                if controlPanel {
                    let tones = style.panelTones
                    ZStack(alignment: .top) {
                        Color(hex: tones.chipFill).opacity(style.isDark ? 0.82 : 0.94)
                        Rectangle()
                            .fill(Color(hex: tones.chipHighlight).opacity(tones.chipHighlightOpacity))
                            .frame(height: 1)
                    }
                    .clipShape(shape)
                } else {
                    shape.fill(style.elevated)
                }
            }
            .overlay {
                shape.strokeBorder(controlPanel ? style.panelHairline : style.border, lineWidth: 1)
            }
            .accessibilityHidden(true)
    }
}

/// A text button in the Look's tokens: primary on the accent, secondary outlined, quiet as plain text.
/// On the CRT it is one of the screen's bins: a lit plate for primary, an outlined bin for secondary, inverted while
/// pressed, with the palette's focus ring outside it.
struct AgentActionButton: View {
    enum Kind { case primary, secondary, quiet }

    let title: String
    var icon: WorkspaceIcon? = nil
    var kind: Kind = .secondary
    let style: WorkspaceStyle
    var accessibilityLabel: String? = nil
    let action: () -> Void

    @State private var hovered = false
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        switch style.chrome {
        case .severanceHousing:
            drawn(CRTBinButtonStyle(title: title, icon: icon, kind: kind, style: style, hovered: hovered,
                                    focused: focused, enabled: enabled))
        case .siloRegister: drawn(SiloActionButtonStyle(button: look, style: style))
        case .pilotHUD: drawn(PilotActionButtonStyle(button: look, style: style))
        case .controlPanel:
            let tones = style.panelTones
            Button(action: action) {
                HStack(spacing: 6) {
                    if let icon { CapsaGlyph(icon: icon, style: style.look.icons, size: 13) }
                    Text(title).lineLimit(1)
                }
                .font(style.uiFont(size: 12, weight: kind == .primary ? .semibold : .medium))
                .foregroundStyle(foreground)
                .padding(.horizontal, kind == .quiet ? 8 : 12)
                .frame(height: 28)
                .background {
                    ZStack(alignment: .top) {
                        background
                        if kind != .quiet || hovered {
                            Rectangle()
                                .fill(Color(hex: tones.chipHighlight).opacity(kind == .primary ? 0.16 : tones.chipHighlightOpacity))
                                .frame(height: 1)
                        }
                    }
                    .clipShape(plate)
                }
                .overlay { plate.strokeBorder(outline, lineWidth: 1) }
                .overlay {
                    if focused && ownRing {
                        RoundedRectangle(cornerRadius: style.ringRadius()).inset(by: -2.5).strokeBorder(style.focus, lineWidth: 1.5)
                    }
                }
                .contentShape(plate)
                .opacity(enabled ? 1 : 0.45)
            }
            .buttonStyle(.plain)
            .focused($focused)
            .focusEffectDisabled(ownRing)
            .onHover { hovered = $0 }
            .accessibilityLabel(accessibilityLabel ?? title)
        }
    }

    /// What a layout's own button style draws from.
    private var look: ActionButtonLook {
        ActionButtonLook(title: title, icon: icon, kind: kind, hovered: hovered, focused: focused, enabled: enabled)
    }

    /// The button drawn entirely by a layout's style, which draws its own focus ring.
    private func drawn<S: ButtonStyle>(_ buttonStyle: S) -> some View {
        Button(action: action) { EmptyView() }
            .buttonStyle(buttonStyle)
            .focused($focused)
            .focusEffectDisabled()
            .onHover { hovered = $0 }
            .accessibilityLabel(accessibilityLabel ?? title)
    }

    /// On the control panel (D-035) the buttons draw the panel's focus ring instead of the system's.
    private var ownRing: Bool { style.chrome == .controlPanel }
    /// The layout's control corner (D-036), flat or rounded like everything else in the window.
    private var plate: RoundedRectangle { RoundedRectangle(cornerRadius: style.controlRadius) }

    private var foreground: Color {
        switch kind {
        case .primary: style.accentInk
        case .secondary: style.ink
        case .quiet: hovered || focused ? style.ink : style.secondary
        }
    }

    private var background: Color {
        switch kind {
        case .primary: hovered ? style.accent.opacity(0.88) : style.accent
        case .secondary, .quiet: hovered ? style.elevated : .clear
        }
    }

    private var outline: Color {
        if focused { return kind == .primary ? style.ink : style.focus }
        return kind == .secondary ? style.border : .clear
    }
}

/// An action button's state, for a layout's own button style: its label, kind, and whether it is hovered, focused
/// and enabled.
struct ActionButtonLook {
    let title: String
    let icon: WorkspaceIcon?
    let kind: AgentActionButton.Kind
    let hovered: Bool
    let focused: Bool
    let enabled: Bool
}

/// A button drawn as one of the Severance screen's bins: the label in the screen's tracked capitals, an outlined
/// plate that lights on hover, a lit plate for the primary action, inverted while pressed.
private struct CRTBinButtonStyle: ButtonStyle {
    let title: String
    let icon: WorkspaceIcon?
    let kind: AgentActionButton.Kind
    let style: WorkspaceStyle
    let hovered: Bool
    let focused: Bool
    let enabled: Bool

    func makeBody(configuration: Configuration) -> some View {
        let lit = kind == .primary || configuration.isPressed
        let ink = style.ink
        let canvas = style.accentInk
        HStack(spacing: 6) {
            if let icon { CapsaGlyph(icon: icon, style: style.look.icons, size: 12) }
            Text(title.uppercased())
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .tracking(0.9)
                .lineLimit(1)
        }
        .foregroundStyle(lit ? canvas : kind == .quiet && !hovered && !focused ? style.secondary : ink)
        .padding(.horizontal, kind == .quiet ? 10 : 14)
        .frame(height: 30)
        .background(lit ? (hovered && !configuration.isPressed ? ink.opacity(0.88) : ink) : .clear,
                    in: .rect(cornerRadius: style.controlRadius))
        .overlay {
            RoundedRectangle(cornerRadius: style.controlRadius)
                .strokeBorder(lit || hovered ? ink : kind == .secondary ? style.border : .clear, lineWidth: 1)
        }
        .overlay {
            if focused {
                RoundedRectangle(cornerRadius: style.ringRadius()).inset(by: -3).strokeBorder(style.focus, lineWidth: 1.5)
            }
        }
        .contentShape(Rectangle())
        .opacity(enabled ? 1 : 0.45)
    }
}
