import AppKit
import ForeloopCore
import SwiftUI

// The parent components. Each owns its meaning, sizes, states, keyboard and spoken name once. The layout draws it:
// see `ControlFaces.swift`. Views place these and never draw a control of their own.

// MARK: - Button

/// Every button with a label. `WorkspaceButton` is the usual way to make one.
struct WorkspaceButtonStyle: ButtonStyle {
    var role: ControlRole = .secondary
    var size: ControlSize = .regular
    var selected = false
    /// Square, for an icon on its own.
    var iconOnly = false
    /// Takes the width it is given.
    var fills = false

    func makeBody(configuration: Configuration) -> some View {
        WorkspaceButtonBody(configuration: configuration, role: configuration.role == .destructive ? .destructive : role,
                            size: size, selected: selected, iconOnly: iconOnly, fills: fills)
    }
}

private struct WorkspaceButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let role: ControlRole
    let size: ControlSize
    let selected: Bool
    let iconOnly: Bool
    let fills: Bool
    @Environment(\.workspaceStyle) private var style
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused
    @Environment(\.controlPreview) private var preview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        let state = preview ?? ControlState(enabled: enabled, hovered: hovered && enabled, pressed: configuration.isPressed,
                                            focused: focused, selected: selected)
        configuration.label
            .font(style.controlFont(size))
            .textCase(style.capitalKeys ? .uppercase : nil)
            .tracking(style.capitalKeys ? Tracking.caps : 0)
            .lineLimit(1)
            .foregroundStyle(style.controlInk(role, state))
            .padding(.horizontal, iconOnly ? 0 : size.inset)
            .frame(minWidth: size.height, maxWidth: fills ? .infinity : nil, minHeight: size.height, maxHeight: size.height)
            .background { ControlFace(role: role, state: state) }
            .contentShape(Rectangle())
            .controlFocusRing(state.focused)
            // Pressing answers at once. Letting go, and the pointer arriving, settle. Becoming usable never fades in.
            .animation(reduceMotion || state.pressed ? nil : WorkspaceMotion.enter(MotionStep.state), value: [state.hovered, state.pressed])
            .onHover { hovered = $0 }
            .focusEffectDisabled()
    }
}

extension InterfaceSounds {
    private static var later = false

    /// Runs a control's action, then lets the control tick. Where the action made its own sound the gate drops the tick,
    /// and where it said one is coming the control stays quiet, so one click never sounds twice.
    func press(_ cue: RetroCue = .taskFilter, _ action: () -> Void) {
        Self.later = false
        action()
        if !Self.later { play(cue) }
    }

    /// Called inside an action that sounds once its work is done and not before.
    func soundsLater() { Self.later = true }
}

/// A button with a title, an icon, or both. The title is spoken as written, whatever capitals the layout sets it in.
struct WorkspaceButton: View {
    private let title: String
    private let icon: WorkspaceIcon?
    private let role: ControlRole
    private let size: ControlSize
    private let selected: Bool
    private let fills: Bool
    private let spoken: String?
    private let action: () -> Void
    @Environment(\.workspaceStyle) private var style
    @Environment(\.controlSubject) private var subject

    /// `title` is a key in the language tables. `spoken` says more than the label has room for.
    init(_ title: String, icon: WorkspaceIcon? = nil, role: ControlRole = .secondary, size: ControlSize = .regular,
         selected: Bool = false, fills: Bool = false, spoken: String? = nil, action: @escaping () -> Void) {
        self.title = InterfaceLanguage.text(title)
        self.spoken = spoken.map(InterfaceLanguage.text)
        self.icon = icon
        self.role = role
        self.size = size
        self.selected = selected
        self.fills = fills
        self.action = action
    }

