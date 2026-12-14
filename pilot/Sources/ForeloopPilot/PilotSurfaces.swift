import AppKit
import ForeloopCore
import SwiftUI

// Roadster uses solid neutral plates. A filled key names the default answer.
// Red and a separate glyph identify a warning. A 2 pt outside ring shows keyboard focus.

/// The window's ground, edge to edge (D-034).
struct PilotBackdrop: View {
    let style: WorkspaceStyle
    var body: some View { style.rail.accessibilityHidden(true) }
}

/// A sheet in Roadster: the Look's body type, the focus colour for system controls, and its own buttons.
struct PilotSurfaceDress: ViewModifier {
    let style: WorkspaceStyle

    func body(content: Content) -> some View {
        content
            .font(style.uiFont(size: 12.5))
            .tint(style.accent)
            .buttonStyle(PilotSurfaceButtonStyle(style: style))
    }
}

/// A sheet's sub-line: the terminal's monospace in the secondary tone, as under the study's sheet titles.
struct PilotSubtitle: ViewModifier {
    let style: WorkspaceStyle
    func body(content: Content) -> some View {
        content.font(PilotType.value(11.5)).foregroundStyle(style.secondary)
    }
}

/// A frameless text button: the secondary tone, the ink and the bracket outline on hover.
struct PilotQuietButton: ViewModifier {
    let style: WorkspaceStyle
    func body(content: Content) -> some View {
        content.buttonStyle(PilotSurfaceButtonStyle(style: style, quiet: true))
    }
}

/// The keyboard focus ring of a plain button in a panel or sheet: square, 2 pt, in the focus colour.
struct PilotFocusRing: ViewModifier {
    let style: WorkspaceStyle
    let cornerRadius: CGFloat
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .focusEffectDisabled()
            .overlay {
                if focused {
                    Rectangle().inset(by: -2).strokeBorder(style.focus, lineWidth: 2).allowsHitTesting(false)
                }
            }
    }
}

/// A side panel (Projects, files, Looks) flush with the bands: the sheet's dress, ruled off from the HUD at both
/// sides in the rim.
struct PilotPanelDress: ViewModifier {
    let style: WorkspaceStyle

