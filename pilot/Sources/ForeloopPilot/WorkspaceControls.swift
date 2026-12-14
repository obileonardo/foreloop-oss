import AppKit
import ForeloopCore
import SwiftUI

// Layout-consistent shared controls obeying D-036 (CornerLanguage): flat (2 pt) for Workstation and Severance,
// square (0 pt) for Silo and Roadster, replacing native macOS rounded Aqua bezels, capsule switches, circular
// slider knobs and rounded segmented pills across shared sheets and panels.

/// A flat or square checkbox/toggle control that follows `style.controlRadius` and `style.ringRadius()`,
/// preserving native `Toggle` semantics, keyboard focus and VoiceOver announcements.
struct WorkspaceToggleStyle: ToggleStyle {
    let style: WorkspaceStyle

    func makeBody(configuration: Configuration) -> some View {
        WorkspaceToggleRow(configuration: configuration, style: style)
    }
}

private struct WorkspaceToggleRow: View {
    let configuration: ToggleStyleConfiguration
    let style: WorkspaceStyle
    @State private var hovered = false
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 10) {
                indicator
                configuration.label
                    .font(style.onCRT ? SeveranceFace.font(13.5) : style.uiFont(size: 13))
                    .foregroundStyle(style.ink)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($focused)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .opacity(enabled ? 1 : 0.45)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
    }

    private var indicator: some View {
        let on = configuration.isOn
        let selectedEdge = style.chrome == .pilotHUD ? style.accent : style.focus
        let radius = style.controlRadius
        return ZStack {
            RoundedRectangle(cornerRadius: radius)
                .fill(on ? style.accent : style.terminal)
            RoundedRectangle(cornerRadius: radius)
                .strokeBorder(on ? selectedEdge : hovered ? style.ink : style.secondary.opacity(0.75), lineWidth: 1)
            if on {
                RoundedRectangle(cornerRadius: style.indicatorRadius)
                    .fill(style.accentInk)
                    .frame(width: 7, height: 7)
            }
        }
        .frame(width: 17, height: 17)
        .overlay {
            if focused {
                RoundedRectangle(cornerRadius: style.ringRadius())
                    .inset(by: -2.5)
                    .strokeBorder(style.focus, lineWidth: 1.5)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A flat or square segmented selector replacing `.pickerStyle(.segmented)` so zero rounded Aqua pills appear
/// in flat (2 pt) or square (0 pt) layouts.
struct WorkspaceSegmentedPicker<Selection: Hashable>: View {
    struct Option: Identifiable {
        let value: Selection
        let title: String
        var id: Selection { value }
    }

    let label: String
    @Binding var selection: Selection
    let options: [Option]
    let style: WorkspaceStyle
    var showsLabel = false
    var fitsOptionLabels = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showsLabel {
                Text(label)
                    .font(style.uiFont(size: 12, weight: .medium))
                    .foregroundStyle(style.ink)
            }
            HStack(spacing: 0) {
                ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                    if index > 0 {
                        Rectangle()
                            .fill(style.border)
                            .frame(width: 1)
                            .accessibilityHidden(true)
                    }
                    SegmentButton(title: option.title, selected: selection == option.value, style: style) {
                        selection = option.value
                    }
                    .fixedSize(horizontal: fitsOptionLabels, vertical: false)
                }
            }
            .frame(height: 26)
            .background(style.terminal, in: .rect(cornerRadius: style.controlRadius))
            .clipShape(.rect(cornerRadius: style.controlRadius))
            .overlay {
                RoundedRectangle(cornerRadius: style.controlRadius)
                    .strokeBorder(style.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private struct SegmentButton: View {
        let title: String
        let selected: Bool
        let style: WorkspaceStyle
        let action: () -> Void
        @State private var hovered = false
        @FocusState private var focused: Bool

        var body: some View {
            Button(action: action) {
                Text(title)
                    .font(style.uiFont(size: 11.5, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
                    .foregroundStyle(selected ? style.accentInk : hovered ? style.ink : style.secondary)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(selected ? style.accent : hovered ? style.elevated : .clear)
                    .overlay {
                        if focused {
                            RoundedRectangle(cornerRadius: style.ringRadius())
                                .inset(by: 1)
                                .strokeBorder(selected ? style.ink : style.focus, lineWidth: 1.5)
                        }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focused($focused)
            .focusEffectDisabled()
            .onHover { hovered = $0 }
            .accessibilityLabel(title)
            .accessibilityAddTraits(selected ? [.isSelected] : [])
        }
    }
}

/// A flat or square popup menu picker backed by `MenuAnchor` and `dressMenu`, replacing native Aqua rounded
/// `NSPopUpButton` controls while preserving full keyboard focus, VoiceOver announcements and layout menu dress.
struct WorkspaceMenuPicker<Selection: Hashable>: View {
    struct Option {
        let value: Selection
        let title: String
    }

    let label: String
    @Binding var selection: Selection
    let options: [Option]
    let style: WorkspaceStyle
    var showsLabel = true
    var fillWidth = false

    @State private var anchor = MenuAnchor()
    @State private var hovered = false
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var enabled

    private var selectedTitle: String {
        options.first { $0.value == selection }?.title ?? ""
    }

    var body: some View {
        HStack(spacing: 8) {
            if showsLabel {
                Text(label)
                    .font(style.uiFont(size: 12, weight: .medium))
                    .foregroundStyle(style.secondary)
                    .lineLimit(1)
            }
            Button(action: openMenu) {
                HStack(spacing: 6) {
                    Text(selectedTitle)
                        .font(style.uiFont(size: 12, weight: .medium))
                        .foregroundStyle(style.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if fillWidth { Spacer(minLength: 4) }
                    CapsaGlyph(icon: .chevron, style: style.look.icons, size: 11)
                        .foregroundStyle(style.secondary)
                }
                .padding(.horizontal, 9)
                .frame(maxWidth: fillWidth ? .infinity : nil, minHeight: 26, maxHeight: 26, alignment: .leading)
                .background(hovered ? style.elevated : style.terminal, in: .rect(cornerRadius: style.controlRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: style.controlRadius)
                        .strokeBorder(focused ? style.focus : hovered ? style.ink.opacity(0.35) : style.border, lineWidth: 1)
                }
                .overlay {
                    if focused {
                        RoundedRectangle(cornerRadius: style.ringRadius())
                            .inset(by: -2.5)
                            .strokeBorder(style.focus, lineWidth: 1.5)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focused($focused)
            .focusEffectDisabled()
            .onHover { hovered = $0 }
            .opacity(enabled ? 1 : 0.45)
            .background(MenuAnchorView(anchor: anchor))
            .accessibilityLabel(label)
            .accessibilityValue(selectedTitle)
            .accessibilityHint("Shows options")
        }
    }

    private func openMenu() {
        let items = options.map { option in
            PickerMenuItem(title: option.title, selected: option.value == selection) {
                selection = option.value
            }
        }
        anchor.show(items, style: style)
    }
}

private final class PickerMenuItem: NSMenuItem {
    private var choose: () -> Void = {}

    convenience init(title: String, selected: Bool, choose: @escaping () -> Void) {
        self.init(title: title, action: #selector(selectItem), keyEquivalent: "")
        self.target = self
        self.state = selected ? .on : .off
        self.choose = choose
    }

    @objc private func selectItem() { choose() }
}

/// A flat or square horizontal slider replacing native macOS capsule track + circular thumb `Slider` inside
/// Looks Inspector, supporting pointer drag, click-to-jump, keyboard arrows and VoiceOver adjustment.
struct WorkspaceSlider: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    let valueText: String
    let style: WorkspaceStyle

    @State private var hovered = false
    @FocusState private var focused: Bool

    private var span: Double { max(0.0001, range.upperBound - range.lowerBound) }
    private var fraction: Double { min(1, max(0, (value - range.lowerBound) / span)) }

    var body: some View {
        GeometryReader { geometry in
            let thumbWidth: CGFloat = 8
            let trackWidth = max(1, geometry.size.width - thumbWidth)
            let thumbX = trackWidth * fraction
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: style.instrumentRadius)
                    .fill(style.border)
                    .frame(height: 4)
                RoundedRectangle(cornerRadius: style.instrumentRadius)
                    .fill(style.focus)
                    .frame(width: max(0, thumbX + thumbWidth / 2), height: 4)
                RoundedRectangle(cornerRadius: style.controlRadius)
                    .fill(style.ink)
                    .overlay {
                        RoundedRectangle(cornerRadius: style.controlRadius)
                            .strokeBorder(style.terminal, lineWidth: 1)
                    }
                    .frame(width: thumbWidth, height: 15)
                    .offset(x: thumbX)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let raw = range.lowerBound + Double(min(1, max(0, (drag.location.x - thumbWidth / 2) / trackWidth))) * span
                value = snapped(raw)
            })
        }
        .frame(height: 20)
        .overlay {
            if focused {
                RoundedRectangle(cornerRadius: style.ringRadius())
                    .inset(by: -2)
                    .strokeBorder(style.focus, lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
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

/// A flat or square hue bar slider for the inline 2D colour picker in Looks.
struct WorkspaceHueSlider: View {
    @Binding var hue: Double
    let style: WorkspaceStyle
    private var radius: CGFloat { style.controlRadius }
    let onCommit: () -> Void
    @FocusState private var focused: Bool

    private static let stops: [Color] = stride(from: 0.0, through: 1.0, by: 1.0 / 6.0).map {
        Color(hue: $0, saturation: 1, brightness: 0.9)
    }

    var body: some View {
        GeometryReader { geometry in
            let thumbWidth: CGFloat = 8
            let trackWidth = max(1, geometry.size.width - thumbWidth)
            let clamped = min(1, max(0, hue))
            ZStack(alignment: .leading) {
                LinearGradient(colors: Self.stops, startPoint: .leading, endPoint: .trailing)
                    .frame(height: 8)
                    .clipShape(.rect(cornerRadius: radius == 0 ? 0 : 1))
                RoundedRectangle(cornerRadius: radius)
                    .fill(.white)
                    .overlay {
                        RoundedRectangle(cornerRadius: radius)
                            .strokeBorder(.black.opacity(0.65), lineWidth: 1)
                    }
                    .frame(width: thumbWidth, height: 15)
                    .offset(x: trackWidth * clamped)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                hue = Double(min(1, max(0, (drag.location.x - thumbWidth / 2) / trackWidth)))
                onCommit()
            })
        }
        .frame(height: 20)
        .overlay {
            if focused {
                RoundedRectangle(cornerRadius: style.ringRadius())
                    .inset(by: -2)
                    .strokeBorder(style.focus, lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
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
        .accessibilityLabel("Hue")
        .accessibilityValue("\(Int((hue * 360).rounded())) degrees")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: hue = min(1, hue + 0.02); onCommit()
            case .decrement: hue = max(0, hue - 0.02); onCommit()
            @unknown default: break
            }
        }
    }
}
