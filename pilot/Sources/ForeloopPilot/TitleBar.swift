import ForeloopCore
import SwiftUI

// The window's title bar. Every layout carries the same controls in the same order: the app's name, what you are
// working on and how it is laid out on the left; approvals and the three switches on the right. Names that change are
// words. Sound, Instruments and Looks are signs, with their names in the tooltip and for VoiceOver.

struct TitleBar: View {
    @ObservedObject var model: PilotModel
    let showsInstruments: Bool
    let metrics: WindowDragRegion.Metrics
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        let trailing = style.chrome == .controlPanel ? ControlPanelInsets.sides : style.gaps.section
        Group {
            if style.chrome == .controlPanel, !style.compact {
                // The mission clock of his title bar pick stands on the window's own axis (`ws-titlebar-drone-command-clock`).
                HeaderRow(gap: style.gaps.group, axis: (trailing - metrics.leadingInset) / 2) {
                    leading
                    TitleClock()
                    switches
                }
            } else {
                HStack(spacing: style.gaps.group) {
                    leading.layoutPriority(1)
                    Spacer(minLength: 0)
                    switches.fixedSize()
                }
            }
        }
        .padding(.leading, metrics.leadingInset)
        .padding(.trailing, trailing)
        .frame(height: style.titleKeyHeight)
        .offset(y: metrics.controlCenter - style.titleKeyHeight / 2)
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(style.ink)
        .overlay(alignment: .bottom) { if !style.onCRT { WorkspaceRule(.frame) } }
    }

    private var leading: some View {
        HStack(spacing: style.gaps.group) {
            TitleBrand()
            TitleBlock {
                TitleKey(icon: .folder, label: "Project", value: model.activeProjectName, selected: model.showProjects) { model.toggleProjects() }
                    .accessibilityLabel(InterfaceLanguage.text("Project") + ": " + model.activeProjectName)
                    .workspaceHelp(model.activeProjectName + "  " + InterfaceLanguage.text("Find Project"), shortcut: model.shortcut(.projects).label)
                TitleDivider()
                TitleLayoutKey(model: model)
            }
        }
    }

    private var switches: some View {
        TitleBlock {
            let waiting = model.pendingApprovalCount
            TitleKey(icon: .shield, label: "Approvals", value: waiting > 0 ? InterfaceLanguage.format("%@ waiting", waiting.formatted()) : model.channelPolicy.indicator,
                     selected: model.openWindows.contains(.approvals), alert: waiting > 0, action: model.showApprovals)
                .accessibilityLabel(waiting > 0 ? "Approvals: \(waiting) waiting" : "Approvals: \(model.channelPolicy.displayName)")
                .workspaceHelp(model.channelPolicy.explanation)
            TitleDivider()
            TitleSwitches(model: model, showsInstruments: showsInstruments)
        }
    }
}

/// Sound, Instruments and Looks: three switches known by their signs.
struct TitleSwitches: View {
    @ObservedObject var model: PilotModel
    let showsInstruments: Bool
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        SoundControl()
        TitleDivider()
        TitleSign(icon: .sidebar, label: "Instruments", shortcut: model.shortcut(.instruments).label, selected: showsInstruments) {
            model.siloPopover = nil
            model.toggleInstruments()
        }
        .accessibilityValue(InterfaceLanguage.text(showsInstruments ? "Shown" : "Hidden"))
        TitleDivider()
        TitleSign(icon: .looks, label: "Looks", shortcut: model.shortcut(.looks).label, selected: model.showThemeInspector) {
            model.siloPopover = nil
            model.showThemeInspector.toggle()
        }
        .accessibilityLabel(InterfaceLanguage.text("Look") + ": " + style.look.preset.name)
    }
}

/// The sound switch, in the layout's own glyphs.
struct SoundControl: View {
    @ObservedObject private var audio = InterfaceSounds.shared

    var body: some View {
        TitleSign(icon: audio.enabled ? .soundOn : .soundOff, label: audio.enabled ? "Mute sound effects" : "Turn on sound effects") { audio.toggle() }
            .accessibilityLabel(InterfaceLanguage.text("Sound effects"))
            .accessibilityValue(InterfaceLanguage.text(audio.enabled ? "On" : "Off"))
            .accessibilityIdentifier("foreloop.sound")
    }
}

/// The app's mark and name, and the sign that this is the test build.
struct TitleBrand: View {
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        HStack(spacing: Gap.close) {
            HStack(spacing: Gap.close) {
                ThemeLogoMark(layout: style.layout, color: style.ink, secondary: style.chrome == .pilotHUD ? style.signal : style.secondary,
                              size: style.glyphs.header)
                if !style.compact || BuildVariant.isDaily {
                    Text(verbatim: "FORELOOP").font(style.titleFont(.title)).tracking(Tracking.wide).fixedSize()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Foreloop")
            .accessibilityAddTraits(.isHeader)
            if !BuildVariant.isDaily {
                WorkspaceTag(text: "TEST", lit: true)
                    .fixedSize()
                    .accessibilityLabel(InterfaceLanguage.text("Test build"))
                    .workspaceHelp("Separate test build with its own data. Your daily Foreloop is unaffected.")
            }
        }
    }
}

/// Keeps its named button while the in-window picker owns the keyboard.
private struct TitleLayoutKey: View {
    @ObservedObject var model: PilotModel

