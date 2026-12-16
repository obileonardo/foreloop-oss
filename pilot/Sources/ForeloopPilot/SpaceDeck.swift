import ForeloopCore
import SwiftUI

/// The sheet's bottom index keeps its two actions in view while additional Spaces scroll in the middle.
struct SpaceDeck: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    let compact: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let spaces = model.barSpaces
        GeometryReader { bank in
            let inset: CGFloat = compact ? 4 : 5
            let width = max(1, bank.size.width - 2 * inset)
            let narrow = bank.size.width < 500
            let endWidth = min(compact ? 130 : 174, width / CGFloat(max(3, spaces.count + 2)))
            let leading = narrow ? 40 : compact ? min(86, endWidth) : endWidth
            let trailing = narrow ? 40 : compact ? 146 : endWidth
            let available = max(1, width - leading - trailing)
            let layout = SpaceKeyWidths(available: available, count: spaces.count,
                                        minimum: narrow ? 94 : compact ? 114 : 131)
            let cell = layout.cell
            HStack(spacing: 0) {
                ControlKey(icon: .layers, title: InterfaceLanguage.text("Spaces"), style: style, compact: narrow, action: model.openCommandPalette)
                    .frame(width: leading)
                    .help(InterfaceLanguage.text("Switch Space") + " (\(model.shortcut(.commandPalette).label))")
                    .accessibilityHint(InterfaceLanguage.text("Shows every Space"))
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(spacing: 0) {
                            ForEach(spaces) { space in
                                ControlSpaceKey(space: space, selected: space.id == model.activeSpaceID, compact: compact,
                                                style: style.forSpace(space.id), meter: model.spaceMeter(for: space.id),
                                                shortcut: showsShortcut(cell) ? model.spaceShortcut(for: space.id)?.label : nil) {
                                    model.selectSpace(id: space.id)
                                }
                                .spaceKeyDetails(space, model: model)
                                .frame(width: cell).id(space.id)
                            }
                        }
                        .frame(height: max(1, bank.size.height - 2 * inset))
                        .scrollTargetLayout()
                    }
                    .scrollIndicators(.hidden)
                    .scrollTargetBehavior(.viewAligned)
                    .onChange(of: model.activeSpaceID, initial: true) { old, id in
                        guard layout.scrolls else { return }
                        withAnimation(reduceMotion || old == id ? nil : WorkspaceMotion.enter(MotionStep.state)) {
                            proxy.scrollTo(id)
                        }
                    }
                    .onChange(of: layout) { _, _ in proxy.scrollTo(model.activeSpaceID) }
                }
                ControlKey(icon: .plus, title: InterfaceLanguage.text("Explore agents"), style: style, compact: narrow, action: model.showExploreAgents)
                    .frame(width: trailing)
                    .help(InterfaceLanguage.text("Explore agents: add agents to the bar or install their CLIs"))
            }
            .padding(inset)
        }
        .frame(height: compact ? 50 : 62)
        .background(Color(hex: style.isDark ? style.panelTones.backdropBottom : style.panelTones.chipBorder))
        .overlay {
            Rectangle().strokeBorder(style.bracket, lineWidth: 1)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    private func showsShortcut(_ cell: CGFloat) -> Bool { !compact && cell >= 131 }
}