    func body(content: Content) -> some View {
        content
            .modifier(PilotSurfaceDress(style: style))
            .overlay {
                HStack(spacing: 0) {
                    Rectangle().fill(style.rim).frame(width: 1)
                    Spacer(minLength: 0)
                    Rectangle().fill(style.rim).frame(width: 1)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}

/// A row with a separate action or preview keeps its ink and shows selection at its edge.
struct PilotRowSignal: ViewModifier {
    let selected: Bool
    let style: WorkspaceStyle

    func body(content: Content) -> some View {
        content.overlay {
            if selected && style.chrome == .pilotHUD {
                Rectangle().strokeBorder(style.bracket, lineWidth: 1)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(style.focus).frame(width: 4).padding(.vertical, 4)
                    }
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

/// A one-line field: the terminal's canvas outlined in the bracket, its text in the monospace, and while it has the
/// keyboard a signal outline with a soft signal halo. Its own focus binding sits beside the caller's, so a caller's
/// `focused` still moves the keys into the field.
struct PilotField: ViewModifier {
    let style: WorkspaceStyle
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .textFieldStyle(PilotFieldStyle(style: style))
            .focused($focused)
            .modifier(PilotFieldFrame(style: style, focused: focused))
    }
}

/// A field's outline: the bracket at rest, and with the keyboard the signal with a soft signal halo.
struct PilotFieldFrame: ViewModifier {
    let style: WorkspaceStyle
    let focused: Bool

    func body(content: Content) -> some View {
        content
            .overlay {
                Rectangle().strokeBorder(focused ? style.focus : style.bracket, lineWidth: 1).allowsHitTesting(false)
            }
            .overlay {
                if focused {
                    Rectangle().inset(by: -3).strokeBorder(style.focus.opacity(0.3), lineWidth: 3).allowsHitTesting(false)
                }
            }
    }
}

private struct PilotFieldStyle: TextFieldStyle {
    let style: WorkspaceStyle

    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .textFieldStyle(.plain)
            .font(PilotType.value(12))
            .foregroundStyle(style.ink)
            .padding(.horizontal, 10)
            .frame(minHeight: 30)
            .background(style.terminal)
    }
}

/// A sheet's title: SF Pro at its expanded width.
struct PilotSurfaceTitle: View {
    let text: String
    let style: WorkspaceStyle
    let size: CGFloat

    var body: some View {
        Text(verbatim: text)
            .font(PilotType.title(size - 1))
            .accessibilityAddTraits(.isHeader)
    }
}

/// The rule between a surface's header, body and footer: a hairline in the rim.
struct PilotRule: View {
    let style: WorkspaceStyle
    var body: some View { Rectangle().fill(style.rim).frame(height: 1).accessibilityHidden(true) }
}

/// The window's own menus (the Layout menu) in the Look's appearance and the HUD's expanded type. The system draws
/// the menu's shape and highlight; the study's drawn popover is a follow-up.
@MainActor
enum PilotMenu {
    static func dress(_ menu: NSMenu, style: WorkspaceStyle) {
        menu.appearance = NSAppearance(named: style.isDark ? .darkAqua : .aqua)
        menu.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
    }
}

/// The lower corner and short live edge match the sheet's keys. Keep the shadow off the type.
struct PilotModalFrame: ViewModifier {
    let style: WorkspaceStyle

    func body(content: Content) -> some View {
        let shell = PilotPlate(cut: 17)
        content
            .background(Color(hex: style.pilot.panel))
            .clipShape(shell)
            .background(shell.fill(style.terminal)
                .shadow(color: style.focus.opacity(0.12), radius: 44)
                .shadow(color: .black.opacity(0.52), radius: 28, y: 16))
            .overlay {
                shell.stroke(style.focus.opacity(0.88), lineWidth: 1).allowsHitTesting(false)
                PilotLiveEdge(style: style)
            }
    }
}

// MARK: - Buttons

/// What a Roadster button is: filled for the primary action, outlined for the rest, in the alert colour when it
/// destroys, and frameless when quiet.
enum PilotButtonKind {
    case primary, secondary, destructive, quiet
}

/// A Roadster button's face (the states render): its label in expanded capitals, the plate for its kind, a hover
/// state, the pressed state, and the focus ring outside it. An optional hint follows the label in the monospace, as
/// "Return" follows Cancel.
struct PilotButtonFace: View {
    let title: String
    var icon: WorkspaceIcon? = nil
    let kind: PilotButtonKind
    var large = false
    var hint: String? = nil
    var capitals = true
    let hovered: Bool
    let pressed: Bool
    let focused: Bool
    let enabled: Bool
    let style: WorkspaceStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let key = PilotPlate(cut: large ? 8 : 5)
        HStack(spacing: 6) {
            // Keep destructive actions identifiable independently of hue.
            if let icon {
                CapsaGlyph(icon: icon, style: style.look.icons, size: 12)
            } else if kind == .destructive {
                CapsaGlyph(icon: .alert, style: style.look.icons, size: 12)
            }
            if capitals {
                Text(verbatim: title.uppercased())
                    .font(PilotType.micro(large ? 10.5 : 10))
                    .tracking(1.25)
                    .lineLimit(large ? nil : 1)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(verbatim: InterfaceLanguage.text(title))
                    .font(PilotType.body(12, weight: .medium))
                    .lineLimit(1)
            }
            if let hint {
                Text(verbatim: hint)
                    .font(PilotType.value(10))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .overlay { Rectangle().strokeBorder(foreground, lineWidth: 1) }
                    .fixedSize()
                    .padding(.leading, 2)
            }
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, kind == .quiet ? 8 : 12)
        .padding(.vertical, large ? 7 : 0)
        .frame(maxWidth: large ? .infinity : nil, minHeight: large ? 36 : 28)
        .background(background, in: key)
        .overlay {
            key.stroke(outline, lineWidth: 1)
            if focused {
                key.stroke(style.focus, lineWidth: 2).padding(-3)
            }
        }
        .shadow(color: pressed && !reduceMotion ? style.focus.opacity(0.48) : .clear, radius: 5)
        .animation(reduceMotion || pressed ? nil : .easeOut(duration: 0.12), value: pressed)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: hovered)
        .contentShape(Rectangle())
        .fixedSize(horizontal: !large, vertical: true)
        .opacity(enabled ? 1 : 0.45)
    }

    private var foreground: Color {
        kind == .primary || pressed ? style.accentInk : style.ink
    }

    private var background: Color {
        if kind == .primary { return pressed ? style.focus.opacity(0.76) : style.focus }
        if pressed { return style.focus.opacity(0.84) }
        if focused { return style.focus.opacity(0.30) }
        if hovered { return style.focus.opacity(0.14) }
        return kind == .quiet ? .clear : style.focus.opacity(0.035)
    }

    private var outline: Color {
        if kind == .quiet && !hovered && !focused { return .clear }
        return style.focus.opacity(hovered || focused || pressed || kind == .primary ? 1 : 0.64)
    }
}

/// The action buttons of Explore agents and the install sheet, drawn by Roadster.
struct PilotActionButtonStyle: ButtonStyle {
    let button: ActionButtonLook
    let style: WorkspaceStyle

    func makeBody(configuration: Configuration) -> some View {
        let kind: PilotButtonKind = switch button.kind {
        case .primary: .primary
        case .secondary: .secondary
        case .quiet: .quiet
        }
        PilotButtonFace(title: button.title, icon: button.icon, kind: kind, hovered: button.hovered,
                        pressed: configuration.isPressed, focused: button.focused, enabled: button.enabled, style: style)
    }
}

/// Buttons that keep the system's default style in a Roadster sheet: outlined plates, the alert colour for a
/// destructive role. Their labels stay as written, since changing a label's case would change the name VoiceOver reads.
struct PilotSurfaceButtonStyle: ButtonStyle {
    let style: WorkspaceStyle
    var quiet = false

    func makeBody(configuration: Configuration) -> some View {
        PilotSurfaceButton(configuration: configuration, style: style, quiet: quiet)
    }
}

private struct PilotSurfaceButton: View {
    let configuration: ButtonStyleConfiguration
    let style: WorkspaceStyle
    let quiet: Bool
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused

    var body: some View {
        let destructive = configuration.role == .destructive
        let ink = destructive ? style.alert : quiet && !hovered ? style.secondary : style.ink
        HStack(spacing: 5) {
            // Pair an alert glyph with the destructive role.
            if destructive { CapsaGlyph(icon: .alert, style: style.look.icons, size: 11).accessibilityHidden(true) }
            configuration.label
        }
            .font(PilotType.body(12, weight: .medium))
            .lineLimit(1)
            .foregroundStyle(configuration.isPressed ? style.accentInk : ink)
            .padding(.horizontal, quiet ? 6 : 12)
            .frame(minHeight: quiet ? 22 : 28)
            .background(configuration.isPressed ? style.accent : hovered && !quiet ? style.elevated : .clear)
            .overlay {
                Rectangle().strokeBorder(destructive ? style.alert : quiet ? (hovered ? style.bracket : .clear)
                                         : hovered ? style.mist : style.bracket, lineWidth: 1)
            }
            .overlay {
                if focused { Rectangle().inset(by: -3).strokeBorder(style.focus, lineWidth: 2) }
            }
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.45)
            .onHover { hovered = $0 }
    }
}

/// A Roadster button that draws itself, for the confirmation: a button with its own focus state and hover.
struct PilotButton: View {
    let title: String
    var icon: WorkspaceIcon? = nil
    let kind: PilotButtonKind
    var large = false
    var hint: String? = nil
    let style: WorkspaceStyle
    let action: () -> Void
    @State private var hovered = false
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) { EmptyView() }
            .buttonStyle(PilotButtonStyle(title: title, icon: icon, kind: kind, large: large, hint: hint,
                                          hovered: hovered, focused: focused, enabled: enabled, style: style))
            .focused($focused)
            .focusEffectDisabled()
            .onHover { hovered = $0 }
            .accessibilityLabel(title)
    }
}

