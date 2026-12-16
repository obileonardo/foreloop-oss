import ForeloopCore
import SwiftUI

extension View {
    /// Each roster entry is a register in the Workstation. The index notch keeps the selected row identifiable in Mono Grid.
    @ViewBuilder func workstationRegister(_ style: WorkspaceStyle, selected: Bool) -> some View {
        if style.chrome == .controlPanel {
            self
                .background(selected ? style.mist.opacity(style.isDark ? Light.soft : Light.faint) : Color.clear)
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