    var body: some View {
        TitleKey(icon: .presets, label: "Layout", value: model.workspaceLayout.name, selected: model.showLayoutPopover) {
            InterfaceSounds.shared.play(model.showLayoutPopover ? .dismissPicker : .layoutPicker)
            model.showLayoutPopover.toggle()
        }
        .fixedSize()
        .anchorPreference(key: LayoutAnchorKey.self, value: .bounds) { $0 }
        .accessibilityValue(model.showLayoutPopover ? "Expanded" : "Collapsed")
        .accessibilityLabel(InterfaceLanguage.text("Layout") + ": " + model.workspaceLayout.name)
        .accessibilityHint(InterfaceLanguage.text("Shows the four layouts"))
        .workspaceHelp("Choose the terminal layout")
    }
}

private struct TitleClock: View {
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        TimelineView(.everyMinute) { tick in
            Text(tick.date, style: .time)
                .font(style.monoFont(.text, weight: .medium)).monospacedDigit()
                .foregroundStyle(style.secondary).fixedSize()
        }
        .allowsHitTesting(false)
    }
}

/// Title controls side by side. On the drafting sheet they are the fields of one ruled title block
/// (`ws-titlebar-boeing-title-block`); elsewhere each stands on its own, one gap apart.
struct TitleBlock<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        if style.chrome == .controlPanel {
            HStack(spacing: 0) { content }
                .background { style.controlOutline.fill(style.plate) }
                .overlay { style.controlOutline.strokeBorder(style.frameRule, lineWidth: LineWeight.rule).allowsHitTesting(false) }
        } else {
            HStack(spacing: Gap.close) { content }
        }
    }
}

/// The rule between two fields of the title block, and between two cells of the register.
struct TitleDivider: View {
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        switch style.chrome {
        case .controlPanel: WorkspaceRule(.quiet, vertical: true).frame(height: style.titleKeyHeight - 2 * LineWeight.rule)
        case .siloRegister: WorkspaceRule(.frame, vertical: true)
        case .severanceHousing, .pilotHUD: EmptyView()
        }
    }
}

/// A title control with a name that changes. The drafting sheet and the cockpit have the height for the field's name
/// over its value; the tube shows the value alone.
struct TitleKey: View {
    let icon: WorkspaceIcon
    /// A key in the language tables.
    let label: String
    let value: String
    var selected = false
    var alert = false
    let action: () -> Void
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        let named = style.titleKeyHeight > Height.large
        Button(action: action) {
            HStack(spacing: Gap.close) {
                CapsaGlyph(icon: icon, size: style.glyphs.control)
                    .foregroundStyle(alert ? style.alert : selected ? style.selectInk : style.secondary)
                VStack(alignment: .leading, spacing: 0) {
                    if named {
                        Text(verbatim: InterfaceLanguage.text(label)).font(style.uiFont(.label))
                            .foregroundStyle(selected ? style.selectInk : style.secondary)
                    }
                    Text(verbatim: value).font(style.titleValueFont).textCase(style.capitalKeys ? .uppercase : nil)
                        .tracking(style.capitalKeys ? Tracking.caps : 0)
                        .foregroundStyle(alert ? style.alert : selected ? style.selectInk : style.ink)
                        .truncationMode(.middle)
                }
                .lineLimit(1)
                CapsaGlyph(icon: .chevron, size: style.glyphs.inline).foregroundStyle(selected ? style.selectInk : style.secondary)
            }
        }
        .buttonStyle(TitleKeyStyle(selected: selected))
    }
}

/// A title control known by its sign.
struct TitleSign: View {
    let icon: WorkspaceIcon
    /// A key in the language tables: the tooltip and the spoken name.
    let label: String
    var shortcut: String? = nil
    var selected = false
    let action: () -> Void
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        Button(action: action) { CapsaGlyph(icon: icon, size: style.glyphs.control) }
            .buttonStyle(TitleKeyStyle(selected: selected, sign: true))
            .workspaceHelp(label, shortcut: shortcut)
            .accessibilityLabel(InterfaceLanguage.text(label))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct TitleKeyStyle: ButtonStyle {
    let selected: Bool
    var sign = false

    func makeBody(configuration: Configuration) -> some View { KeyBody(configuration: configuration, selected: selected, sign: sign) }

    private struct KeyBody: View {
        let configuration: ButtonStyleConfiguration
        let selected: Bool
        let sign: Bool
        @Environment(\.workspaceStyle) private var style
        @Environment(\.isFocused) private var focused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var hovered = false

        var body: some View {
            let state = ControlState(hovered: hovered, pressed: configuration.isPressed, focused: focused, selected: selected)
            let cell = style.chrome == .controlPanel || style.chrome == .siloRegister
            let role: ControlRole = style.onCRT ? .secondary : .quiet
            let height = style.titleKeyHeight
            configuration.label
                .foregroundStyle(style.controlInk(role, state))
                .padding(.horizontal, sign ? 0 : cell ? Gap.inside : Gap.close)
                .frame(minWidth: style.chrome == .siloRegister ? Height.bar : height, minHeight: height,
                       maxHeight: style.chrome == .siloRegister ? .infinity : height)
                .background { ControlFace(role: role, state: state, joined: cell) }
                .contentShape(Rectangle())
                .controlFocusRing(state.focused)
                .animation(reduceMotion ? nil : WorkspaceMotion.enter(MotionStep.state), value: state.hovered)
                .onHover { hovered = $0 }
                .focusEffectDisabled()
        }
    }
}

extension WorkspaceStyle {
    /// Tall enough for a field's name over its value where the title bar has the room for both.
    var titleKeyHeight: CGFloat {
        if onCRT { return Height.control }
        return compact || look.compactTitleBar == true ? Height.large : Height.bar
    }

    /// A title control's value, in the layout's control face at reading weight.
    var titleValueFont: Font {
        switch chrome {
        case .controlPanel: uiFont(.text, weight: .semibold)
        case .siloRegister: SiloType.mono(.label, .semibold)
        case .severanceHousing: SeveranceFace.font(.label)
        case .pilotHUD: PilotType.reading(.label)
        }
    }
}
