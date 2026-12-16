import ForeloopCore
import SwiftUI

// What every settings page is made of: named groups of rows. A row says what it changes on the left, with one line
// about it under its name, and has its one control at the right, on the same edge all the way down.

/// The frame around them: the window's views down its side, the rows beside it.
struct SettingsFrame<Selection: Hashable, Content: View, Foot: View>: View {
    let label: String
    @Binding var selection: Selection
    let options: [WorkspaceChoice<Selection>]
    var cue: (Selection) -> RetroCue = { _ in .tab }
    @ViewBuilder let content: Content
    @ViewBuilder let foot: Foot
    @Environment(\.workspaceStyle) private var style

    private static var side: CGFloat { 192 }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(options) { option in
                    let selected = option.value == selection
                    Button { InterfaceSounds.shared.press(cue(option.value)) { selection = option.value } } label: {
                        HStack(spacing: Gap.close) {
                            if let icon = option.icon {
                                CapsaGlyph(icon: icon, size: style.glyphs.control).foregroundStyle(selected ? style.ink : style.secondary)
                            }
                            Text(verbatim: option.title).lineLimit(1)
                        }
                    }
                    .buttonStyle(WorkspaceRowStyle(selected: selected))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                Spacer(minLength: Gap.close)
                foot
            }
            .padding(.vertical, Gap.close)
            .frame(width: Self.side)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(InterfaceLanguage.text(label))
            WorkspaceRule(.frame, vertical: true)
            WorkspaceScroll {
                VStack(alignment: .leading, spacing: style.gaps.section) { content }
                    .padding(style.gaps.group)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(selection)
        }
        .foregroundStyle(style.ink)
        .background(style.sheetGround)
    }
}

struct SettingsGroup<Content: View>: View {
    private let title: String
    private let content: Content
    @Environment(\.workspaceStyle) private var style

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Gap.close) {
            SectionTitle(title)
            // Every row brings the line above it. The first one's is cut off here.
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.top, -LineWeight.rule)
                .clipped()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { CardFace(list: true) }
        }
        .accessibilityElement(children: .contain)
    }
}

struct SettingRow<Control: View>: View {
    private let title: String
    private let note: String?
    private let control: Control

    init(_ title: String, note: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.note = note
        self.control = control()
    }

    var body: some View {
        HStack(spacing: Gap.inside) {
            SettingText(title: title, note: note)
            control.fixedSize()
        }
        .controls(about: title)
        .settingRow()
    }
}

/// On or off. A press anywhere on the row turns it.
struct SettingSwitch: View {
    private let title: String
    private let note: String?
    @Binding private var isOn: Bool

    init(_ title: String, note: String? = nil, isOn: Binding<Bool>) {
        self.title = InterfaceLanguage.text(title)
        self.note = note.map(InterfaceLanguage.text)
        _isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) { SettingText(title: title, note: note) }
            .toggleStyle(WorkspaceToggleStyle(trailing: true))
            .accessibilityLabel(title)
            .accessibilityHint(note ?? "")
            .settingRow()
    }
}

/// A name and the line about it, always the same distance apart and on the same edge.
private struct SettingText: View {
    let title: String
    let note: String?
    @Environment(\.workspaceStyle) private var style
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        VStack(alignment: .leading, spacing: Gap.hair) {
            Text(verbatim: title).font(style.uiFont(.text, weight: .medium)).foregroundStyle(enabled ? style.ink : style.disabledInk)
            if let note {
                Text(verbatim: note).font(style.uiFont(.label)).lineSpacing(style.scale.lineSpacing(.label))
                    .foregroundStyle(enabled ? style.secondary : style.disabledInk)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    /// The room a row takes in its group, and the line above it.
    func settingRow() -> some View { modifier(SettingRowFrame()) }
}

private struct SettingRowFrame: ViewModifier {
    @Environment(\.workspaceStyle) private var style

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, style.gaps.group)
            .padding(.vertical, Gap.close)
            .frame(maxWidth: .infinity, minHeight: Height.header, alignment: .leading)
            .overlay(alignment: .top) { WorkspaceRule(.quiet) }
    }
}
