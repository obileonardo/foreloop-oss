import AppKit
import ForeloopCore
import SwiftUI

final class PickerMenuItem: NSMenuItem {
    private var cue = RetroCue.taskFilter
    private var choose: @MainActor () -> Void = {}

    convenience init(title: String, selected: Bool, cue: RetroCue = .taskFilter, choose: @escaping @MainActor () -> Void) {
        self.init(title: title, action: #selector(selectItem), keyEquivalent: "")
        self.target = self
        self.state = selected ? .on : .off
        self.cue = cue
        self.choose = choose
    }

    @objc private func selectItem() {
        let (cue, choose) = (cue, choose)
        MainActor.assumeIsolated { InterfaceSounds.shared.press(cue) { choose() } }
    }
}

/// A value along a line, in the layout's own instrument: a ruler, a row of cells, a bin filling, a tape. It takes a drag, a
/// click anywhere on it, the arrow keys and VoiceOver.
struct WorkspaceSlider: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    let valueText: String
    let style: WorkspaceStyle

    @State private var hovered = false
    @GestureState private var held = false
    @FocusState private var focused: Bool

    private static let thumb: CGFloat = 10

    private var span: Double { max(0.0001, range.upperBound - range.lowerBound) }
    private var fraction: Double { min(1, max(0, (value - range.lowerBound) / span)) }

    var body: some View {
        GeometryReader { geometry in
            let travel = max(1, geometry.size.width - Self.thumb)
            ZStack(alignment: .leading) {
                SliderTrack(filled: Self.thumb / 2 + travel * fraction, style: style)
                ControlFace(role: .primary, state: ControlState(hovered: hovered, pressed: held))
                    .frame(width: Self.thumb, height: Height.tag)
                    .offset(x: travel * fraction)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($held) { _, held, _ in held = true }
                .onChanged { drag in value = snapped(range.lowerBound + Double(min(1, max(0, (drag.location.x - Self.thumb / 2) / travel))) * span) })
        }
        .frame(height: Height.small)
        .environment(\.workspaceStyle, style)
        .controlFocusRing(focused)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .onKeyPress(.leftArrow) {
            value = snapped(value - step)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            value = snapped(value + step)
            return .handled
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(valueText)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = snapped(value + step)
            case .decrement: value = snapped(value - step)
            @unknown default: break
            }
        }
    }

    private func snapped(_ candidate: Double) -> Double {
        let clamped = min(range.upperBound, max(range.lowerBound, candidate))
        guard step > 0 else { return clamped }
        let steps = ((clamped - range.lowerBound) / step).rounded()
        return min(range.upperBound, max(range.lowerBound, range.lowerBound + steps * step))
    }
}

/// What the thumb runs along. The part behind it is lit.
private struct SliderTrack: View {
    let filled: CGFloat
    let style: WorkspaceStyle

    var body: some View {
        Canvas { context, size in
            let middle = size.height / 2
            switch style.chrome {
            case .controlPanel, .pilotHUD:
                // A ruler, with a longer mark at every fifth division.
                let panel = style.chrome == .controlPanel
                let divisions = max(10, Int(size.width / Gap.close / 5) * 5)
                for division in 0...divisions {
                    let x = (size.width - LineWeight.rule) * CGFloat(division) / CGFloat(divisions)
                    let reach = division.isMultiple(of: 5) ? Gap.close : Gap.tight
                    context.fill(Path(CGRect(x: x, y: panel ? middle : middle - reach, width: LineWeight.rule, height: reach)),
                                 with: .color(x <= filled ? style.ink : style.frameRule))
                }
                context.fill(Path(CGRect(x: 0, y: middle - LineWeight.rule, width: size.width, height: LineWeight.strong)), with: .color(style.frameRule))
                context.fill(Path(CGRect(x: 0, y: middle - LineWeight.rule, width: filled, height: LineWeight.strong)),
                             with: .color(panel ? style.selectMark : style.ink))
            case .siloRegister:
                let cell: CGFloat = 6
                for index in 0..<Int((size.width + LineWeight.strong) / (cell + LineWeight.strong)) {
                    let x = CGFloat(index) * (cell + LineWeight.strong)
                    context.fill(Path(CGRect(x: x, y: middle - Gap.tight, width: cell, height: Gap.close)),
                                 with: .color(x + cell / 2 <= filled ? style.selectMark : style.quietRule))
                }
            case .severanceHousing:
                let trough = CGRect(x: 0, y: middle - Gap.tight, width: size.width, height: Gap.close).insetBy(dx: 0.5, dy: 0.5)
                context.stroke(Path(trough), with: .color(style.frameRule), lineWidth: LineWeight.rule)
                context.fill(Path(CGRect(x: 2, y: trough.minY + 1.5, width: max(0, filled - 2), height: trough.height - 3)), with: .color(style.ink))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A flat or square hue bar slider for the inline 2D colour picker in Looks.
struct WorkspaceHueSlider: View {
    @Binding var hue: Double
    let style: WorkspaceStyle
    let onCommit: () -> Void
    @FocusState private var focused: Bool

    private static let stops: [Color] = stride(from: 0.0, through: 1.0, by: 1.0 / 6.0).map {
        Color(hue: $0, saturation: 1, brightness: 0.9)
    }

    var body: some View {
        GeometryReader { geometry in
            let thumbWidth: CGFloat = 10
            let trackWidth = max(1, geometry.size.width - thumbWidth)
            let clamped = min(1, max(0, hue))
            ZStack(alignment: .leading) {
                LinearGradient(colors: Self.stops, startPoint: .leading, endPoint: .trailing)
                    .frame(height: 8)
                    .overlay { Rectangle().strokeBorder(style.fieldEdge, lineWidth: LineWeight.rule) }
                ControlFace(role: .primary, state: ControlState())
                    .frame(width: thumbWidth, height: Height.tag)
                    .offset(x: trackWidth * clamped)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                hue = Double(min(1, max(0, (drag.location.x - thumbWidth / 2) / trackWidth)))
                onCommit()
            })
        }
        .frame(height: Height.small)
        .environment(\.workspaceStyle, style)
        .controlFocusRing(focused)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) {
            hue = max(0, hue - 0.02)
            onCommit()
            return .handled
        }
        .onKeyPress(.rightArrow) {
            hue = min(1, hue + 0.02)
            onCommit()
            return .handled
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(InterfaceLanguage.text("Hue"))
        .accessibilityValue(InterfaceLanguage.format("%@ degrees", String(Int((hue * 360).rounded()))))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: hue = min(1, hue + 0.02); onCommit()
            case .decrement: hue = max(0, hue - 0.02); onCommit()
            @unknown default: break
            }
        }
    }
}
