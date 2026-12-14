import AppKit
import ForeloopCore
import SwiftUI

/// The window's own background, decided by the layout's chrome (D-034). Severance's is the navy housing (D-034, D-060),
/// lit from above, so its top edge carries the title bar and the lower edges turn away from the light.
struct WindowBackdrop: View {
    let style: WorkspaceStyle

    var body: some View {
        switch style.chrome {
        case .controlPanel: ControlPanelBackdrop(style: style)
        case .siloRegister: SiloBackdrop(style: style)
        case .severanceHousing: SeveranceHousing()
        case .pilotHUD: PilotBackdrop(style: style)
        }
    }
}

/// Severance's navy housing as the whole window (D-034, D-060): lit from above, with a soft sheen across the top edge
/// that carries the title bar, and the edges turning away from the light.
struct SeveranceHousing: View {
    var body: some View {
        LinearGradient(colors: [Color(hex: SeverancePalette.housingTop), Color(hex: SeverancePalette.housingBottom)],
                       startPoint: .top, endPoint: .bottom)
            .overlay(alignment: .top) {
                LinearGradient(colors: [.white.opacity(0.06), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 44)
                    .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.14)).frame(height: 1) }
            }
            .overlay {
                ZStack {
                    LinearGradient(colors: [.clear, .black.opacity(0.26)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 40)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                    HStack(spacing: 0) {
                        LinearGradient(colors: [.black.opacity(0.2), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 14)
                        Spacer(minLength: 0)
                        LinearGradient(colors: [.clear, .black.opacity(0.2)], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 14)
                    }
                    .mask(LinearGradient(colors: [.black.opacity(0.25), .black], startPoint: .top, endPoint: .bottom))
                }
            }
            .accessibilityHidden(true)
    }
}

extension View {
    /// Dresses a sheet in the layout's chrome. In Severance the sheet is another screen of the same terminal: the palette, the screen's type for anything without its own font, a dark window so
    /// system controls, menus and alerts match, and controls tinted in the ink.
    @ViewBuilder func surfaceChrome(_ style: WorkspaceStyle) -> some View {
        switch style.chrome {
        case .siloRegister:
            modifier(SiloSurfaceDress(style: style))
                .toggleStyle(WorkspaceToggleStyle(style: style))
        case .pilotHUD:
            modifier(PilotSurfaceDress(style: style))
                .toggleStyle(WorkspaceToggleStyle(style: style))
        case .severanceHousing:
            self
                .font(style.uiFont(size: 12.5))
                .tint(style.accent)
                // Buttons that keep the system's default style become the screen's bins.
                .buttonStyle(CRTSurfaceButtonStyle(style: style))
                .toggleStyle(WorkspaceToggleStyle(style: style))
                // Dark inside the sheet only: drawn in the window now (#31), a preferred scheme would turn the window.
                .environment(\.colorScheme, .dark)
        case .controlPanel:
            // The control panel's dress (D-035): machined flat 2 pt buttons and focus tint; the modal frame draws
            // flush perimeter corner brackets so they never crowd sheet headers or close buttons.
            self
                .font(style.uiFont(size: 12.5))
                .tint(style.focus)
                .buttonStyle(ControlSurfaceButtonStyle(style: style))
                .toggleStyle(WorkspaceToggleStyle(style: style))
        }
    }

    /// A sheet's sub-line under its title. On the control panel it is the panels' monospace in mist, as under their
    /// headers; elsewhere the quiet sans it was.
    @ViewBuilder func surfaceSubtitle(_ style: WorkspaceStyle) -> some View {
        switch style.chrome {
        case .controlPanel: font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundStyle(style.mist)
        case .siloRegister: modifier(SiloSubtitle(style: style))
        case .severanceHousing: modifier(StandardSubtitle(style: style))
        case .pilotHUD: modifier(PilotSubtitle(style: style))
        }
    }

    /// A text button with no frame. In the Look's chrome it is the system's borderless button; on the CRT it is a
    /// quiet bin in the screen's monospace, outlined on hover.
    @ViewBuilder func quietButton(_ style: WorkspaceStyle) -> some View {
        switch style.chrome {
        case .controlPanel: buttonStyle(ControlSurfaceButtonStyle(style: style, quiet: true))
        case .siloRegister: modifier(SiloQuietButton(style: style))
        case .severanceHousing: buttonStyle(CRTSurfaceButtonStyle(style: style, quiet: true))
        case .pilotHUD: modifier(PilotQuietButton(style: style))
        }
    }

