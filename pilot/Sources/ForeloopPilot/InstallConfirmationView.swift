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
        WorkspaceDialog(title: InterfaceLanguage.format("Install %@?", plan.platform), icon: .download, width: style.grid.form) {
            HStack(spacing: Gap.inside) {
                AgentMarkTile(spaceID: plan.spaceID ?? SpaceBar.permanentID, style: style, size: Height.header)
                SheetNote("Nothing runs until you choose Install.")
            }
            VStack(alignment: .leading, spacing: Gap.close) {
                FieldLabel("Command")
                SheetText(text: plan.command, inset: true)
                    .accessibilityLabel(InterfaceLanguage.spoken(InterfaceLanguage.text("Command"), about: plan.command))
            }
            // The names share one column, as wide as the longest of them in the person's language.
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Gap.inside, verticalSpacing: Gap.close) {
                if let source = plan.source {
                    fact("From") {
                        HStack(alignment: .firstTextBaseline, spacing: Gap.inside) {
                            Text(verbatim: InterfaceLanguage.text(source)).fixedSize(horizontal: false, vertical: true)
                            if let guide = plan.guide {
                                WorkspaceButton("Install Guide", icon: .externalLink, role: .quiet, size: .small) { model.openTerminalLink(.browser(guide)) }
                                    .controls(about: plan.platform)
                                    .help(guide.absoluteString)
                            }
                        }
                    }
                }
                if let binary = plan.binary { fact("Provides") { Text(verbatim: binary).font(style.monoFont(.text)) } }
                fact("Runs in") {
                    Text(verbatim: InterfaceLanguage.format("%@’s terminal in Foreloop, where you can watch it and stop it", spaceName))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(style.uiFont(.text))
        } answers: {
            WorkspaceButton("Cancel", action: model.cancelInstall)
                .keyboardShortcut(.cancelAction)
            WorkspaceButton("Install", icon: .download, role: .primary, action: model.approveInstall).controls(about: plan.platform)
        }
        .background(style.sheetGround)
        .onExitCommand(perform: model.cancelInstall)
    }

    private func fact(_ name: String, @ViewBuilder _ value: () -> some View) -> some View {
        GridRow {
            FieldLabel(name).fixedSize()
            value()
        }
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
        let actions = compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: Gap.close))
                              : AnyLayout(HStackLayout(spacing: Gap.close))
        return VStack(alignment: .leading, spacing: compact ? Gap.inside : style.gaps.group) {
            HStack(alignment: .center, spacing: Gap.inside) {
                AgentMarkTile(spaceID: space.id, style: style, size: 38)
                VStack(alignment: .leading, spacing: Gap.hair) {
                    SectionTitle(InterfaceLanguage.format("%@ isn’t installed", definition.cliName), lineLimit: nil)
                        .fixedSize(horizontal: false, vertical: true)
                    if !definition.summary.isEmpty {
                        Text(verbatim: InterfaceLanguage.text(definition.summary))
                            .font(style.uiFont(.text))
                            .foregroundStyle(style.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            SheetText(text: plan?.command ?? definition.installHint, inset: true)
                .accessibilityLabel(InterfaceLanguage.spoken(InterfaceLanguage.text("Install command"), about: plan?.command ?? definition.installHint))
            if let notice = model.installNotices[space.id] {
                SheetNote(notice, alert: true)
            }
            actions {
                if model.installingSpaceIDs.contains(space.id) {
                    WorkspaceProgress(label: "Installing")
                } else if plan != nil {
                    WorkspaceButton("Install…", icon: .download, role: .primary,
                                    spoken: InterfaceLanguage.format("Install %@", definition.cliName)) {
                        model.requestInstall(spaceID: space.id)
                    }
                }
                if let guide {
                    WorkspaceButton("Install Guide", icon: .externalLink,
                                    spoken: InterfaceLanguage.format("Open the %@ install guide", definition.cliName)) {
                        model.openTerminalLink(.browser(guide))
                    }
                }
                if !compact { Spacer(minLength: Gap.close) }
                if space.id != SpaceBar.permanentID {
                    WorkspaceButton("Remove from Bar", role: .quiet,
                                    spoken: InterfaceLanguage.format("Remove %@ from the bar", definition.name)) {
                        model.removeSpace(id: space.id)
                    }
                }
            }
        }
        .foregroundStyle(style.ink)
        .padding(compact ? Gap.inside : style.gaps.group)
        .frame(maxWidth: 540, alignment: .leading)
        .background {
            if style.chrome != .pilotHUD {
                RoundedRectangle(cornerRadius: style.chrome == .controlPanel ? style.workstationRadius : style.modalRadius)
                    .fill(style.chrome == .controlPanel ? style.panelFill : style.consoleReadout)
                    .strokeBorder(style.chrome == .controlPanel ? style.panelHairline : style.border, lineWidth: LineWeight.rule)
            }
        }
        .modifier(PilotRegisterCard(style: style, selected: true))
        .overlay {
            if style.chrome == .controlPanel {
                CornerBrackets(arm: 10)
                    .stroke(style.bracket, lineWidth: LineWeight.rule)
                    .padding(LineWeight.rule)
                    .allowsHitTesting(false)
            }
        }
        .padding(Gap.inside)
    }
}
