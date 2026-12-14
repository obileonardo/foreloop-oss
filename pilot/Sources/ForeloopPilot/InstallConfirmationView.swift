import ForeloopCore
import SwiftUI

/// The exact install command, where it comes from and what it provides. Nothing runs until the person chooses Install;
/// then it runs in the Space's own terminal, where they can watch it and stop it.
struct InstallConfirmationView: View {
    @ObservedObject var model: PilotModel
    let plan: CLIInstallPlan
    let style: WorkspaceStyle

    private var spaceName: String {
        plan.spaceID.flatMap { id in model.spaces.first { $0.id == id }?.definition.name } ?? "Shell"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                AgentMarkTile(spaceID: plan.spaceID ?? SpaceBar.permanentID, style: style, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    SurfaceTitle("Install \(plan.platform)?", style: style)
                    Text("Nothing runs until you choose Install.")
                        .surfaceSubtitle(style)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 26)
            .padding(.top, 26)
            .padding(.bottom, 20)

            VStack(alignment: .leading, spacing: 9) {
                Text("Command").font(style.uiFont(size: 11.5, weight: .medium)).foregroundStyle(style.secondary)
                Text(plan.command)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(style.consoleReadout, in: .rect(cornerRadius: style.controlRadius))
                    .overlay {
                        RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.border, lineWidth: 1)
                    }
                    .accessibilityLabel("Command: \(plan.command)")
            }
            .padding(.horizontal, 26)

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 10) {
                if let source = plan.source {
                    GridRow {
                        label("From")
                        HStack(spacing: 10) {
                            Text(source)
                            if let guide = plan.guide {
                                AgentActionButton(title: "Install Guide", icon: .externalLink, kind: .quiet, style: style,
                                                  accessibilityLabel: "Open the \(plan.platform) install guide") {
                                    model.openTerminalLink(.browser(guide))
                                }
                                .help(guide.absoluteString)
                            }
                        }
                    }
                }
                if let binary = plan.binary {
                    GridRow {
                        label("Provides")
                        Text("The \(Text(binary).font(.system(size: 12, design: .monospaced))) command")
                    }
                }
                GridRow {
                    label("Runs in")
                    Text("\(spaceName)’s terminal in Foreloop, where you can watch it and stop it")
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .font(style.uiFont(size: 12.5))
            .padding(.horizontal, 26)
            .padding(.top, 20)
            .padding(.bottom, 24)

            SurfaceRule(style: style)
            HStack(spacing: 12) {
                Spacer()
                AgentActionButton(title: "Cancel", style: style, action: model.cancelInstall)
                    .keyboardShortcut(.cancelAction)
                AgentActionButton(title: "Install", icon: .download, kind: .primary, style: style,
                                  accessibilityLabel: "Install \(plan.platform)", action: model.approveInstall)
            }
            .padding(.horizontal, 26)
            .frame(height: 60)
        }
        .foregroundStyle(style.ink)
        .background(style.onCRT ? SeveranceDossierPalette.body : style.chrome == .controlPanel ? Color(hex: style.panelTones.panel) : style.sidebar)
        .onExitCommand(perform: model.cancelInstall)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(style.uiFont(size: 11.5, weight: .medium))
            .foregroundStyle(style.secondary)
            .gridColumnAlignment(.trailing)
    }
}

/// Shown in place of a terminal when a Space's CLI isn't installed: what it is, the command that installs it,
/// and the ways forward.
struct MissingCLICard: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < 460
            ViewThatFits(in: .vertical) {
                card(compact: compact).fixedSize(horizontal: false, vertical: true)
                ScrollView { card(compact: compact) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task(id: space.id) { model.checkInstallAgain(spaceID: space.id) }
    }

    private func card(compact: Bool) -> some View {
        let definition = space.definition
        let plan = model.installPlan(for: space.id)
        let guide = CLIInstallPlan.guide(for: space.id)
        let actions = compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                              : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: compact ? 10 : 16) {
            HStack(alignment: .center, spacing: 12) {
                AgentMarkTile(spaceID: space.id, style: style, size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(definition.cliName) isn’t installed")
                        .font(style.uiFont(size: 14, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    if !definition.summary.isEmpty {
                        Text(definition.summary)
                            .font(style.uiFont(size: 12))
                            .foregroundStyle(style.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Text(plan?.command ?? definition.installHint)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(style.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(style.shell, in: .rect(cornerRadius: style.controlRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.border, lineWidth: 1)
                }
                .accessibilityLabel("Install command: \(plan?.command ?? definition.installHint)")
            if let notice = model.installNotices[space.id] {
                Text(notice)
                    .font(style.uiFont(size: 12))
                    .foregroundStyle(style.alert)
                    .fixedSize(horizontal: false, vertical: true)
            }
            actions {
                if model.installingSpaceIDs.contains(space.id) {
                    ProgressView().controlSize(.small)
                    Text("Installing").font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                } else if plan != nil {
                    AgentActionButton(title: "Install…", icon: .download, kind: .primary, style: style,
                                      accessibilityLabel: "Install \(definition.cliName)") {
                        model.requestInstall(spaceID: space.id)
                    }
                }
                if let guide {
                    AgentActionButton(title: "Install Guide", icon: .externalLink, style: style,
                                      accessibilityLabel: "Open the \(definition.cliName) install guide") {
                        model.openTerminalLink(.browser(guide))
                    }
                }
                if !compact { Spacer(minLength: 8) }
                if space.id != SpaceBar.permanentID {
                    AgentActionButton(title: "Remove from Bar", kind: .quiet, style: style,
                                      accessibilityLabel: "Remove \(definition.name) from the bar") {
                        model.removeSpace(id: space.id)
                    }
                }
            }
        }
        .foregroundStyle(style.ink)
        .padding(compact ? 12 : 18)
        .frame(maxWidth: 540, alignment: .leading)
        .background {
            if style.chrome != .pilotHUD {
                RoundedRectangle(cornerRadius: style.chrome == .controlPanel ? style.workstationRadius : style.modalRadius)
                    .fill(style.chrome == .controlPanel ? style.panelFill : style.consoleReadout)
                    .strokeBorder(style.chrome == .controlPanel ? style.panelHairline : style.border, lineWidth: 1)
            }
        }
        .modifier(PilotRegisterCard(style: style, selected: true))
        .overlay {
            if style.chrome == .controlPanel {
                CornerBrackets(arm: 10)
                    .stroke(style.bracket, lineWidth: 1.25)
                    .padding(0.625)
                    .allowsHitTesting(false)
            }
        }
        .padding(12)
    }
}