    /// The keyboard focus ring of a plain button in a panel or sheet. Uses the layout's corner language (D-036).
    @ViewBuilder func surfaceFocusRing(_ style: WorkspaceStyle, cornerRadius: CGFloat? = nil) -> some View {
        let radius = cornerRadius ?? style.ringRadius()
        switch style.chrome {
        case .controlPanel, .severanceHousing: modifier(CRTFocusRing(style: style, cornerRadius: radius))
        case .siloRegister: modifier(SiloFocusRing(style: style, cornerRadius: radius))
        case .pilotHUD: modifier(PilotFocusRing(style: style, cornerRadius: radius))
        }
    }

    /// A side panel (Projects, files, Looks) set into the housing like a second, smaller screen beside the tube.
    /// On the control panel it is one more bracketed panel (D-035).
    @ViewBuilder func chromePanel(_ style: WorkspaceStyle) -> some View {
        switch style.chrome {
        case .controlPanel:
            self.surfaceChrome(style).controlPanel(style)
        case .siloRegister:
            modifier(SiloPanelDress(style: style)).toggleStyle(WorkspaceToggleStyle(style: style))
        case .pilotHUD:
            modifier(PilotPanelDress(style: style)).toggleStyle(WorkspaceToggleStyle(style: style))
        case .severanceHousing:
            self
                .surfaceChrome(style)
                .clipShape(.rect(cornerRadius: 14, style: .continuous))
                .overlay {
                    ZStack {
                        // Recessed like the tube: a shadow inside its top edge and a faint lit rim.
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(.black.opacity(0.5), lineWidth: 8).blur(radius: 5)
                            .clipShape(.rect(cornerRadius: 14, style: .continuous))
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color(hex: SeverancePalette.ink).opacity(0.14), lineWidth: 1)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
        }
    }

    /// A one-line text field styled in the layout's corner language (D-036). A style, not a wrapper, so a caller's
    /// `focused` still reaches the field.
    @ViewBuilder func workspaceField(_ style: WorkspaceStyle) -> some View {
        switch style.chrome {
        case .controlPanel: textFieldStyle(ControlFieldStyle(style: style))
        case .siloRegister: modifier(SiloField(style: style))
        case .severanceHousing: textFieldStyle(CRTFieldStyle(style: style))
        case .pilotHUD: modifier(PilotField(style: style))
        }
    }

    /// The frame of a sheet or confirmation drawn in the window (D-036): its ground, outline and shadow.
    @ViewBuilder func modalFrame(_ style: WorkspaceStyle, severanceChrome: SeveranceModalChrome = SeveranceModalChrome()) -> some View {
        switch style.chrome {
        case .controlPanel: modifier(ControlModalFrame(style: style))
        case .severanceHousing: modifier(SeveranceModalFrame(chrome: severanceChrome))
        case .siloRegister: modifier(SiloModalFrame(style: style))
        case .pilotHUD: modifier(PilotModalFrame(style: style))
        }
    }
}

/// A sheet's title. On the control panel (D-035) it is in capitals with tracking, as the panels' headers, and VoiceOver
/// still reads it as written. Elsewhere it is the Look's or the screen's type, as before.
struct SurfaceTitle: View {
    let text: String
    let style: WorkspaceStyle
    var size: CGFloat = 17
    var icon: WorkspaceIcon?

    init(_ text: String, style: WorkspaceStyle, size: CGFloat = 17, icon: WorkspaceIcon? = nil) {
        self.text = text
        self.style = style
        self.size = size
        self.icon = icon
    }

    var body: some View {
        if let icon, style.chrome == .controlPanel {
            WorkstationTitlePlate(title: text, icon: icon, style: style, titleSize: size)
        } else if let icon, style.layout.hasCustomIcons {
            HStack(spacing: 8) {
                CapsaGlyph(icon: icon, style: style.look.icons, size: 24, layout: style.layout, framed: true)
                    .foregroundStyle(style.ink)
                title
            }
        } else {
            title
        }
    }

