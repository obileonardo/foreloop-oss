import ForeloopCore
import SwiftUI

/// The inside of a Space key: the maker's mark, the Space name and, when the Space reports usage, its quota ring.
/// A running session shows as a small dot under the mark, as the Dock marks a running app.
struct SpaceKeyFace: View {
    @ObservedObject var space: SpaceRuntime
    let style: WorkspaceStyle
    let ink: Color
    let meter: SpaceMeterReading?
    var selected = false
    var markSize: CGFloat = 16
    var nameSize: CGFloat = 12.5

    var body: some View {
        HStack(spacing: 9) {
            SpaceMark(spaceID: space.id, size: markSize, iconStyle: style.look.icons)
                .overlay(alignment: .bottom) {
                    if space.isRunning {
                        RoundedRectangle(cornerRadius: style.indicatorRadius)
                            .fill(ink.opacity(selected ? 1 : 0.8))
                            .frame(width: 4, height: 4)
                            .offset(y: 7)
                    }
                }
            Text(space.definition.name)
                .font(style.uiFont(size: nameSize, weight: selected ? .semibold : .medium))
                .lineLimit(1)
            Spacer(minLength: 0)
            if let meter {
                SpaceUsageRing(meter: meter, tint: selected ? ink : style.focus)
            }
        }
        .foregroundStyle(ink)
    }
}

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

/// The trailing bar item that opens Explore Agents, where agents are added to the bar or installed.
struct ExploreAgentsKey: View {
    let style: WorkspaceStyle
    var showsLabel = true
    var height: CGFloat = 44
    let action: () -> Void

    @State private var hovered = false
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                CapsaGlyph(icon: .plus, style: style.look.icons, size: 14)
                if showsLabel {
                    Text(InterfaceLanguage.text("Explore agents"))
                        .font(style.uiFont(size: 12, weight: .medium))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(hovered || focused ? style.ink : style.secondary)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: showsLabel ? .leading : .center)
            .frame(height: height)
            .background(hovered ? style.elevated : .clear)
            .overlay {
                if focused { Rectangle().strokeBorder(style.focus, lineWidth: 1).padding(2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($focused)
        .onHover { hovered = $0 }
        .help("Explore agents: add agents to the bar or install their CLIs")
        .accessibilityLabel(InterfaceLanguage.text("Explore agents"))
    }
}