private struct PilotButtonStyle: ButtonStyle {
    let title: String
    let icon: WorkspaceIcon?
    let kind: PilotButtonKind
    let large: Bool
    let hint: String?
    let hovered: Bool
    let focused: Bool
    let enabled: Bool
    let style: WorkspaceStyle

    func makeBody(configuration: Configuration) -> some View {
        PilotButtonFace(title: title, icon: icon, kind: kind, large: large, hint: hint, hovered: hovered,
                        pressed: configuration.isPressed, focused: focused, enabled: enabled, style: style)
    }
}

// MARK: - The confirmation

/// The question has its own symbol plate and two lines of hierarchy. Only the Return key is lit.
/// The order and shortcuts stay the same whether Return cancels or submits a harmless form.
struct PilotConfirmationSheet: View {
    let title: String
    let message: String
    let confirmTitle: String
    var cancelTitle = "Cancel"
    let returnCancels: Bool
    let field: (prompt: String, text: Binding<String>)?
    let rememberPaste: Binding<Bool>?
    let style: WorkspaceStyle
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 2) {
                CapsaGlyph(icon: field != nil ? .pencil : returnCancels ? .alert : .approval,
                           style: .line, size: returnCancels ? 64 : 43, layout: .roadster)
                    .foregroundStyle(style.focus)
                    .frame(width: returnCancels ? 92 : 72, height: returnCancels ? 92 : 72)
                    .background {
                        Canvas { ctx, size in
                            for row in stride(from: 1.0, to: size.height, by: 4) {
                                let strip = CGRect(x: 0, y: row, width: size.width, height: 1)
                                ctx.fill(Path(strip), with: .color(style.focus.opacity(0.17)))
                            }
                        }
                    }
                    .accessibilityHidden(true)
                VStack(spacing: 2) {
                    Text(InterfaceLanguage.text(field != nil ? "Name" : returnCancels ? "Warning" : "Confirm").uppercased())
                        .font(PilotType.title(returnCancels ? 28 : 17, weight: .semibold))
                        .tracking(returnCancels ? 3 : 2)
                        .foregroundStyle(style.focus)
                        .lineLimit(1).minimumScaleFactor(0.74)
                        .padding(.horizontal, 38)
                        .frame(maxWidth: .infinity, minHeight: returnCancels ? 50 : 30)
                        .background(style.focus.opacity(0.12))
                        .accessibilityHidden(true)
                    Text(verbatim: InterfaceLanguage.text(title))
                        .font(PilotType.title(15))
                        .foregroundStyle(style.ink)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, 36).padding(.vertical, 6)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(style.focus.opacity(0.21))
                }
                .overlay(alignment: .trailing) {
                    PilotSignalBars(style: style).frame(width: 28).padding(.trailing, 6)
                        .allowsHitTesting(false)
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: InterfaceLanguage.text(message))
                    .font(PilotType.body(13))
                    .foregroundStyle(style.ink)
                    .multilineTextAlignment(field == nil ? .center : .leading)
                    .frame(maxWidth: .infinity, alignment: field == nil ? .center : .leading)
                    .lineSpacing(2.5)
                    .fixedSize(horizontal: false, vertical: true)
                if let field {
                    VStack(alignment: .leading, spacing: 5) {
                        PilotKey(text: field.prompt, color: style.secondary).accessibilityHidden(true)
                        TextField("", text: field.text)
                            .modifier(PilotField(style: style))
                            .accessibilityLabel(field.prompt)
                            .onSubmit(onConfirm)
                    }
                }
                if let rememberPaste { RememberPasteToggle(isOn: rememberPaste, style: style) }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(style.focus.opacity(0.135), in: PilotPlate(cut: 20))
            HStack(spacing: 3) {
                PilotButton(title: cancelTitle, kind: returnCancels ? .primary : .secondary, large: true,
                            hint: returnCancels ? "Return" : "Esc", style: style, action: onCancel)
                    .keyboardShortcut(returnCancels ? .defaultAction : .cancelAction)
                PilotButton(title: confirmTitle, kind: returnCancels ? .destructive : .primary, large: true,
                            hint: returnCancels ? nil : "Return", style: style, action: onConfirm)
                    .keyboardShortcut(returnCancels ? nil : .defaultAction)
            }
            .padding(.top, 5)
            .background {
                // Escape cancels wherever focus is, even while Return belongs to Cancel: a key equivalent, not a key
                // press that needs a first responder. Not seen, not read, not in the Tab order.
                if returnCancels {
                    Button(cancelTitle, action: onCancel)
                        .keyboardShortcut(.cancelAction)
                        .opacity(0)
                        .frame(width: 0, height: 0)
                        .focusable(false)
                        .accessibilityHidden(true)
                }
            }
        }
        .padding(11)
        .frame(width: 456, alignment: .leading)
        .background(Color(hex: style.pilot.sheet))
        .onExitCommand(perform: onCancel)
    }
}

/// The small capital line over a sheet's title, as SPACES sits over Explore agents in the study.
struct PilotOverline: View {
    let text: String
    let style: WorkspaceStyle
    var body: some View { PilotKey(text: text, color: style.mist).accessibilityHidden(true) }
}

/// A Space's mark in a list (Explore agents): a square outlined in the bracket, as in the study's sheet.
struct PilotMarkTile: View {
    let spaceID: String
    let style: WorkspaceStyle
    var size: CGFloat = 34

    var body: some View {
        SpaceMark(spaceID: spaceID, size: size * 0.5, iconStyle: style.look.icons)
            .foregroundStyle(style.ink)
            .frame(width: size - 4, height: size - 4)
            .overlay { Rectangle().strokeBorder(style.bracket, lineWidth: 1) }
            .accessibilityHidden(true)
    }
}