    @ViewBuilder private var title: some View {
        switch style.chrome {
        case .controlPanel:
            Text(verbatim: text)
                .textCase(.uppercase)
                .font(style.uiFont(size: size + 2, weight: .medium))
                .tracking(1.2)
                .accessibilityLabel(text)
                .accessibilityAddTraits(.isHeader)
        case .siloRegister: SiloSurfaceTitle(text: text, style: style, size: size)
        case .severanceHousing: StandardSurfaceTitle(text: text, style: style, size: size)
        case .pilotHUD: PilotSurfaceTitle(text: text, style: style, size: size)
        }
    }
}

/// A sheet or panel button on the CRT, drawn as one of the screen's bins: the label in the screen's monospace, an
/// outlined plate (none when quiet) that lights on hover, inverted while pressed, and the palette's focus ring.
/// A destructive button keeps the alert colour for its label and outline.
struct CRTSurfaceButtonStyle: ButtonStyle {
    let style: WorkspaceStyle
    var quiet = false

    func makeBody(configuration: Configuration) -> some View {
        CRTSurfaceButton(configuration: configuration, style: style, quiet: quiet)
    }
}

private struct CRTSurfaceButton: View {
    let configuration: ButtonStyleConfiguration
    let style: WorkspaceStyle
    let quiet: Bool
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused

    var body: some View {
        let pressed = configuration.isPressed
        let ink = configuration.role == .destructive ? style.alert : style.ink
        // Sentence case, not the bins' capitals: a text case change would also change the name VoiceOver reads.
        configuration.label
            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
            .lineLimit(1)
            .foregroundStyle(pressed ? style.accentInk : quiet && !hovered ? style.secondary : ink)
            .padding(.horizontal, quiet ? 6 : 10)
            .frame(minHeight: quiet ? 22 : 26)
            .background(pressed ? ink : .clear, in: .rect(cornerRadius: style.controlRadius))
            .overlay {
                RoundedRectangle(cornerRadius: style.controlRadius)
                    .strokeBorder(pressed || hovered ? ink : quiet ? .clear : style.border, lineWidth: 1)
            }
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: style.ringRadius()).inset(by: -3).strokeBorder(style.focus, lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.45)
            .onHover { hovered = $0 }
    }
}

private struct CRTFocusRing: ViewModifier {
    let style: WorkspaceStyle
    let cornerRadius: CGFloat
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .focusEffectDisabled()
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .inset(by: -2)
                        .strokeBorder(style.focus, lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
            }
    }
}

struct CRTFieldStyle: TextFieldStyle {
    let style: WorkspaceStyle

    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .textFieldStyle(.plain)
            .font(style.uiFont(size: 12.5))
            .foregroundStyle(style.ink)
            .padding(.horizontal, 8)
            .frame(minHeight: 26)
            .background(style.terminal, in: .rect(cornerRadius: style.controlRadius))
            .overlay {
                RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.border, lineWidth: 1).allowsHitTesting(false)
            }
    }
}

/// The rule between a surface's header, body and footer: a hairline on the control panel, the screen's double rule on
/// the CRT, and each other layout's own.
struct SurfaceRule: View {
    let style: WorkspaceStyle

    var body: some View {
        switch style.chrome {
        case .controlPanel: StandardRule(style: style)
        case .siloRegister: SiloRule(style: style)
        case .severanceHousing:
            VStack(spacing: 3) {
                Rectangle().fill(style.border).frame(height: 1)
                Rectangle().fill(style.border).frame(height: 1)
            }
            .accessibilityHidden(true)
        case .pilotHUD: PilotRule(style: style)
        }
    }
}

/// Menus the window pops up itself (the title bar's Layout menu): dark on the CRT, in the screen's monospace, and
/// each other layout's own.
@MainActor
func dressMenu(_ menu: NSMenu, for style: WorkspaceStyle) {
    switch style.chrome {
    case .controlPanel: StandardMenu.dress(menu, style: style)
    case .siloRegister: SiloMenu.dress(menu, style: style)
    case .severanceHousing:
        menu.appearance = NSAppearance(named: .darkAqua)
        menu.font = .monospacedSystemFont(ofSize: 12.5, weight: .medium)
    case .pilotHUD: PilotMenu.dress(menu, style: style)
    }
}

