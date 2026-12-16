import AppKit
import ForeloopCore
import SwiftUI

/// The rule stays two points wide, with a wider mouse target and a keyboard-adjustable grip.
struct SpacePairDivider: View {
    let style: WorkspaceStyle
    let fraction: Double
    let usableWidth: CGFloat
    let preview: (Double?) -> Void
    let save: (Double) -> Void
    var label = InterfaceLanguage.text("Left Space width")
    var hint = InterfaceLanguage.text("Resize the two Spaces")
    @FocusState private var focused: Bool
    @State private var start: Double?
    @State private var hover = false

    var body: some View {
        ZStack {
            Rectangle().fill(style.spacePairRule).frame(width: 2)
            HStack(spacing: Gap.hair) {
                Rectangle().frame(width: 1, height: 13)
                Rectangle().frame(width: 1, height: 13)
            }
            .foregroundStyle(style.ink)
            .frame(width: 10, height: 28)
            .background(style.elevated)
            .overlay { Rectangle().strokeBorder(focused ? style.focus : style.spacePairRule, lineWidth: focused ? LineWeight.strong : LineWeight.rule) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .focusable().focused($focused).focusEffectDisabled()
        .onMoveCommand { direction in
            switch direction {
            case .left: save(fraction - 0.05)
            case .right: save(fraction + 0.05)
            default: break
            }
        }
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                if start == nil { start = fraction }
                preview((start ?? fraction) + value.translation.width / max(usableWidth, 1))
            }
            .onEnded { value in
                save((start ?? fraction) + value.translation.width / max(usableWidth, 1))
                start = nil
            })
        .onHover { active in
            guard active != hover else { return }
            hover = active
            if active { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
        }
        .onDisappear {
            if hover { NSCursor.pop(); hover = false }
            if start != nil { preview(nil); start = nil }
        }
        .accessibilityRepresentation {
            Slider(value: Binding(get: { fraction }, set: { save($0) }), in: 0.35...0.65, step: 0.05) { Text(label) }
                .accessibilityValue(InterfaceLanguage.format("%@ percent", String(Int((fraction * 100).rounded()))))
        }
        .help(hint)
    }
}
