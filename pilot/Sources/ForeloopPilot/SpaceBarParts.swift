import ForeloopCore
import SwiftUI

extension View {
    /// The shortcut and state in the tooltip and VoiceOver hint, and the Space's bar actions in its context menu.
    @MainActor
    func spaceKeyDetails(_ space: SpaceRuntime, model: PilotModel, showsAttentionOverlay: Bool = true) -> some View {
        let shortcut = model.spaceShortcut(for: space.id)
        let status = spaceStatusLabel(space, model.spaceMeter(for: space.id))
        let help = ([space.definition.name, status] + [shortcut?.label].compactMap { $0 }).joined(separator: " · ")
        let style = model.workspaceStyle
        return self
            .overlay {
                if showsAttentionOverlay {
                    SpaceAttentionMark(space: space, palette: AttentionPalette(style: style), radius: style.controlRadius,
                                       icons: style.look.icons)
                }
            }
            .help(help)
            .accessibilityHint(shortcut.map { "\($0.spokenLabel) switches to this Space." } ?? "")
            .contextMenu {
                Button(InterfaceLanguage.format("Remove %@ from Bar", space.definition.name)) { model.removeSpace(id: space.id) }
                    .disabled(space.id == SpaceBar.permanentID)
                Button(InterfaceLanguage.text("Explore Agents") + "…", action: model.showExploreAgents)
            }
    }
}