// MARK: - The standard dress
// What a surface looks like on the control panel or the CRT where neither draws its own. Silo and Roadster draw
// theirs in their own files (`SiloRegister.swift`, `PilotHUD.swift`).

struct StandardSubtitle: ViewModifier {
    let style: WorkspaceStyle
    func body(content: Content) -> some View { content.font(style.uiFont(size: 12)).foregroundStyle(style.secondary) }
}

/// A flat or square one-line text field following `style.controlRadius`, replacing macOS's rounded Aqua
/// `.roundedBorder` bezel on Workstation while keeping a caller's `focused` binding working.
struct StandardField: ViewModifier {
    let style: WorkspaceStyle
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(style.uiFont(size: 12.5))
            .foregroundStyle(style.ink)
            .focused($focused)
            .focusEffectDisabled()
            .padding(.horizontal, 9)
            .frame(minHeight: 28)
            .background(style.terminal, in: .rect(cornerRadius: style.controlRadius))
            .overlay {
                RoundedRectangle(cornerRadius: style.controlRadius)
                    .strokeBorder(focused ? style.focus : style.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

struct StandardSurfaceTitle: View {
    let text: String
    let style: WorkspaceStyle
    let size: CGFloat

    var body: some View {
        Text(verbatim: text)
            .font(style.uiFont(size: size, weight: .semibold))
            .accessibilityAddTraits(.isHeader)
    }
}

struct StandardRule: View {
    let style: WorkspaceStyle
    var body: some View { Rectangle().fill(style.border).frame(height: 1) }
}

@MainActor
enum StandardMenu {
    static func dress(_ menu: NSMenu, style: WorkspaceStyle) {}
}

/// A flat 2 pt text field for the Workstation control panel (D-036): recessed console well, 1 px hairline border
/// and focus-coloured outline on keyboard focus.
struct ControlFieldStyle: TextFieldStyle {
    let style: WorkspaceStyle
    @Environment(\.isFocused) private var focused

    func _body(configuration: TextField<Self._Label>) -> some View {
        let tones = style.panelTones
        let shape = RoundedRectangle(cornerRadius: style.controlRadius)
        configuration
            .textFieldStyle(.plain)
            .font(style.uiFont(size: 12.5))
            .foregroundStyle(style.ink)
            .padding(.horizontal, 9)
            .frame(minHeight: 28)
            .background {
                shape.fill(Color(hex: tones.chipFill).opacity(style.isDark ? 0.92 : 1.0))
            }
            .overlay {
                shape.strokeBorder(
                    focused ? style.focus : Color(hex: tones.chipBorder).opacity(tones.chipBorderOpacity),
                    lineWidth: focused ? 1.5 : 1
                )
                .allowsHitTesting(false)
            }
    }
}

/// Workstation sheets carry the registration corners of the underlying drawing across all Looks.
struct ControlModalFrame: ViewModifier {
    let style: WorkspaceStyle
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: style.modalRadius)
        content
            .clipShape(shape)
            .background {
                shape
                    .fill(style.drawingSurface)
                    .shadow(color: .black.opacity(style.isDark ? 0.56 : 0.22), radius: 26, y: 12)
                    .accessibilityHidden(true)
            }
            .overlay {
                DrawingFrame(style: style)
                if contrast == .increased {
                    shape.strokeBorder(style.ink, lineWidth: 1.5)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
    }
}

/// A modal's frame: the sidebar's ground behind any pane that draws none, so the terminal never shows through, the
/// layout's modal corner, an outline and a shadow on the backing plate so text stays crisp vector.
struct StandardModalFrame: ViewModifier {
    let style: WorkspaceStyle

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: style.modalRadius)
        content
            .clipShape(shape)
            .background {
                shape
                    .fill(style.sidebar)
                    .shadow(color: .black.opacity(style.isDark ? 0.5 : 0.2), radius: 28, y: 12)
                    .accessibilityHidden(true)
            }
            .overlay {
                shape
                    .strokeBorder(style.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}