    var body: some View {
        Button { InterfaceSounds.shared.press { action() } } label: {
            HStack(spacing: size == .small ? Gap.tight : Gap.close) {
                if let icon { CapsaGlyph(icon: icon, size: style.glyphs.inline).fixedSize() }
                Text(verbatim: title).font(style.controlFont(size, for: title))
            }
        }
        .buttonStyle(WorkspaceButtonStyle(role: role, size: size, selected: selected, fills: fills))
        .accessibilityLabel(InterfaceLanguage.spoken(spoken ?? title, about: subject))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A control that is only its icon. `label` is its tooltip and spoken name, with the shortcut when it has one.
struct WorkspaceIconButton: View {
    let icon: WorkspaceIcon
    let label: String
    var shortcut: String? = nil
    var role: ControlRole = .quiet
    var size: ControlSize = .regular
    var selected = false
    let action: () -> Void
    @Environment(\.workspaceStyle) private var style
    @Environment(\.controlSubject) private var subject

    var body: some View {
        Button { InterfaceSounds.shared.press(icon == .close ? .fold : icon == .refresh ? .refresh : .taskFilter) { action() } } label: {
            CapsaGlyph(icon: icon, size: size == .small ? style.glyphs.inline : style.glyphs.control)
        }
        .buttonStyle(WorkspaceButtonStyle(role: role, size: size, selected: selected, iconOnly: true))
        .workspaceHelp(label, shortcut: shortcut)
        .accessibilityLabel(InterfaceLanguage.spoken(InterfaceLanguage.text(label), about: subject))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ControlSubjectKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

extension EnvironmentValues {
    var controlSubject: String? {
        get { self[ControlSubjectKey.self] }
        set { self[ControlSubjectKey.self] = newValue }
    }
}

extension View {
    /// Names the row the controls inside act on, so VoiceOver says "Edit: Fix login" and not "Edit" four times.
    func controls(about subject: String) -> some View {
        let line = subject.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return environment(\.controlSubject, line.count > 80 ? line.prefix(80) + "…" : line)
    }

    /// A control's name and shortcut on hover.
    func workspaceHelp(_ name: String, shortcut: String? = nil) -> some View {
        let name = InterfaceLanguage.text(name)
        return help(shortcut.map { "\(name)  \($0)" } ?? name)
    }
}

/// Anything pressable that draws its own face: it takes the layout's keyboard ring and a small press, and nothing else.
struct WorkspaceBareStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { BareBody(configuration: configuration) }

    private struct BareBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .brightness(configuration.isPressed ? -0.06 : 0)
                .contentShape(Rectangle())
                .controlFocusRing(focused)
                .focusEffectDisabled()
        }
    }
}

// MARK: - Field

/// A text field's well: recessed where a button is raised, at the same heights.
struct FieldFace: View {
    let state: ControlState
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        let shape = style.chrome == .pilotHUD ? ControlOutline(chrome: .siloRegister) : style.controlOutline
        let edge = !state.enabled ? style.quietRule : state.focused ? style.focus : state.hovered ? style.secondary : style.fieldEdge
        shape.fill(state.enabled ? style.fieldGround : .clear)
            .overlay(alignment: .top) {
                // The well's own shadow, from the edge the light comes over.
                LinearGradient(colors: [style.shade.opacity(style.isDark ? Light.mid : Light.faint), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: Gap.tight)
                    .opacity(state.enabled ? 1 : 0)
            }
            .clipShape(shape)
            .overlay {
                if style.chrome == .pilotHUD {
                    // The cockpit's entry line: a baseline that lights, with short uprights.
                    ZStack(alignment: .bottom) {
                        shape.strokeBorder(state.focused ? style.focus : style.quietRule, lineWidth: LineWeight.rule)
                        Rectangle().fill(edge).frame(height: state.focused ? LineWeight.strong : LineWeight.rule)
                    }
                } else {
                    shape.strokeBorder(edge, lineWidth: state.focused ? LineWeight.frame : LineWeight.rule)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension WorkspaceStyle {
    var fieldGround: Color {
        switch chrome {
        case .controlPanel: isDark ? shadeEdge : .white
        case .siloRegister: Color(hex: SiloPalette.tokens(for: siloTheme).glassEdge)
        case .severanceHousing: Color(hex: SeverancePalette.dialog)
        case .pilotHUD: Color(hex: "#0A0A0A")
        }
    }

    var fieldEdge: Color { chrome == .controlPanel && !isDark ? tertiary : frameRule }

    /// What a person types, and what they read back.
    var fieldFont: Font { onCRT || chrome == .siloRegister ? monoFont(.text) : uiFont(.text) }
}

/// Puts a text field, a picker's value or an editor in the layout's well.
struct FieldChrome: ViewModifier {
    var size: ControlSize = .regular
    var multiline = false
    @Environment(\.workspaceStyle) private var style
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlPreview) private var preview
    @FocusState private var focused: Bool
    @State private var hovered = false

    func body(content: Content) -> some View {
        let state = preview ?? ControlState(enabled: enabled, hovered: hovered, focused: focused)
        content
            .textFieldStyle(.plain)
            .font(style.fieldFont)
            .foregroundStyle(enabled ? style.ink : style.disabledInk)
            .focused($focused)
            .focusEffectDisabled()
            .padding(.horizontal, Gap.close)
            .padding(.vertical, multiline ? Gap.close : 0)
            .frame(minHeight: size.height, maxHeight: multiline ? nil : size.height)
            // Several lines keep their full height when the page is short; the page scrolls instead.
            .fixedSize(horizontal: false, vertical: multiline)
            // The text line is 16 points tall. The rest of the field answers a click too.
            .background { FieldFace(state: state).contentShape(Rectangle()).onTapGesture { focused = true } }
            .onHover { hovered = $0 }
    }
}

/// What a field says while it is empty. AppKit draws its own prompt in the system's grey whatever colour it is given,
/// so the layout draws this one and the field keeps the words as its spoken name.
private struct FieldPrompt: ViewModifier {
    let prompt: String
    let shown: Bool
    @Environment(\.workspaceStyle) private var style
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        content.overlay(alignment: .topLeading) {
            if shown {
                Text(verbatim: prompt).foregroundStyle(enabled ? style.tertiary : style.disabledInk).lineLimit(1)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

/// One line of text, or several with `lines`.
struct WorkspaceField: View {
    let prompt: String
    @Binding var text: String
    var size: ControlSize = .regular
    var lines: ClosedRange<Int>? = nil
    /// Its spoken name, where the prompt says something else or a label above already names it.
    var name: String? = nil
    @Environment(\.workspaceStyle) private var style

    init(_ prompt: String, text: Binding<String>, size: ControlSize = .regular, lines: ClosedRange<Int>? = nil, name: String? = nil) {
        self.prompt = prompt.isEmpty ? "" : InterfaceLanguage.text(prompt)
        self.name = name.map(InterfaceLanguage.text)
        _text = text
        self.size = size
        self.lines = lines
    }

    var body: some View {
        Group {
            if let lines {
                TextField("", text: $text, axis: .vertical).lineLimit(lines).lineSpacing(style.scale.lineSpacing(.text))
            } else {
                TextField("", text: $text)
            }
        }
        .accessibilityLabel(name ?? prompt)
        .modifier(FieldPrompt(prompt: prompt, shown: text.isEmpty))
        .modifier(FieldChrome(size: size, multiline: lines != nil))
    }
}

/// Writing that takes as much room as it is given and scrolls inside it. `WorkspaceField` with `lines` grows instead.
/// Backed directly by an `NSScrollView` + `NSTextView` with explicit teardown so closing pages and dialogs never
/// retains `NSTextView` instances through SwiftUI's `TextEditor` focus/background modifiers.
struct WorkspaceEditor: View {
    let label: String
    var prompt = ""
    @Binding var text: String
    /// What a program reads keeps the fixed-width face.
    var code = false
    var focus: Binding<Bool>? = nil
    var identifier: String? = nil
    @Environment(\.workspaceStyle) private var style
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlPreview) private var preview
    @State private var focused = false
    @State private var hovered = false

    init(_ label: String, prompt: String = "", text: Binding<String>, code: Bool = false,
         focus: Binding<Bool>? = nil, identifier: String? = nil) {
        self.label = InterfaceLanguage.text(label)
        self.prompt = prompt.isEmpty ? "" : InterfaceLanguage.text(prompt)
        _text = text
        self.code = code
        self.focus = focus
        self.identifier = identifier
    }

    var body: some View {
        let state = preview ?? ControlState(enabled: enabled, hovered: hovered, focused: focused)
        NativeTextEditor(
            text: $text,
            label: label,
            identifier: identifier,
            font: style.editorNSFont(code: code),
            lineSpacing: style.scale.lineSpacing(.text),
            ink: NSColor(enabled ? style.ink : style.disabledInk),
            cursor: NSColor(style.focus),
            enabled: enabled,
            focus: focus,
            onFocusChange: { isFocused in
                if focused != isFocused { focused = isFocused }
                if let focus, focus.wrappedValue != isFocused { focus.wrappedValue = isFocused }
            }
        )
        .overlay(alignment: .topLeading) {
            if text.isEmpty, !prompt.isEmpty {
                // A short field says the first line whole instead of cutting the second.
                ViewThatFits(in: .vertical) {
                    Text(verbatim: prompt)
                    Text(verbatim: String(prompt.prefix { $0 != "\n" })).lineLimit(1)
                }
                    .font(code ? style.monoFont(.text) : style.fieldFont)
                    .lineSpacing(style.scale.lineSpacing(.text))
                    .foregroundStyle(enabled ? style.tertiary : style.disabledInk)
                    // AppKit's own inset for the first letter.
                    .padding(.leading, 6)
                    .padding(.top, 1)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .padding(.vertical, Gap.close).padding(.horizontal, Gap.tight)
        .background { FieldFace(state: state) }
        .onHover { hovered = $0 }
    }
}

private struct NativeTextEditor: NSViewRepresentable {
    @Binding var text: String
    let label: String
    let identifier: String?
    let font: NSFont
    let lineSpacing: CGFloat
    let ink: NSColor
    let cursor: NSColor
    let enabled: Bool
    var focus: Binding<Bool>?
    let onFocusChange: (Bool) -> Void

    final class EditorTextView: NSTextView {
        var onFocusChange: ((Bool) -> Void)?

        override func becomeFirstResponder() -> Bool {
            let became = super.becomeFirstResponder()
            if became { onFocusChange?(true) }
            return became
        }

        override func resignFirstResponder() -> Bool {
            let resigned = super.resignFirstResponder()
            if resigned { onFocusChange?(false) }
            return resigned
        }
    }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NativeTextEditor
        var isUpdatingFromTextView = false

        init(_ parent: NativeTextEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            isUpdatingFromTextView = true
            let value = textView.string
            if parent.text != value { parent.text = value }
            isUpdatingFromTextView = false
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        let textView = EditorTextView()
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainerInset = NSSize(width: 1, height: 1)

        textView.string = text
        applyStyle(to: textView, coordinator: context.coordinator)
        scroll.documentView = textView
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scroll.documentView as? EditorTextView else { return }
        if !context.coordinator.isUpdatingFromTextView, textView.string != text {
            let selection = textView.selectedRanges
            textView.string = text
            let length = (text as NSString).length
            let clamped = selection.map { range -> NSValue in
                let r = range.rangeValue
                let loc = min(r.location, length)
                let len = min(r.length, length - loc)
                return NSValue(range: NSRange(location: loc, length: len))
            }
            if !clamped.isEmpty { textView.selectedRanges = clamped }
        }
        applyStyle(to: textView, coordinator: context.coordinator)
        if focus?.wrappedValue == true, let window = textView.window, window.firstResponder !== textView {
            DispatchQueue.main.async { [weak window, weak textView] in
                guard let window, let textView, textView.window === window, window.firstResponder !== textView else { return }
                window.makeFirstResponder(textView)
            }
        }
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        if let textView = scroll.documentView as? EditorTextView {
            textView.onFocusChange = nil
            textView.delegate = nil
            if textView.window?.firstResponder === textView {
                textView.window?.makeFirstResponder(nil)
            }
        }
        scroll.documentView = nil
    }

    private func applyStyle(to textView: EditorTextView, coordinator: Coordinator) {
        textView.onFocusChange = { [weak coordinator] isFocused in
            DispatchQueue.main.async { coordinator?.parent.onFocusChange(isFocused) }
        }
        textView.isEditable = enabled
        textView.isSelectable = enabled
        textView.font = font
        textView.textColor = ink
        textView.insertionPointColor = cursor
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: ink,
            .paragraphStyle: paragraph
        ]
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = attributes
        if let storage = textView.textStorage, storage.length > 0 {
            storage.beginEditing()
            storage.setAttributes(attributes, range: NSRange(location: 0, length: storage.length))
            storage.endEditing()
        }
        textView.setAccessibilityLabel(label)
        if let identifier { textView.setAccessibilityIdentifier(identifier) }
    }
}

/// A field that looks for something: its sign, and a way to clear it.
struct WorkspaceSearchField: View {
    let prompt: String
    @Binding var text: String
    var size: ControlSize = .regular
    @Environment(\.workspaceStyle) private var style

    init(_ prompt: String, text: Binding<String>, size: ControlSize = .regular) {
        self.prompt = InterfaceLanguage.text(prompt)
        _text = text
        self.size = size
    }

    var body: some View {
        HStack(spacing: Gap.close) {
            CapsaGlyph(icon: .search, size: style.glyphs.inline).foregroundStyle(style.secondary)
            TextField("", text: $text)
                .accessibilityLabel(prompt)
                .modifier(FieldPrompt(prompt: prompt, shown: text.isEmpty))
            if !text.isEmpty {
                Button { InterfaceSounds.shared.press(.fold) { text = "" } } label: {
                    CapsaGlyph(icon: .close, size: style.glyphs.inline).foregroundStyle(style.secondary)
                        .frame(width: size.height, height: size.height).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -Gap.close)
                .workspaceHelp("Clear search")
                .accessibilityLabel(InterfaceLanguage.text("Clear search"))
            }
        }
        .modifier(FieldChrome(size: size))
    }
}

/// One of many, or one with a long name: a field's well that opens the layout's menu.
struct WorkspacePicker<Selection: Hashable>: View {
    let label: String
    @Binding var selection: Selection
    let options: [WorkspaceChoice<Selection>]
    var size: ControlSize = .regular
    /// Its name before it, for a picker that stands on its own.
    var showsLabel = false
    var fills = false
    /// As wide as its longest choice, so a board of them lines up and none changes width when its answer does.
    var holdsWidth = false
    var cue: (Selection) -> RetroCue = { _ in .taskFilter }
    @State private var anchor = MenuAnchor()
    @State private var hovered = false
    @FocusState private var focused: Bool
    @Environment(\.workspaceStyle) private var style
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlPreview) private var preview
    @Environment(\.controlSubject) private var subject

    private var value: String { options.first { $0.value == selection }?.title ?? "" }

    var body: some View {
        if showsLabel {
            HStack(spacing: Gap.close) {
                FieldLabel(label).fixedSize()
                well
            }
        } else {
            well
        }
    }

    private var well: some View {
        let state = preview ?? ControlState(enabled: enabled, hovered: hovered, focused: focused)
        return Button { anchor.show(options.map { option in PickerMenuItem(title: [option.title, option.note].compactMap(\.self).joined(separator: " · "), selected: option.value == selection, cue: cue(option.value)) { selection = option.value } }, style: style) } label: {
            HStack(spacing: Gap.close) {
                ZStack(alignment: .leading) {
                    if holdsWidth { ForEach(options) { Text(verbatim: $0.title).hidden() } }
                    Text(verbatim: value)
                }
                .font(style.uiFont(size.type, weight: .medium)).lineLimit(1).truncationMode(.tail)
                if fills { Spacer(minLength: Gap.tight) }
                CapsaGlyph(icon: .chevron, size: style.glyphs.inline).foregroundStyle(state.enabled ? style.secondary : style.disabledInk)
            }
            .foregroundStyle(state.enabled ? style.ink : style.disabledInk)
            .padding(.horizontal, Gap.close)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: size.height, maxHeight: size.height, alignment: .leading)
            .background { FieldFace(state: ControlState(enabled: state.enabled, hovered: state.hovered)) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($focused)
        .focusEffectDisabled()
        .controlFocusRing(state.focused)
        .onHover { hovered = $0 }
        .background(MenuAnchorView(anchor: anchor))
        .accessibilityLabel(InterfaceLanguage.spoken(InterfaceLanguage.text(label), about: subject))
        .accessibilityValue(value)
        .accessibilityHint(InterfaceLanguage.text("Shows options"))
    }
}

// MARK: - Menu button and disclosure

/// A button that opens a list of actions under it. Without a label of its own it is only the sign for more.
struct WorkspaceMenuButton<Label: View>: View {
    private let name: String
    private let detail: String?
    private let size: ControlSize
    private let role: ControlRole
    private let items: () -> [NSMenuItem]
    private let label: Label
    @State private var anchor = MenuAnchor()
    @Environment(\.workspaceStyle) private var style
    @Environment(\.controlSubject) private var subject

    /// `name` is a key in the language tables: the spoken name and, without `help`, the tooltip.
    init(_ name: String, help: String? = nil, size: ControlSize = .regular, role: ControlRole = .secondary,
         items: @escaping () -> [NSMenuItem], @ViewBuilder label: () -> Label) {
        self.name = InterfaceLanguage.text(name)
        self.detail = help
        self.size = size
        self.role = role
        self.items = items
        self.label = label()
    }

    var body: some View {
        Button { anchor.show(items(), style: style) } label: {
            HStack(spacing: Gap.close) {
                label
                CapsaGlyph(icon: .chevron, size: style.glyphs.inline)
            }
        }
        .buttonStyle(WorkspaceButtonStyle(role: role, size: size, iconOnly: Label.self == EmptyView.self))
        .fixedSize()
        .background(MenuAnchorView(anchor: anchor))
        .help(detail.map { "\(name): \($0)" } ?? name)
        .accessibilityLabel(InterfaceLanguage.spoken(name, about: subject))
        .accessibilityHint(InterfaceLanguage.text("Shows options"))
    }
}

/// A line that opens what is under it.
struct WorkspaceDisclosure<Content: View>: View {
    private let title: String
    private let content: Content
    @State private var open = false
    @Environment(\.workspaceStyle) private var style
    @Environment(\.controlSubject) private var subject
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = InterfaceLanguage.text(title)
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Gap.close) {
            Button {
                open.toggle()
                InterfaceSounds.shared.play(open ? .instruments : .fold)
            } label: {
                HStack(spacing: Gap.tight) {
                    CapsaGlyph(icon: .chevronRight, size: style.glyphs.inline).rotationEffect(.degrees(open ? 90 : 0))
                        .animation(reduceMotion ? nil : WorkspaceMotion.move(MotionStep.state), value: open)
                    Text(verbatim: title).font(style.uiFont(.text, weight: .medium))
                }
                .foregroundStyle(style.secondary)
                .frame(minHeight: Height.small)
                .contentShape(Rectangle())
            }
            .buttonStyle(WorkspaceBareStyle())
            .accessibilityLabel(InterfaceLanguage.spoken(title, about: subject))
            .accessibilityValue(InterfaceLanguage.text(open ? "Expanded" : "Collapsed"))
            if open { content.padding(.leading, style.glyphs.inline + Gap.tight) }
        }
    }
}

// MARK: - Switch and checkbox

/// On or off: a key that slides in a slot, in the layout's own material. The whole row toggles it.
struct WorkspaceToggleStyle: ToggleStyle {
    enum Kind { case slide, check }
    var kind = Kind.slide
    /// The switch sits at the row's far end, as in Settings, or before its label.
    var trailing = false

    func makeBody(configuration: Configuration) -> some View {
        SwitchRow(configuration: configuration, kind: kind, trailing: trailing)
    }
}

private struct SwitchRow: View {
    let configuration: ToggleStyleConfiguration
    let kind: WorkspaceToggleStyle.Kind
    let trailing: Bool
    @Environment(\.workspaceStyle) private var style
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlPreview) private var preview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false
    @FocusState private var focused: Bool

    var body: some View {
        let state = preview ?? ControlState(enabled: enabled, hovered: hovered, focused: focused, selected: configuration.isOn)
        Button { InterfaceSounds.shared.press(.blink) { configuration.isOn.toggle() } } label: {
            HStack(spacing: Gap.inside) {
                if !trailing { mark(state) }
                configuration.label
                    .font(style.uiFont(.text))
                    .foregroundStyle(state.enabled ? style.ink : style.disabledInk)
                    .frame(maxWidth: trailing ? .infinity : nil, alignment: .leading)
                if trailing { mark(state) }
            }
            .frame(minHeight: Height.small)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($focused)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : WorkspaceMotion.move(MotionStep.state), value: configuration.isOn)
        .accessibilityValue(InterfaceLanguage.text(configuration.isOn ? "On" : "Off"))
    }

    @ViewBuilder private func mark(_ state: ControlState) -> some View {
        let on = configuration.isOn
        Group {
            switch kind {
            case .slide: SwitchSlot(on: on, state: state)
            case .check: CheckBox(on: on, state: state)
            }
        }
        .controlFocusRing(state.focused)
    }
}

/// The slot and its key. The key's side says the state as well as its light does.
private struct SwitchSlot: View {
    let on: Bool
    let state: ControlState
    @Environment(\.workspaceStyle) private var style

    private static let width: CGFloat = 36

    var body: some View {
        let shape = style.controlOutline
        let edge = !state.enabled ? style.quietRule : state.hovered ? style.ink : style.frameRule
        ZStack(alignment: on ? .trailing : .leading) {
            shape.fill(style.fieldGround)
                .overlay { if on, state.enabled { shape.fill(style.selectFill.opacity(Light.low)) } }
                .overlay { shape.strokeBorder(edge, lineWidth: LineWeight.rule) }
            key.frame(width: Height.tag - Gap.tight, height: Height.tag - Gap.tight * 1.5)
                .padding(.horizontal, LineWeight.heavy)
        }
        .frame(width: Self.width, height: Height.tag)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var key: some View {
        let lit = on && state.enabled
        switch style.chrome {
        case .controlPanel:
            RoundedRectangle(cornerRadius: 2).fill(lit ? style.selectMark : state.enabled ? style.secondary : style.disabledInk)
                .overlay(alignment: .top) { Rectangle().fill(.white.opacity(Light.mid)).frame(height: LineWeight.rule) }
                .overlay { grip }
                .shadow(color: style.shade.opacity(Light.half), radius: 1, y: 1)
        case .siloRegister:
            if lit { SiloPlateFill(level: .bright, theme: style.siloTheme) } else { Rectangle().fill(state.enabled ? style.tertiary : style.disabledInk) }
        case .severanceHousing:
            Rectangle().fill(lit ? style.ink : state.enabled ? style.tertiary : style.disabledInk)
                .shadow(color: Color(hex: SeverancePalette.halo).opacity(lit ? Light.full : 0), radius: 4)
        case .pilotHUD:
            PilotPlate(cut: 4).fill(lit ? style.ink : state.enabled ? style.tertiary : style.disabledInk)
        }
    }

    /// Two lines cut in the desk key, for the thumb.
    private var grip: some View {
        HStack(spacing: Gap.hair) {
            ForEach(0..<2, id: \.self) { _ in Rectangle().fill(style.shade.opacity(Light.half)).frame(width: LineWeight.rule, height: Gap.tight + Gap.hair) }
        }
    }
}

/// One of several things that can each be chosen.
private struct CheckBox: View {
    let on: Bool
    let state: ControlState
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        let shape = style.chrome == .pilotHUD ? ControlOutline(chrome: .siloRegister) : style.controlOutline
        let lit = style.chrome == .pilotHUD ? style.ink : style.selectFill
        shape.fill(on && state.enabled ? lit : style.fieldGround)
            .overlay { shape.strokeBorder(!state.enabled ? style.quietRule : on ? lit : state.hovered ? style.ink : style.frameRule, lineWidth: LineWeight.rule) }
            .overlay { if on { CapsaGlyph(icon: .done, size: 12).foregroundStyle(!state.enabled ? style.disabledInk : style.chrome == .pilotHUD ? style.accentInk : style.selectInk) } }
            .frame(width: Height.mark, height: Height.mark)
            .accessibilityHidden(true)
    }
}

// MARK: - One of a few

struct WorkspaceChoice<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var icon: WorkspaceIcon? = nil
    /// What its menu adds to the name. The closed control has room for the name alone.
    var note: String? = nil
    /// Names the choice for a check, where its words would not be unique.
    var identifier: String? = nil
    var id: Value { value }
}

/// A few choices in a joined row of cells, one always lit.
struct WorkspaceSegmentedPicker<Selection: Hashable>: View {
    typealias Option = WorkspaceChoice<Selection>

    let label: String
    @Binding var selection: Selection
    let options: [Option]
    var size: ControlSize = .regular
    var showsLabel = false
    @Environment(\.workspaceStyle) private var style
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        VStack(alignment: .leading, spacing: Gap.close) {
            if showsLabel { FieldLabel(label) }
            FairRow {
                ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                    SegmentCell(title: option.title, icon: option.icon, selected: selection == option.value, size: size) { InterfaceSounds.shared.press(.tab) { selection = option.value } }
                        .overlay(alignment: .leading) {
                            if index > 0 { Rectangle().fill(style.quietRule).frame(width: LineWeight.rule).allowsHitTesting(false).accessibilityHidden(true) }
                        }
                }
            }
            .padding(LineWeight.rule)
            .frame(height: size.height)
            .clipShape(style.controlOutline.inset(by: LineWeight.rule))
            .background { style.controlOutline.fill(style.fieldGround) }
            .overlay { style.controlOutline.strokeBorder(enabled ? style.fieldEdge : style.quietRule, lineWidth: LineWeight.rule).allowsHitTesting(false) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// Choices side by side. They are equal while every label fits; after that a longer label takes the room a shorter
/// one can spare, so no word is cut while its neighbour stands half empty.
struct FairRow: Layout {
    var spacing: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let gaps = spacing * CGFloat(max(0, subviews.count - 1))
        let widest = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let width = proposal.width.map { $0.isFinite ? $0 : nil } ?? nil
        let height = subviews.map { $0.sizeThatFits(ProposedViewSize(width: nil, height: proposal.height)).height }.max() ?? 0
        return CGSize(width: width ?? widest * CGFloat(subviews.count) + gaps, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let room = max(0, bounds.width - spacing * CGFloat(subviews.count - 1))
        let wanted = subviews.map { $0.sizeThatFits(.unspecified).width }
        var x = bounds.minX
        for (view, width) in zip(subviews, SharedWidths.fair(wanted: wanted, room: room)) {
            view.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }
}

private struct SegmentCell: View {
    let title: String
    let icon: WorkspaceIcon?
    let selected: Bool
    let size: ControlSize
    let action: () -> Void
    @Environment(\.workspaceStyle) private var style
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlPreview) private var preview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false
    @FocusState private var focused: Bool

    var body: some View {
        let given = preview ?? ControlState(hovered: hovered, focused: focused)
        let state = ControlState(enabled: enabled && given.enabled, hovered: given.hovered && !selected, focused: given.focused && selected, selected: selected)
        Button(action: action) {
            HStack(spacing: Gap.tight) {
                if let icon { CapsaGlyph(icon: icon, size: style.glyphs.inline) }
                Text(verbatim: title).textCase(style.capitalKeys ? .uppercase : nil).tracking(style.capitalKeys ? Tracking.caps : 0).lineLimit(1)
            }
            .font(style.controlFont(size))
            .foregroundStyle(style.controlInk(.quiet, state))
            .padding(.horizontal, Gap.close)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { ControlFace(role: .quiet, state: state, joined: true) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($focused)
        .focusEffectDisabled()
        .overlay { if state.focused { Rectangle().inset(by: LineWeight.strong).strokeBorder(style.chrome == .pilotHUD ? style.focus : style.selectInk, lineWidth: LineWeight.frame).allowsHitTesting(false) } }
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : WorkspaceMotion.enter(MotionStep.state), value: state)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The views of one page, in its header. The lit one is where you are; the mark travels between them.
struct WorkspaceTabs<Selection: Hashable>: View {
    let label: String
    @Binding var selection: Selection
    let options: [WorkspaceChoice<Selection>]
    var counts: [Selection: Int] = [:]
    var cue: (Selection) -> RetroCue = { _ in .tab }
    @Environment(\.workspaceStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var mark

    var body: some View {
        HStack(spacing: Gap.tight) {
            ForEach(options) { option in
                TabCell(option: option, count: counts[option.value], selected: option.value == selection, mark: mark) { InterfaceSounds.shared.press(cue(option.value)) { selection = option.value } }
            }
        }
        .animation(reduceMotion ? nil : WorkspaceMotion.move(MotionStep.state), value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(InterfaceLanguage.text(label))
    }

    private struct TabCell: View {
        let option: WorkspaceChoice<Selection>
        let count: Int?
        let selected: Bool
        let mark: Namespace.ID
        let action: () -> Void
        @Environment(\.workspaceStyle) private var style
        @Environment(\.controlPreview) private var preview
        @State private var hovered = false
        @FocusState private var focused: Bool

        var body: some View {
            let hovering = preview?.hovered ?? hovered
            Button(action: action) {
                HStack(spacing: Gap.close) {
                    if let icon = option.icon { CapsaGlyph(icon: icon, size: style.glyphs.control) }
                    Text(verbatim: option.title).textCase(style.capitalKeys ? .uppercase : nil).tracking(style.capitalKeys ? Tracking.caps : 0).lineLimit(1)
                    if let count { Text(verbatim: "\(count)").font(style.monoFont(.label)).foregroundStyle(selected ? style.secondary : style.tertiary) }
                }
                .font(style.controlFont(.regular))
                .foregroundStyle(selected || hovering ? style.ink : style.secondary)
                .padding(.horizontal, Gap.close)
                .frame(height: Height.large)
                .background { if hovering, !selected { style.controlOutline.fill(style.plateHover).padding(.vertical, Gap.hair) } }
                .overlay(alignment: .bottom) {
                    if selected {
                        Rectangle().fill(style.selectMark).frame(height: LineWeight.strong)
                            .matchedGeometryEffect(id: "mark", in: mark)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focused($focused)
            .focusEffectDisabled()
            .controlFocusRing(preview?.focused ?? focused)
            .onHover { hovered = $0 }
            .accessibilityLabel(option.title)
            .accessibilityIdentifier(option.identifier ?? "")
            .accessibilityValue(count.map { "\($0)" } ?? "")
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}

// MARK: - Rows

/// A line in a list. Selected, it takes a tint and a mark on its leading edge, so its words and any portrait keep
/// their own colours.
struct WorkspaceRowStyle: ButtonStyle {
    var selected = false
    var tall = false

    func makeBody(configuration: Configuration) -> some View { RowBody(configuration: configuration, selected: selected, tall: tall) }

    private struct RowBody: View {
        let configuration: ButtonStyleConfiguration
        let selected: Bool
        let tall: Bool
        @Environment(\.workspaceStyle) private var style
        @Environment(\.isFocused) private var focused
        @Environment(\.controlPreview) private var preview
        @State private var hovered = false

        var body: some View {
            let state = preview ?? ControlState(hovered: hovered, pressed: configuration.isPressed, focused: focused, selected: selected)
            configuration.label
                .font(style.uiFont(.text))
                .foregroundStyle(style.ink)
                .padding(.horizontal, Gap.inside)
                .frame(maxWidth: .infinity, minHeight: tall ? Height.header : Height.row, alignment: .leading)
                .background { RowFace(state: state) }
                .contentShape(Rectangle())
                .overlay { if state.focused { Rectangle().inset(by: LineWeight.rule).strokeBorder(style.focus, lineWidth: LineWeight.strong).allowsHitTesting(false) } }
                .onHover { hovered = $0 }
                .focusEffectDisabled()
        }
    }
}

struct RowFace: View {
    var surface = SurfaceLight()
    let state: ControlState
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        ZStack(alignment: .leading) {
            if state.selected { style.selectTint } else if state.hovered || state.pressed { style.plateHover }
            if state.selected || state.hovered, surface.applies(to: style) {
                surface.face(style, raised: state.selected)
            }
            if state.selected { mark }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var mark: some View {
        switch style.chrome {
        case .controlPanel:
            // The drawing's index: a small triangle on the margin line.
            HStack(spacing: 0) {
                Rectangle().fill(style.selectMark).frame(width: LineWeight.strong)
                IndexNotch().fill(style.selectMark).frame(width: 5, height: 10)
            }
        case .siloRegister: SiloPlateFill(level: .bright, theme: style.siloTheme).frame(width: Gap.tight)
        case .severanceHousing:
            Rectangle().fill(style.selectMark).frame(width: LineWeight.heavy)
                .shadow(color: Color(hex: SeverancePalette.halo), radius: 4)
        case .pilotHUD: Rectangle().fill(style.selectMark).frame(width: LineWeight.heavy)
        }
    }
}

/// The drawing's corner marks, on every plate laid on the sheet.
struct RegistrationMarks: Shape {
    var arm: CGFloat = 7

    func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: 0.5, dy: 0.5)
        var path = Path()
        for (x, dx) in [(rect.minX, arm), (rect.maxX, -arm)] {
            for (y, dy) in [(rect.minY, arm), (rect.maxY, -arm)] {
                path.addLines([CGPoint(x: x + dx, y: y), CGPoint(x: x, y: y), CGPoint(x: x, y: y + dy)])
            }
        }
        return path
    }
}

private struct IndexNotch: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines([rect.origin, CGPoint(x: rect.maxX, y: rect.midY), CGPoint(x: rect.minX, y: rect.maxY)])
        path.closeSubpath()
        return path
    }
}

// MARK: - Card and panel

/// The plate a card or a panel stands on.
struct CardFace: View {
    var selected = false
    /// A list fills its plate to the edge, so it takes the outline without the inner line.
    var list = false
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        Group {
            switch style.chrome {
            case .controlPanel:
                let shape = RoundedRectangle(cornerRadius: 3)
                shape.fill(style.drawingSurface)
                    .overlay(alignment: .top) { Rectangle().fill(style.litEdge.opacity(style.isDark ? Light.half : 1)).frame(height: LineWeight.rule).padding(.horizontal, 3) }
                    .overlay { shape.strokeBorder(selected ? style.selectMark : style.quietRule, lineWidth: selected ? LineWeight.frame : LineWeight.rule) }
                    .overlay { if !list { RegistrationMarks().stroke(selected ? style.selectMark : style.frameRule, lineWidth: LineWeight.rule) } }
                    .castShadow(.card, style)
            case .siloRegister:
                Rectangle().fill(Color(hex: SiloPalette.tokens(for: style.siloTheme).panel))
                    .overlay { Rectangle().strokeBorder(selected ? style.selectMark : style.frameRule, lineWidth: selected ? LineWeight.frame : LineWeight.rule) }
            case .severanceHousing:
                let shape = RoundedRectangle(cornerRadius: 2)
                shape.fill(Color(hex: SeverancePalette.raised))
                    .overlay { shape.strokeBorder(selected ? style.ink : style.frameRule, lineWidth: LineWeight.rule) }
                    .overlay { if !list { shape.inset(by: 3).strokeBorder(style.quietRule, lineWidth: LineWeight.rule) } }
                    .castShadow(.card, style)
            case .pilotHUD:
                let shape = PilotPlate(cut: 10)
                shape.fill(LinearGradient(colors: [Color(hex: "#171717"), Color(hex: "#0F0F0F")], startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .top) { Rectangle().fill(style.litEdge).frame(height: LineWeight.rule) }
                    .overlay { shape.strokeBorder(selected ? style.ink : style.quietRule, lineWidth: LineWeight.rule) }
                    .castShadow(.card, style)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A card or a panel: a header of one height, a body with one padding, actions along the foot.
struct WorkspaceCard<Content: View, Actions: View>: View {
    var title: String? = nil
    var icon: WorkspaceIcon? = nil
    var detail: String? = nil
    var selected = false
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                HStack(spacing: Gap.close) {
                    if let icon { CapsaGlyph(icon: icon, size: style.glyphs.control).foregroundStyle(style.secondary) }
                    SectionTitle(title)
                    Spacer(minLength: Gap.close)
                    if let detail { Text(verbatim: detail).font(style.monoFont(.label)).foregroundStyle(style.tertiary) }
                }
                .padding(.horizontal, style.gaps.group)
                .frame(height: Height.bar)
                WorkspaceRule(.quiet).padding(.horizontal, style.chrome == .siloRegister ? 0 : style.gaps.group)
            }
            VStack(alignment: .leading, spacing: Gap.close) { content }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(style.gaps.group)
            if Actions.self != EmptyView.self {
                HStack(spacing: Gap.close) { actions }
                    .padding(.horizontal, style.gaps.group)
                    .padding(.bottom, style.gaps.group)
            }
        }
        .background { CardFace(selected: selected) }
    }
}

extension WorkspaceCard where Actions == EmptyView {
    init(title: String? = nil, icon: WorkspaceIcon? = nil, detail: String? = nil, selected: Bool = false, @ViewBuilder content: () -> Content) {
        self.init(title: title, icon: icon, detail: detail, selected: selected, content: content, actions: { EmptyView() })
    }
}

// MARK: - Scrolling

private struct ScrollExtent: Equatable {
    let top: CGFloat
    let bottom: CGFloat
}

/// Content that scrolls, fading at an edge that has more behind it, so a cut line never looks like the end.
struct WorkspaceScroll<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var above = false
    @State private var below = false
    @State private var height: CGFloat = 0
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        ScrollView {
            content.onGeometryChange(for: ScrollExtent.self) { proxy in
                let frame = proxy.frame(in: .named("workspace.scroll"))
                return ScrollExtent(top: frame.minY.rounded(), bottom: frame.maxY.rounded())
            } action: { extent in
                above = extent.top < -1
                below = extent.bottom > height + 1
            }
        }
        .coordinateSpace(.named("workspace.scroll"))
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(above ? 0 : 1), .black], startPoint: .top, endPoint: .bottom).frame(height: DesignScale.fade)
                Rectangle()
                LinearGradient(colors: [.black, .black.opacity(below ? 0 : 1)], startPoint: .top, endPoint: .bottom).frame(height: DesignScale.fade)
            }
        }
    }
}

// MARK: - Rules, titles, tags

extension View {
    /// The mark down the side of words that someone else wrote.
    func quoteMark(_ style: WorkspaceStyle) -> some View {
        overlay(alignment: .leading) { Rectangle().fill(style.selectMark).frame(width: LineWeight.strong).accessibilityHidden(true) }
    }
}

/// The two dividers a layout has: the one that frames a surface, and the quieter one between things of a kind.
struct WorkspaceRule: View {
    var surface = SurfaceLight()
    enum Kind { case frame, quiet }
    var kind = Kind.quiet
    var vertical = false
    @Environment(\.workspaceStyle) private var style

    init(_ kind: Kind = .quiet, vertical: Bool = false) {
        self.kind = kind
        self.vertical = vertical
    }

    var body: some View {
        Rectangle()
            .fill(kind == .frame ? style.frameRule : style.quietRule)
            .opacity(surface.applies(to: style) ? (kind == .frame ? Light.mid : Light.strong) : 1)
            .frame(width: vertical ? LineWeight.rule : nil, height: vertical ? nil : LineWeight.rule)
            .accessibilityHidden(true)
    }
}

/// A group's or a card's title, in the layout's naming face.
struct SectionTitle: View {
    let text: String
    let lineLimit: Int?
    @Environment(\.workspaceStyle) private var style

    init(_ text: String, lineLimit: Int? = 1) {
        self.text = InterfaceLanguage.text(text)
        self.lineLimit = lineLimit
    }

    var body: some View {
        Text(verbatim: style.titleWords(text))
            .font(style.titleFont(.title))
            .textCase(style.capitalKeys ? .uppercase : nil)
            .tracking(style.capitalKeys ? Tracking.caps : 0)
            .foregroundStyle(style.ink)
            .lineLimit(lineLimit)
            .accessibilityLabel(text)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The name of a page, a panel or a window, in the layout's naming face.
struct PageTitle: View {
    let text: String
    var icon: WorkspaceIcon? = nil
    @Environment(\.workspaceStyle) private var style

    init(_ text: String, icon: WorkspaceIcon? = nil) {
        self.text = InterfaceLanguage.text(text)
        self.icon = icon
    }

    var body: some View {
        HStack(spacing: Gap.close) {
            if let icon { CapsaGlyph(icon: icon, size: style.glyphs.control).foregroundStyle(style.secondary) }
            Text(verbatim: style.titleWords(text))
                .font(style.titleFont(.heading))
                .textCase(style.capitalKeys ? .uppercase : nil)
                .tracking(style.capitalKeys ? Tracking.caps : 0)
                .foregroundStyle(style.ink)
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityLabel(text)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// The head of a page's section: its title over the layout's frame rule. The drafting sheet closes the rule with the
/// two ticks of a dimension line, and the tube doubles it.
struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder let trailing: Trailing
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: Gap.close) {
            HStack(spacing: Gap.close) {
                SectionTitle(title)
                Spacer(minLength: Gap.close)
                trailing
            }
            .frame(minHeight: Height.small)
            VStack(spacing: Gap.hair) {
                WorkspaceRule(.frame)
                if style.onCRT { WorkspaceRule(.quiet) }
            }
            .overlay {
                if style.chrome == .controlPanel {
                    HStack { tick; Spacer(); tick }
                }
            }
        }
    }

    private var tick: some View { Rectangle().fill(style.frameRule).frame(width: LineWeight.rule, height: 7).accessibilityHidden(true) }
}

extension SectionHeader where Trailing == EmptyView {
    init(_ title: String) { self.init(title: title) { EmptyView() } }
}

/// A field's name above or beside it.
struct FieldLabel: View {
    let text: String
    @Environment(\.workspaceStyle) private var style

    init(_ text: String) { self.text = InterfaceLanguage.text(text) }

    var body: some View {
        Text(verbatim: text).font(style.uiFont(.label, weight: .medium)).foregroundStyle(style.secondary).lineLimit(1)
    }
}

extension WorkspaceStyle {
    /// A title's words, far enough apart. Silom's space is half a letter wide, so in capitals two words read as one.
    func titleWords(_ title: String) -> String {
        chrome == .siloRegister && SiloType.hasSilom ? title.replacingOccurrences(of: " ", with: "  ") : title
    }

    /// Names and titles: the layout's one display face.
    func titleFont(_ step: DesignScale.TypeStep) -> Font {
        switch chrome {
        case .controlPanel: uiFont(step, weight: .semibold)
        case .siloRegister: SiloType.name(step)
        case .severanceHousing: SeveranceFace.font(step)
        case .pilotHUD: PilotType.title(step)
        }
    }
}

/// What something is doing. Each has its own sign, so it reads without its colour.
enum WorkspaceStatus: String, CaseIterable {
    case idle, working, waiting, done, failed

    var icon: WorkspaceIcon {
        switch self {
        case .idle: .stop
        case .working: .play
        case .waiting: .question
        case .done: .done
        case .failed: .alert
        }
    }

    var title: String {
        switch self {
        case .idle: "Idle"
        case .working: "Working"
        case .waiting: "Waiting"
        case .done: "Done"
        case .failed: "Failed"
        }
    }
}

/// A word about something, small and framed.
struct WorkspaceTag: View {
    let text: String
    var icon: WorkspaceIcon? = nil
    var lit = false
    var alert = false
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        let ink = alert ? style.alert : lit ? style.ink : style.secondary
        HStack(spacing: Gap.tight) {
            if let icon { CapsaGlyph(icon: icon, size: style.glyphs.inline) }
            Text(verbatim: text).font(style.uiFont(.label, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, Gap.close)
        .frame(height: Height.tag)
        .background {
            style.controlOutline.fill(lit ? style.selectTint : .clear)
                .overlay { style.controlOutline.strokeBorder(alert ? style.alert : lit ? style.frameRule : style.quietRule, lineWidth: LineWeight.rule) }
        }
    }
}

// MARK: - Dialog

/// Proposes at most `maxHeight` to its child and keeps the child's natural height when smaller.
/// Unlike `.frame(maxHeight:)`, this never stretches a short dialog to fill the window.
struct MaxHeightLayout: Layout {
    let maxHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let limit = min(proposal.height ?? maxHeight, maxHeight)
        let size = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: limit))
        return CGSize(width: size.width, height: min(size.height, maxHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        child.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

/// A dialog: one header, its content, and its answers along the foot, the way back first and the action last.
/// When a small window leaves less room than the dialog needs, only the content scrolls while the header and answers stay pinned.
struct WorkspaceDialog<Content: View, Answers: View>: View {
    let title: String
    var icon: WorkspaceIcon? = nil
    var width: CGFloat
    var onClose: (() -> Void)? = nil
    @ViewBuilder let content: Content
    @ViewBuilder let answers: Answers
    @Environment(\.workspaceStyle) private var style
    @Environment(\.windowIsNamed) private var named
    @Environment(\.severanceProgramSize) private var programSize
    @Environment(\.modalAvailableSize) private var modalSize

    private var availableSize: CGSize? { programSize ?? modalSize }

    private var bodyContent: some View {
        VStack(alignment: .leading, spacing: style.gaps.group) {
            if named { PageTitle(title).lineLimit(2) }
            content
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.horizontal, style.gaps.section)
        .padding(.top, style.gaps.section)
        .padding(.bottom, Answers.self == EmptyView.self ? style.gaps.section : Gap.inside)
    }

    @ViewBuilder private var answerBar: some View {
        if Answers.self != EmptyView.self {
            HStack(spacing: Gap.close) {
                Spacer(minLength: 0)
                answers
            }
            .padding(.horizontal, style.gaps.section)
            .padding(.top, Gap.close)
            .padding(.bottom, style.gaps.section)
        }
    }

    private func dialogStack(scrolling: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            DialogHeader(title, icon: icon, onClose: onClose)
            if scrolling {
                WorkspaceScroll { bodyContent }
                if Answers.self != EmptyView.self { WorkspaceRule(.quiet) }
            } else {
                bodyContent.fixedSize(horizontal: false, vertical: true)
            }
            answerBar
        }
        .foregroundStyle(style.ink)
    }

    var body: some View {
        let dialogWidth = min(width, max(320, availableSize?.width ?? width))
        Group {
            if let maxHeight = availableSize?.height {
                MaxHeightLayout(maxHeight: maxHeight) {
                    ViewThatFits(in: .vertical) {
                        dialogStack(scrolling: false)
                        dialogStack(scrolling: true)
                    }
                }
            } else {
                dialogStack(scrolling: false)
            }
        }
        .frame(width: dialogWidth)
    }
}

/// The band a dialog, a sheet or a floating window is named in: its sign and name, its own tools, and the way out.
/// The tube draws it as the dossier title bar he picked (`sev-panels-retro-os-dossier`).
struct WindowBar<Tools: View>: View {
    let title: String
    var icon: WorkspaceIcon? = nil
    var detail: String? = nil
    /// The window in front is lit; the ones behind it step back.
    var front = true
    /// A window that can be dragged shows its grip.
    var movable = false
    var closeLabel = "Close"
    var onClose: (() -> Void)? = nil
    @ViewBuilder let tools: Tools
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        let ink = front ? style.ink : style.secondary
        HStack(spacing: Gap.close) {
            if movable, !style.onCRT { grip }
            if let icon {
                CapsaGlyph(icon: icon, size: style.glyphs.control).foregroundStyle(front && style.onCRT ? style.ink : style.secondary)
                if style.chrome == .controlPanel { WorkspaceRule(.quiet, vertical: true).frame(height: Height.bar).padding(.horizontal, Gap.tight) }
            }
            HStack(spacing: Gap.close) {
                if style.onCRT { Text(verbatim: "FORELOOP //").foregroundStyle(style.secondary).accessibilityHidden(true) }
                Text(verbatim: style.titleWords(title))
                    .textCase(style.capitalKeys ? .uppercase : nil)
                    .truncationMode(.middle)
                    .accessibilityLabel(title).accessibilityAddTraits(.isHeader)
            }
            .font(style.titleFont(.title)).tracking(style.capitalKeys ? Tracking.caps : 0).lineLimit(1)
            if let detail { Text(verbatim: detail).font(style.uiFont(.text)).foregroundStyle(style.secondary).lineLimit(1).truncationMode(.middle) }
            Spacer(minLength: Gap.close)
            tools
            if let onClose {
                if style.onCRT {
                    RetroOSWindowButton(symbol: .close, isFront: front, label: closeLabel, help: "\(closeLabel)  esc") { InterfaceSounds.shared.press(.fold, onClose) }
                } else {
                    Button { InterfaceSounds.shared.press(.fold, onClose) } label: { CapsaGlyph(icon: .close, size: style.glyphs.control) }
                        .buttonStyle(DialogCloseStyle())
                        .workspaceHelp(closeLabel, shortcut: "esc")
                        .accessibilityLabel(closeLabel)
                }
            }
        }
        .foregroundStyle(ink)
        .padding(.leading, style.gaps.group)
        .padding(.trailing, onClose == nil || style.onCRT ? style.gaps.group : Gap.close)
        .frame(height: Height.bar)
        .background {
            switch style.chrome {
            case .severanceHousing:
                (front ? SeveranceDossierPalette.titleBarActive : SeveranceDossierPalette.titleBarInactive)
                    .overlay(alignment: .top) { Rectangle().fill(style.ink.opacity(front ? Light.low : Light.faint)).frame(height: LineWeight.rule) }
            case .siloRegister: Color(hex: SiloPalette.tokens(for: style.siloTheme).bandFill)
            case .pilotHUD: Color(hex: "#1B1B1B")
            case .controlPanel: style.plate
            }
        }
        .overlay(alignment: .bottom) { WorkspaceRule(style.chrome == .pilotHUD || !front ? .quiet : .frame) }
    }

    private var grip: some View {
        HStack(spacing: Gap.hair) {
            ForEach(0..<2, id: \.self) { _ in
                VStack(spacing: Gap.hair) {
                    ForEach(0..<3, id: \.self) { _ in Rectangle().fill(style.tertiary).frame(width: 2, height: 2) }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The head of a dialog's or a window's own page. Where the frame around it already says the name, it carries only the
/// page's tools, or nothing.
struct DialogHeader<Tools: View>: View {
    let title: String
    var icon: WorkspaceIcon? = nil
    var detail: String? = nil
    var onClose: (() -> Void)? = nil
    @ViewBuilder let tools: Tools
    @Environment(\.workspaceStyle) private var style
    @Environment(\.windowIsNamed) private var named

    init(_ title: String, icon: WorkspaceIcon? = nil, detail: String? = nil, onClose: (() -> Void)? = nil, @ViewBuilder tools: () -> Tools) {
        self.title = InterfaceLanguage.text(title)
        self.icon = icon
        self.detail = detail
        self.onClose = onClose
        self.tools = tools()
    }

    var body: some View {
        if !named {
            WindowBar(title: title, icon: icon, detail: detail, onClose: onClose) { tools }
        } else if Tools.self != EmptyView.self || detail != nil {
            HStack(spacing: Gap.close) {
                if let detail { Text(verbatim: detail).font(style.uiFont(.text, weight: .medium)).lineLimit(1).truncationMode(.middle) }
                Spacer(minLength: Gap.close)
                tools
            }
            .padding(.horizontal, style.gaps.group)
            .frame(height: Height.bar)
            .overlay(alignment: .bottom) { WorkspaceRule(.quiet) }
        }
    }
}

extension DialogHeader where Tools == EmptyView {
    init(_ title: String, icon: WorkspaceIcon? = nil, detail: String? = nil, onClose: (() -> Void)? = nil) {
        self.init(title, icon: icon, detail: detail, onClose: onClose) { EmptyView() }
    }
}

private struct WindowIsNamedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True inside a frame whose own bar already names the window.
    var windowIsNamed: Bool {
        get { self[WindowIsNamedKey.self] }
        set { self[WindowIsNamedKey.self] = newValue }
    }
}

private struct DialogCloseStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { CloseBody(configuration: configuration) }

    private struct CloseBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.workspaceStyle) private var style
        @Environment(\.isFocused) private var focused
        @State private var hovered = false

        var body: some View {
            let on = hovered || configuration.isPressed
            configuration.label
                .foregroundStyle(on ? style.ink : style.secondary)
                .frame(width: Height.control, height: Height.control)
                .background { if on { style.controlOutline.fill(style.plateHover) } }
                .contentShape(Rectangle())
                .controlFocusRing(focused)
                .onHover { hovered = $0 }
                .focusEffectDisabled()
        }
    }
}

extension View {
    /// What a dialog stands on: its ground, the outline drawn over its own header, and the shadow that lifts it.
    func dialogFace() -> some View { modifier(DialogFace()) }
}

struct DialogFace: ViewModifier {
    @Environment(\.workspaceStyle) private var style

    private var outline: AnyInsettableShape {
        switch style.chrome {
        case .controlPanel: AnyInsettableShape(RoundedRectangle(cornerRadius: 3))
        case .siloRegister: AnyInsettableShape(Rectangle())
        case .severanceHousing: AnyInsettableShape(RoundedRectangle(cornerRadius: 2))
        case .pilotHUD: AnyInsettableShape(PilotPlate(cut: 14))
        }
    }

    private var ground: Color {
        switch style.chrome {
        case .controlPanel: style.drawingSurface
        case .siloRegister: Color(hex: SiloPalette.tokens(for: style.siloTheme).panel)
        case .severanceHousing: Color(hex: SeverancePalette.dialog)
        case .pilotHUD: Color(hex: PilotTones.roadster.sheet)
        }
    }

    func body(content: Content) -> some View {
        let shape = outline
        content
            .background(ground)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(style.onCRT ? style.primaryFill : style.frameRule, lineWidth: style.onCRT || style.chrome == .siloRegister ? LineWeight.frame : LineWeight.rule)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            .padding(style.chrome == .siloRegister ? Gap.tight : 0)
            .background {
                // The register's dialogs wear its double rule.
                Group {
                    if style.chrome == .siloRegister {
                        Rectangle().fill(Color(hex: SiloPalette.tokens(for: style.siloTheme).ground))
                            .overlay { Rectangle().strokeBorder(style.frameRule, lineWidth: LineWeight.rule) }
                    } else {
                        shape.fill(ground)
                    }
                }
                .castShadow(.window, style)
                .accessibilityHidden(true)
            }
    }
}

struct AnyInsettableShape: InsettableShape {
    private let trace: @Sendable (CGRect, CGFloat) -> Path
    private var inset: CGFloat = 0

    init<S: InsettableShape>(_ shape: S) { trace = { rect, inset in shape.inset(by: inset).path(in: rect) } }

    func path(in rect: CGRect) -> Path { trace(rect, inset) }

    func inset(by amount: CGFloat) -> AnyInsettableShape {
        var shape = self
        shape.inset += amount
        return shape
    }
}

/// A short message about something that just happened, with at most one thing to do about it. It wraps, and it stays
/// until it is answered or closed.
struct WorkspaceNotice<Action: View>: View {
    let text: String
    var icon: WorkspaceIcon = .done
    var alert = false
    var onClose: (() -> Void)? = nil
    @ViewBuilder let action: Action
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        // The first line, the sign and the buttons share one centre, however far the words run on.
        HStack(alignment: .top, spacing: Gap.close) {
            CapsaGlyph(icon: icon, size: style.glyphs.inline).foregroundStyle(alert ? style.alert : style.secondary)
                .frame(height: Height.small)
            Text(verbatim: text).font(style.uiFont(.text)).lineSpacing(style.scale.lineSpacing(.text))
                .foregroundStyle(style.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, Gap.tight)
                .frame(maxWidth: 420, alignment: .leading)
            action
            if let onClose {
                WorkspaceIconButton(icon: .close, label: "Close", size: .small, action: onClose)
            }
        }
        .padding(.leading, Gap.inside)
        .padding(.trailing, onClose == nil ? Gap.inside : Gap.close)
        .padding(.vertical, Gap.close)
        .frame(minHeight: Height.bar)
        // As tall as its words, whatever height is offered.
        .fixedSize(horizontal: false, vertical: true)
        .background { CardFace(list: true) }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Empty, loading, error

/// A place with nothing in it yet: what it is for, and the one thing to do about it.
struct WorkspaceEmpty<Action: View>: View {
    let icon: WorkspaceIcon
    let title: String
    let message: String
    @ViewBuilder let action: Action
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        VStack(spacing: style.gaps.group) {
            CapsaGlyph(icon: icon, size: style.glyphs.feature)
                .foregroundStyle(style.secondary)
                .frame(width: Height.header + Gap.close, height: Height.header + Gap.close)
                .background { CardFace() }
            VStack(spacing: Gap.tight) {
                Text(verbatim: style.titleWords(InterfaceLanguage.text(title))).font(style.titleFont(.title))
                    .textCase(style.capitalKeys ? .uppercase : nil)
                    .foregroundStyle(style.ink)
                    .accessibilityLabel(InterfaceLanguage.text(title)).accessibilityAddTraits(.isHeader)
                Text(verbatim: InterfaceLanguage.text(message)).font(style.uiFont(.text)).lineSpacing(style.scale.lineSpacing(.text))
                    .foregroundStyle(style.secondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            action
        }
        .frame(maxWidth: 360)
        .accessibilityElement(children: .contain)
    }
}

/// Work in progress: five cells filling in turn, at the layout's own pace. Reduce Motion leaves one lit.
struct WorkspaceProgress: View {
    var label: String? = nil
    @Environment(\.workspaceStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlPreview) private var preview

    var body: some View {
        HStack(spacing: Gap.close) {
            TimelineView(.animation(minimumInterval: 0.12, paused: reduceMotion || preview != nil)) { context in
                let lit = reduceMotion || preview != nil ? 2 : Int(context.date.timeIntervalSinceReferenceDate / 0.16) % 6
                HStack(spacing: Gap.hair) {
                    ForEach(0..<5, id: \.self) { cell in
                        Rectangle().fill(cell == lit ? style.ink : cell == lit - 1 ? style.tertiary : style.quietRule)
                            .frame(width: Gap.tight, height: Gap.inside)
                    }
                }
            }
            .accessibilityHidden(true)
            if let label { Text(verbatim: InterfaceLanguage.text(label)).font(style.uiFont(.label)).foregroundStyle(style.secondary) }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Depth

/// How far a surface stands off the one below it.
enum Elevation {
    /// A card on a page.
    case card
    /// A menu or a popover.
    case menu
    /// The window or dialog in front, and one behind it.
    case window, behind

    var contact: (radius: CGFloat, y: CGFloat) {
        switch self {
        case .card: (1, 1)
        case .menu, .behind: (3, 1)
        case .window: (4, 2)
        }
    }

    var pool: (radius: CGFloat, y: CGFloat) {
        switch self {
        case .card: (10, 5)
        case .menu: (16, 8)
        case .behind: (12, 6)
        case .window: (28, 16)
        }
    }
}

/// Light falls from above in every layout, so a shadow is a tight line where two plates meet and a wide soft pool under
/// them, both in the ground's own colour. The tube also lights the glass around whatever is in front. Give it a plain
/// filled shape, never a view with words in it, or the words are drawn again in the blur.
struct CastShadow: ViewModifier {
    let elevation: Elevation
    let style: WorkspaceStyle
    @Environment(\.severanceProgramStrength) private var strength
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let quiet = elevation == .card || elevation == .behind
        let contactLight = style.isDark ? (quiet ? Light.half : Light.strong) : (quiet ? Light.faint : Light.soft)
        let poolLight = style.isDark ? (quiet ? Light.mid : Light.half) : (quiet ? Light.faint : Light.low)
        let glows = style.onCRT && !quiet && contrast != .increased
        content
            .shadow(color: style.shade.opacity(contactLight), radius: elevation.contact.radius, y: elevation.contact.y)
            .shadow(color: style.shade.opacity(poolLight), radius: elevation.pool.radius, y: elevation.pool.y)
            .shadow(color: glows ? Color(hex: SeverancePalette.halo).opacity(Light.low * strength) : .clear, radius: 10)
    }
}

extension View {
    func castShadow(_ elevation: Elevation, _ style: WorkspaceStyle) -> some View {
        modifier(CastShadow(elevation: elevation, style: style))
    }
}

// MARK: - Motion

/// Three curves for the whole app. Things arrive by slowing down, leave sooner and settle at once, and travel with both.
/// None of them starts slowly, because that is the moment someone is watching.
enum WorkspaceMotion {
    static func enter(_ seconds: Double) -> Animation { .timingCurve(0.23, 1, 0.32, 1, duration: seconds * pace) }
    static func leave(_ seconds: Double) -> Animation { .timingCurve(0.32, 0.72, 0, 1, duration: seconds * pace) }
    static func move(_ seconds: Double) -> Animation { .timingCurve(0.65, 0, 0.35, 1, duration: seconds * pace) }

    /// A photograph takes longer than a whole movement, so `--ui-audit-motion` plays the same curves 24 times slower.
    private static let pace: Double = ProcessInfo.processInfo.arguments.contains("--ui-audit-motion") ? 24 : 1

    /// Probes photograph a surface as soon as it opens, so there it opens at once. `--ui-audit-motion` keeps the movement.
    static let still = ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("--probe") }
        && !ProcessInfo.processInfo.arguments.contains("--ui-audit-motion")
}

/// Where something comes from when it opens.
enum Arrival {
    /// A menu grows out of the control that opened it.
    case menu(UnitPoint)
    /// A window or a dialog's plate rises into its place.
    case window
    /// A notice drops from the edge above it.
    case notice

    fileprivate var seconds: Double {
        if case .menu = self { MotionStep.menu } else { MotionStep.panel }
    }
}

/// The movement, once, as the surface opens. With Reduce Motion it is only the fade that carries it.
private struct Arrives: ViewModifier {
    let kind: Arrival
    let moves: Bool
    @State private var placed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let away = moves && !placed && !reduceMotion && !WorkspaceMotion.still
        Group {
            switch kind {
            case .menu(let anchor): content.scaleEffect(away ? 0.96 : 1, anchor: anchor)
            case .window: content.offset(y: away ? Gap.inside : 0)
            case .notice: content.offset(y: away ? -Gap.inside : 0)
            }
        }
        .onAppear {
            guard !placed else { return }
            withAnimation(WorkspaceMotion.enter(kind.seconds)) { placed = true }
        }
    }
}

extension View {
    /// Moves a surface into place as it opens. Something opened from the keyboard many times a day passes `moves: false`.
    func arrives(_ kind: Arrival, moves: Bool = true) -> some View { modifier(Arrives(kind: kind, moves: moves)) }
}

extension AnyTransition {
    /// The fade that goes with it. Closing is one step quicker than opening.
    static var surface: AnyTransition {
        if WorkspaceMotion.still { return .identity }
        return .asymmetric(insertion: .opacity.animation(WorkspaceMotion.enter(MotionStep.menu)),
                           removal: .opacity.animation(WorkspaceMotion.leave(MotionStep.state)))
    }
}
