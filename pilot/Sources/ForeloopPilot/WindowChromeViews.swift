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
                LinearGradient(colors: [.white.opacity(Light.faint), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 44)
                    .overlay(alignment: .top) { Rectangle().fill(.white.opacity(Light.soft)).frame(height: 1) }
            }
            .overlay {
                ZStack {
                    LinearGradient(colors: [.clear, .black.opacity(Light.low)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 40)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                    HStack(spacing: 0) {
                        LinearGradient(colors: [.black.opacity(Light.low), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 14)
                        Spacer(minLength: 0)
                        LinearGradient(colors: [.clear, .black.opacity(Light.low)], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 14)
                    }
                    .mask(LinearGradient(colors: [.black.opacity(Light.low), .black], startPoint: .top, endPoint: .bottom))
                }
            }
            .accessibilityHidden(true)
    }
}

extension View {
    /// Puts a surface in the layout: its type, its controls, and the style every component reads.
    func surfaceChrome(_ style: WorkspaceStyle) -> some View {
        font(style.uiFont(.text))
            .tint(style.focus)
            .buttonStyle(WorkspaceButtonStyle())
            .toggleStyle(WorkspaceToggleStyle())
            .environment(\.workspaceStyle, style)
            .environment(\.siloTheme, style.siloTheme)
            .environment(\.colorScheme, style.isDark ? .dark : .light)
    }

    /// The line under a title, and any sentence that explains.
    func surfaceSubtitle(_ style: WorkspaceStyle) -> some View {
        font(style.uiFont(.text)).lineSpacing(style.scale.lineSpacing(.text)).foregroundStyle(style.secondary)
    }

    /// The keyboard's ring for something focusable that is not a button.
    func keyboardRing() -> some View { modifier(KeyboardRing()) }

    /// The frame of a dialog drawn in the window. The tube's carries its own title bar and a size key.
    @ViewBuilder func modalFrame(_ style: WorkspaceStyle, severanceChrome: SeveranceModalChrome = SeveranceModalChrome()) -> some View {
        if style.onCRT {
            modifier(SeveranceModalFrame(chrome: severanceChrome)).environment(\.workspaceStyle, style)
        } else {
            dialogFace().environment(\.workspaceStyle, style)
        }
    }
}

private struct KeyboardRing: ViewModifier {
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content.focused($focused).focusEffectDisabled().controlFocusRing(focused)
    }
}

/// Menus the window opens itself, in the layout's own light or dark and its own type.
@MainActor
func dressMenu(_ menu: NSMenu, for style: WorkspaceStyle) {
    menu.appearance = NSAppearance(named: style.isDark ? .darkAqua : .aqua)
    menu.font = style.capitalKeys ? .monospacedSystemFont(ofSize: 13, weight: .medium) : .menuFont(ofSize: 13)
}
