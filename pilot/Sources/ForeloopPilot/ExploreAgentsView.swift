import ForeloopCore
import SwiftUI

/// Every agent Foreloop knows, whether its CLI is installed, and whether it has a place in the bar. Adding or removing
/// one changes only the bar: CLIs stay installed and custom Spaces keep their definitions.
struct ExploreAgentsView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle

    var body: some View {
        VStack(spacing: 0) {
            WorkspaceScroll {
                VStack(spacing: 0) {
                    ForEach(model.agentCatalogue) { AgentRow(model: model, space: $0, style: style.forSpace($0.id)) }
                }
                .padding(.top, -LineWeight.rule)
                .clipped()
            }
            WorkspaceRule(.frame)
            HStack(spacing: Gap.inside) {
                Text(InterfaceLanguage.text("Shell always stays in the bar. Removing an agent never uninstalls it."))
                    .foregroundStyle(style.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Gap.close)
                WorkspaceButton("Add Custom Space…", icon: .plus, action: model.showCustomSpaceEditor)
            }
            .padding(.horizontal, style.gaps.group)
            .frame(minHeight: Height.header)
        }
        .foregroundStyle(style.ink)
        .background {
            switch style.chrome {
            case .pilotHUD: Color(hex: style.pilot.panel)
            case .controlPanel: Color(hex: style.panelTones.panel)
            case .siloRegister: SiloColors(style.siloTheme).ground
            case .severanceHousing: SeveranceDossierPalette.body
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onExitCommand {
            model.closeWindowOrSheet(.exploreAgents)
        }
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
        HStack(spacing: Gap.inside) {
            AgentMarkTile(spaceID: space.id, style: style, size: PortraitSize.row)
            VStack(alignment: .leading, spacing: Gap.hair) {
                HStack(spacing: Gap.close) {
                    Text(verbatim: name).font(style.titleFont(.text)).lineLimit(1)
                    // Only what is out of the ordinary is worth a word.
                    if !installed { WorkspaceTag(text: InterfaceLanguage.text("Not installed")) }
                }
                if !space.definition.summary.isEmpty {
                    Text(InterfaceLanguage.text(space.definition.summary)).font(style.uiFont(.label)).foregroundStyle(style.secondary).lineLimit(1)
                }
            }
            .help(space.resolution.binaryPath.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? space.definition.installHint)
            .accessibilityElement(children: .combine)
            Spacer(minLength: Gap.inside)
            HStack(spacing: Gap.close) {
                if model.installingSpaceIDs.contains(space.id) {
                    WorkspaceProgress(label: InterfaceLanguage.text("Installing"))
                } else if !installed, model.installPlan(for: space.id) != nil {
                    WorkspaceButton("Install…", icon: .download, role: inBar ? .primary : .secondary, spoken: InterfaceLanguage.format("Install %@", space.definition.cliName)) {
                        model.requestInstall(spaceID: space.id)
                    }
                } else if !installed, let guide = CLIInstallPlan.guide(for: space.id) {
                    WorkspaceButton("Install Guide", icon: .externalLink, spoken: InterfaceLanguage.format("Open the %@ install guide", space.definition.cliName)) {
                        model.openTerminalLink(.browser(guide))
                    }
                }
                // Both answers stand in one column, as wide as the longer of them in any language.
                WorkspaceButton("Add to Bar", icon: .plus) {}.hidden().accessibilityHidden(true).overlay(alignment: .trailing) {
                    if inBar {
                        WorkspaceButton("Remove", role: .quiet, spoken: InterfaceLanguage.format("Remove %@ from the bar", name)) { model.removeSpace(id: space.id) }
                    } else {
                        WorkspaceButton("Add to Bar", icon: .plus, role: installed ? .primary : .secondary, fills: true, spoken: InterfaceLanguage.format("Add %@ to the bar", name)) {
                            model.addSpace(id: space.id)
                        }
                    }
                }
            }
            .fixedSize()
        }
        .settingRow()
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
                        Color(hex: tones.chipFill).opacity(style.isDark ? Light.full : Light.full)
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
                shape.strokeBorder(controlPanel ? style.panelHairline : style.border, lineWidth: LineWeight.rule)
            }
            .accessibilityHidden(true)
    }
}
