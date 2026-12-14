import ForeloopCore
import SwiftUI

struct SpaceViewport<Placeholder: View>: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @ViewBuilder var placeholder: (SpaceRuntime) -> Placeholder

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let overview = model.showSpaceOverview
            let bar = model.barSpaces
            let grid = OverviewGrid(size: size, count: bar.count)
            let pair = overview ? nil : model.spacePair
            let usable = max(0, size.width - 2)
            let leftWidth = model.leftSpaceWidth(usableWidth: usable)
            let heading = SpacePairHeader.height(for: style.chrome)
            ZStack {
                if overview {
                    style.rail
                    ForEach(Array(bar.indices), id: \.self) { index in
                        let tile = grid.tile(index)
                        Rectangle().fill(style.terminal)
                            .frame(width: tile.width, height: tile.height)
                            .position(x: tile.midX, y: tile.midY)
                    }
                }
                // Every Space's terminals stay mounted; the overview tiles follow the bar.
                ForEach(model.spaces) { space in
                    let index = bar.firstIndex { $0.id == space.id }
                    let tile = grid.tile(index ?? 0)
                    let scale = max(0.01, min(tile.width / max(1, size.width), (tile.height - grid.caption) / max(1, size.height)))
                    let paired = pair?.contains(space.id) == true
                    let right = paired && pair?.right == space.id
                    let rect = paired ? CGRect(x: right ? leftWidth + 2 : 0, y: heading,
                                               width: right ? usable - leftWidth : leftWidth, height: max(0, size.height - heading))
                                      : CGRect(origin: .zero, size: size)
                    let visible = overview ? index != nil : model.isVisibleSpace(space.id)
                    SpaceTerminals(space: space, model: model, visible: visible, focused: space.id == model.activeSpaceID, style: style,
                                   mode: model.workspaceMode)
                        .overlay {
                            if visible && !overview {
                                if space.terminalState == nil {
                                    placeholder(space)
                                } else if style.onCRT && (space.terminalStatus == .starting || SeveranceRolodexLoader.probeLoadingOverlay) {
                                    ZStack {
                                        Color(hex: SeverancePalette.glassEdge).opacity(0.88)
                                        SeveranceRolodexLoader(
                                            label: space.definition.name,
                                            subtitle: "LOADING TERMINAL SESSION",
                                            tabCode: String(format: "%02d", (index ?? 0) + 1),
                                            scale: 1.18
                                        )
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .transition(.opacity)
                                }
                            }
                        }
                        .frame(width: rect.width, height: rect.height)
                        .clipped()
                        .scaleEffect(overview ? scale : 1)
                        .position(x: overview ? tile.midX : rect.midX,
                                  y: overview ? tile.minY + size.height * scale / 2 : rect.midY)
                        .allowsHitTesting(!overview && visible)
                        .accessibilityHidden(overview || !visible)
                    if paired {
                        SpacePairHeader(model: model, space: space, style: style, right: right)
                            .frame(width: rect.width, height: heading)
                            .position(x: rect.midX, y: heading / 2)
                    }
                }
                if let pair {
                    SpacePairDivider(style: style, fraction: pair.displayedFraction(width: usable), usableWidth: usable,
                                     preview: { model.previewSpacePairFraction = $0 }, save: { model.resizeSpacePair(to: $0); model.previewSpacePairFraction = nil })
                        .frame(width: 12, height: size.height)
                        .position(x: leftWidth + 1, y: size.height / 2)
                }
                if overview {
                    ForEach(Array(bar.enumerated()), id: \.element.id) { index, space in
                        let tile = grid.tile(index)
                        OverviewSpaceButton(space: space, selected: space.id == model.activeSpaceID,
                                            style: style, caption: grid.caption) { model.selectSpace(id: space.id) }
                            .frame(width: tile.width, height: tile.height)
                            .position(x: tile.midX, y: tile.midY)
                    }
                }
            }
            .onChange(of: pair?.left) { model.previewSpacePairFraction = nil }
            .onChange(of: pair?.right) { model.previewSpacePairFraction = nil }
        }
    }

    private struct OverviewGrid {
        let gap: CGFloat = 8
        let inset: CGFloat = 10
        let count: Int
        let columns: Int
        let width: CGFloat
        let height: CGFloat
        var caption: CGFloat { min(30, height * 0.36) }

        init(size: CGSize, count: Int) {
            // Even out the rows (five Spaces are three plus two) and keep the last row centred.
            let limit = min(max(1, count), size.width >= 760 ? 4 : 3)
            let lines = max(1, (count + limit - 1) / limit)
            columns = max(1, (count + lines - 1) / lines)
            self.count = count
            let rows = max(1, (count + columns - 1) / columns)
            width = max(1, (size.width - 2 * inset - CGFloat(columns - 1) * gap) / CGFloat(columns))
            height = max(1, (size.height - 2 * inset - CGFloat(rows - 1) * gap) / CGFloat(rows))
        }

        func tile(_ index: Int) -> CGRect {
            let inRow = min(columns, count - (index / columns) * columns)
            let origin = inset + CGFloat(columns - inRow) * (width + gap) / 2
            return CGRect(x: origin + CGFloat(index % columns) * (width + gap),
                   y: inset + CGFloat(index / columns) * (height + gap), width: width, height: height)
        }
    }
}

private struct OverviewSpaceButton: View {
    @ObservedObject var space: SpaceRuntime
    let selected: Bool
    let style: WorkspaceStyle
    let caption: CGFloat
    let action: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                if space.terminalState == nil {
                    Text(space.terminalStatus.rawValue)
                        .font(style.uiFont(size: 11)).foregroundStyle(style.secondary).lineLimit(1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Spacer(minLength: 0)
                }
                HStack(spacing: 6) {
                    SpaceMark(spaceID: space.id, size: 13, iconStyle: style.look.icons)
                    Text(space.definition.name).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(style.uiFont(size: 11, weight: .semibold))
                .padding(.horizontal, 8).frame(height: caption)
                .background(style.consoleReadout)
            }
            .foregroundStyle(style.ink)
            .contentShape(Rectangle())
            .overlay { Rectangle().strokeBorder(focused || selected ? style.focus : style.border, lineWidth: focused ? 2 : 1) }
        }
        .buttonStyle(.plain)
        .focused($focused)
        .onAppear { if selected { focused = true } }
        .accessibilityLabel(space.definition.name + ", " + space.terminalStatus.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
