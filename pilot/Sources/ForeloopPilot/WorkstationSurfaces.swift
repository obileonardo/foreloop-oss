import SwiftUI

/// The symbol bay and reversible name strip share the terminal drawing's identification block.
struct WorkstationTitlePlate: View {
    let title: String
    let icon: WorkspaceIcon
    let style: WorkspaceStyle
    var active = true
    var titleSize: CGFloat = 13

    var body: some View {
        HStack(spacing: 0) {
            CapsaGlyph(icon: icon, style: style.look.icons, size: 18, layout: .workstation)
                .foregroundStyle(active ? style.drawingStamp : style.mist)
                .frame(width: 32, height: 28)
                .background(style.drawingSurface)
            Rectangle().fill(style.bracket).frame(width: 1)
            Text(title)
                .font(style.uiFont(size: titleSize, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .foregroundStyle(active ? style.drawingSurface : style.ink)
                .background(active ? style.drawingStamp : style.drawingSurface)
        }
        .frame(height: 28)
        .overlay { Rectangle().strokeBorder(style.bracket, lineWidth: 1).accessibilityHidden(true) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// Each roster entry is a register in the Workstation. The index notch keeps the selected row identifiable in Mono Grid.
    @ViewBuilder func workstationRegister(_ style: WorkspaceStyle, selected: Bool) -> some View {
        if style.chrome == .controlPanel {
            self
                .background(selected ? style.mist.opacity(style.isDark ? 0.13 : 0.07) : Color.clear)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(style.panelHairline).frame(height: 1)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                .overlay(alignment: .leading) {
                    if selected {
                        Canvas { context, size in
                            var notch = Path()
                            notch.move(to: .zero)
                            notch.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                            notch.addLine(to: CGPoint(x: 0, y: size.height))
                            notch.closeSubpath()
                            context.fill(notch, with: .color(style.drawingStamp))
                        }
                        .frame(width: 4, height: 10)
                        .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
        } else {
            self
        }
    }
}

/// Independently labelled action keys, after the Airlock OPEN/CLOSE panel. The model owns the default answer.
struct WorkstationConfirmationKey: View {
    let title: String
    let isDefault: Bool
    let cancels: Bool
    let style: WorkspaceStyle
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                    .font(style.uiFont(size: 13, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isDefault || cancels {
                    Text(isDefault ? "↵" : "esc")
                        .font(style.monoFont(size: 10, weight: .medium))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(isDefault ? style.drawingSurface : style.ink)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .frame(minHeight: 34)
            .background(isDefault ? style.drawingStamp : hovered ? style.elevated : style.drawingSurface)
            .overlay { Rectangle().strokeBorder(hovered || isDefault ? style.drawingStamp : style.bracket) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .surfaceFocusRing(style)
        .accessibilityLabel(title)
        .keyboardShortcut(isDefault ? .defaultAction : cancels ? .cancelAction : nil)
        .onHover { hovered = $0 }
    }
}
