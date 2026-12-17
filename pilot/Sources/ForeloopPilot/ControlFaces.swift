import ForeloopCore
import SwiftUI

/// What a button is for. Each layout draws its own face for each role.
enum ControlRole: String, CaseIterable {
    /// The one action a surface exists for.
    case primary
    case secondary
    /// Beside a stronger button, or repeated down a list.
    case quiet
    /// Something that can't be undone. Its words and its outline say so; the warning sign stays for warnings.
    case destructive
}

/// One of the three heights a control comes in. Controls side by side share one.
enum ControlSize: String, CaseIterable {
    case small, regular, large

    var height: CGFloat {
        switch self {
        case .small: Height.small
        case .regular: Height.control
        case .large: Height.large
        }
    }

    var type: DesignScale.TypeStep {
        switch self {
        case .small: .label
        case .regular, .large: .text
        }
    }

    var inset: CGFloat {
        switch self {
        case .small: Gap.close
        case .regular: Gap.inside
        case .large: Gap.inside + Gap.tight
        }
    }
}

/// What a control is showing now. The component sheet sets one by hand; the app reads it from the pointer, the
/// keyboard and the control's own value.
struct ControlState: Equatable {
    var enabled = true
    var hovered = false
    var pressed = false
    var focused = false
    var selected = false
}

/// The outline of a control in the layout's own geometry: square keys on the drafting sheet and the register, a bowed
/// box on the tube, a plate with one cut corner in the cockpit.
struct ControlOutline: InsettableShape {
    let chrome: WindowChrome
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: inset, dy: inset)
        switch chrome {
        case .controlPanel: return RoundedRectangle(cornerRadius: max(0, 3 - inset)).path(in: rect)
        case .siloRegister: return Rectangle().path(in: rect)
        case .severanceHousing: return RoundedRectangle(cornerRadius: max(0, 2 - inset)).path(in: rect)
        case .pilotHUD: return PilotPlate(cut: max(2, 7 - inset)).path(in: rect)
        }
    }

    func inset(by amount: CGFloat) -> ControlOutline {
        var shape = self
        shape.inset += amount
        return shape
    }
}

extension WorkspaceStyle {
    var controlOutline: ControlOutline { ControlOutline(chrome: chrome) }

    /// The one colour that says selected in this layout: the Look's own accent on the drafting sheet, lit phosphor
    /// on the two screens, a raised plate in the cockpit, where a red edge marks the place (D-074).
    var selectFill: Color {
        switch chrome {
        case .controlPanel: accent
        case .siloRegister: Color(hex: SiloPalette.tokens(for: siloTheme).plate)
        case .severanceHousing: Color(hex: SeverancePalette.ink)
        case .pilotHUD: Color(hex: "#313131")
        }
    }

    var selectInk: Color {
        switch chrome {
        case .controlPanel: accentInk
        case .siloRegister: Color(hex: SiloPalette.tokens(for: siloTheme).ground)
        case .severanceHousing: Color(hex: SeverancePalette.dialog)
        case .pilotHUD: ink
        }
    }

    /// The mark beside a selected row and under a selected tab.
    var selectMark: Color {
        if chrome == .pilotHUD { return signal }
        if chrome == .controlPanel, isDark, look.preset == .midnightGlass { return focus }
        return selectFill
    }

    /// The fill of the one primary button.
    var primaryFill: Color {
        switch chrome {
        case .severanceHousing: Color(hex: SeverancePalette.dialogBar)
        case .siloRegister: Color(hex: SiloPalette.tokens(for: siloTheme).plate)
        default: accent
        }
    }

    var primaryInk: Color {
        switch chrome {
        case .severanceHousing: Color(hex: SeverancePalette.dialog)
        case .siloRegister: Color(hex: SiloPalette.tokens(for: siloTheme).ground)
        default: accentInk
        }
    }

    /// Text on a filled alert.
    var alertInk: Color { isDark ? Color(hex: chrome == .pilotHUD ? "#0A0A0A" : "#12060A") : .white }

    /// A control's label and icon.
    func controlInk(_ role: ControlRole, _ state: ControlState) -> Color {
        guard state.enabled else { return disabledInk }
        if state.selected { return selectInk }
        switch role {
        case .primary: return state.pressed && onCRT ? primaryFill : primaryInk
        // On the two screens a key under the finger lights.
        case .secondary: return state.pressed && capitalKeys ? selectInk : ink
        case .quiet: return state.pressed && capitalKeys ? selectInk : state.hovered || state.pressed ? ink : secondary
        case .destructive: return state.pressed ? alertInk : alert
        }
    }

    /// A control's label in the layout's face. Capitals stand as tall at 11 pt as small letters do at 13.
    func controlFont(_ size: ControlSize) -> Font {
        switch chrome {
        case .controlPanel: uiFont(size.type, weight: .medium)
        case .siloRegister: SiloType.mono(size == .large ? .text : .label, .semibold)
        case .severanceHousing: SeveranceFace.font(size == .large ? .text : .label)
        case .pilotHUD: PilotType.tab(size.type, weight: .medium)
        }
    }

    /// The same, for a label that may hold key signs. 3270 draws Option as a solid block and has no Control sign, so the
    /// tube writes a shortcut in the mono it uses for values.
    func controlFont(_ size: ControlSize, for label: String) -> Font {
        onCRT && label.contains(where: { "\u{2303}\u{2325}\u{21E7}\u{2318}".contains($0) }) ? monoFont(size.type) : controlFont(size)
    }

    /// The two screens label their keys in capitals, as their shows do.
    var capitalKeys: Bool { onCRT || chrome == .siloRegister }
}

/// The plate behind a control.
struct ControlFace: View {
    let role: ControlRole
    let state: ControlState
    /// In a joined row of cells the row draws the outline and rounds its own ends, and a cell is square.
    var joined = false
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        Group {
            switch style.chrome {
            case .controlPanel: WorkstationFace(role: role, state: state, joined: joined, style: style)
            case .siloRegister: SiloFace(role: role, state: state, joined: joined, style: style)
            case .severanceHousing: SeveranceFaceplate(role: role, state: state, joined: joined, style: style)
            case .pilotHUD: RoadsterFace(role: role, state: state, joined: joined, style: style)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A key on the drafting desk's glass: an even slate plate with a thin lit outline and a soft glow inside its edge,
/// after the key row he picked (`ws-spacebar-expanse-bevelled-key-row`). Pressed or selected, the whole plate lights.
private struct WorkstationFace: View {
    var surface = SurfaceLight()
    let role: ControlRole
    let state: ControlState
    let joined: Bool
    let style: WorkspaceStyle

    var body: some View {
        let shape = joined ? AnyInsettableShape(Rectangle()) : AnyInsettableShape(style.controlOutline)
        if state.enabled, let base {
            shape.fill(base)
                .overlay {
                    if surface.applies(to: style) {
                        shape.fill(surface.face(style, raised: state.selected || state.hovered))
                    } else {
                        shape.inset(by: LineWeight.rule).strokeBorder(.white.opacity(style.isDark ? Light.soft : 0), lineWidth: LineWeight.heavy)
                            .blur(radius: LineWeight.strong)
                    }
                }
                .overlay { if let light { shape.fill(light) } }
                .clipShape(shape)
                .overlay {
                    if !joined {
                        shape.strokeBorder(edge, lineWidth: LineWeight.rule)
                        if surface.applies(to: style) {
                            shape.strokeBorder(surface.edge(style, active: state.selected || state.hovered), lineWidth: LineWeight.rule)
                        }
                    }
                }
        } else if !state.enabled, role != .quiet, !joined {
            shape.strokeBorder(style.quietRule, lineWidth: LineWeight.rule)
        }
    }

    private var base: Color? {
        if state.selected { return style.selectFill }
        switch role {
        case .primary: return style.primaryFill
        case .secondary: return state.pressed ? style.selectTint : state.hovered ? style.plateHover : style.plate
        case .quiet: return state.pressed ? style.selectTint : state.hovered ? style.plateHover : nil
        case .destructive: return state.pressed ? style.alert : style.plate
        }
    }

    /// What the pointer adds to a filled key.
    private var light: Color? {
        switch role {
        case .primary where state.pressed: style.shade.opacity(Light.low)
        case .primary where state.hovered: .white.opacity(style.isDark ? Light.soft : Light.low)
        case .destructive where state.hovered && !state.pressed: style.alert.opacity(Light.soft)
        default: nil
        }
    }

    private var edge: Color {
        if state.selected { return style.selectFill }
        switch role {
        case .primary: return .white.opacity(state.hovered ? Light.half : Light.low)
        case .secondary: return state.hovered || state.pressed ? style.secondary : style.frameRule
        case .quiet: return state.pressed ? style.frameRule : .clear
        case .destructive: return style.alert
        }
    }
}

/// A cell of the register: a ruled box on dark glass that fills with phosphor when it is lit. The primary key carries
/// the register's double rule.
private struct SiloFace: View {
    let role: ControlRole
    let state: ControlState
    let joined: Bool
    let style: WorkspaceStyle

    var body: some View {
        let colors = SiloColors(style.siloTheme)
        if !state.enabled {
            if role != .quiet, !joined { Rectangle().strokeBorder(style.quietRule, style: StrokeStyle(lineWidth: LineWeight.rule, dash: [3, 2])) }
        } else if state.selected || (state.pressed && (role == .secondary || role == .quiet)) {
            SiloPlateFill(level: .bright, theme: style.siloTheme)
        } else {
            switch role {
            case .primary:
                SiloPlateFill(level: state.pressed ? .dim : state.hovered ? .pale : .bright, theme: style.siloTheme)
                    .padding(LineWeight.heavy)
                    .overlay { Rectangle().strokeBorder(colors.rule, lineWidth: LineWeight.rule) }
            case .secondary:
                Rectangle().fill(state.hovered ? style.plateHover : style.plate)
                    .overlay {
                        if !joined { Rectangle().strokeBorder(state.hovered ? colors.ink : colors.rule, lineWidth: LineWeight.rule) }
                    }
            case .quiet:
                if state.hovered { Rectangle().fill(style.plateHover) }
            case .destructive:
                Rectangle().fill(state.pressed ? style.alert : style.plate)
                    .overlay { if state.hovered, !state.pressed { Rectangle().fill(style.alert.opacity(Light.soft)) } }
                    .overlay { Rectangle().strokeBorder(style.alert, lineWidth: LineWeight.rule) }
            }
        }
    }
}

/// A bin on the tube: a thin lit outline over the glass. Lit bins bloom, because the light comes from the screen.
private struct SeveranceFaceplate: View {
    let role: ControlRole
    let state: ControlState
    let joined: Bool
    let style: WorkspaceStyle

    var body: some View {
        let shape = joined ? AnyInsettableShape(Rectangle()) : AnyInsettableShape(style.controlOutline)
        let halo = Color(hex: SeverancePalette.halo)
        if !state.enabled {
            if role != .quiet, !joined { shape.strokeBorder(style.quietRule, lineWidth: LineWeight.rule) }
        } else if state.selected {
            shape.fill(style.selectFill)
                .shadow(color: halo.opacity(joined ? 0 : Light.strong), radius: 5)
        } else {
            switch role {
            case .primary:
                shape.fill(state.pressed ? Color(hex: SeverancePalette.dialog) : style.primaryFill)
                    // One step brighter under the pointer.
                    .overlay { if state.hovered, !state.pressed { shape.fill(.white.opacity(Light.low)) } }
                    .overlay { shape.strokeBorder(style.primaryFill, lineWidth: LineWeight.rule) }
                    .shadow(color: halo.opacity(state.hovered ? Light.full : Light.mid), radius: state.hovered ? 6 : 3)
            case .secondary:
                shape.fill(state.pressed ? style.ink : state.hovered ? style.plateHover : style.plate)
                    .overlay { if !joined { shape.strokeBorder(state.hovered ? style.ink : style.frameRule, lineWidth: LineWeight.rule) } }
                    .shadow(color: halo.opacity(state.hovered && !joined ? Light.mid : 0), radius: 4)
            case .quiet:
                if state.pressed { shape.fill(style.ink) } else if state.hovered { shape.fill(style.plateHover) }
            case .destructive:
                shape.fill(state.pressed ? style.alert : style.plate)
                    .overlay { if state.hovered, !state.pressed { shape.fill(style.alert.opacity(Light.soft)) } }
                    .overlay { shape.strokeBorder(style.alert, lineWidth: LineWeight.rule) }
            }
        }
    }
}

/// A machined plate with one cut corner, lit along its top shoulder. A red edge marks the selected one.
private struct RoadsterFace: View {
    var surface = SurfaceLight()
    let role: ControlRole
    let state: ControlState
    let joined: Bool
    let style: WorkspaceStyle

    var body: some View {
        let shape = joined ? AnyShape(Rectangle()) : AnyShape(style.controlOutline)
        if !state.enabled {
            if role != .quiet, !joined { style.controlOutline.strokeBorder(style.quietRule, lineWidth: LineWeight.rule) }
        } else if let base {
            shape.fill(LinearGradient(colors: base, startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .top) {
                    if !joined, surface.applies(to: style) {
                        style.controlOutline.inset(by: LineWeight.rule)
                            .strokeBorder(surface.edge(style, active: state.selected || state.hovered), lineWidth: LineWeight.rule)
                    } else if !joined, role != .primary || state.selected {
                        Rectangle().fill(style.litEdge).frame(height: LineWeight.rule).padding(.horizontal, LineWeight.rule).padding(.top, LineWeight.rule)
                    }
                }
                .overlay(alignment: .bottom) {
                    if state.selected {
                        Rectangle().fill(style.selectMark).frame(height: LineWeight.strong).padding(.trailing, joined ? 0 : 7)
                    }
                }
                .overlay { if !joined { style.controlOutline.strokeBorder(edge, lineWidth: LineWeight.rule) } }
                .clipShape(shape)
        }
    }

    private var base: [Color]? {
        if state.selected { return [Color(hex: "#3A3A3A"), Color(hex: "#2A2A2A")] }
        switch role {
        case .primary:
            return state.pressed ? [Color(hex: "#B8B8B8"), Color(hex: "#C6C6C6")]
                : state.hovered ? [.white, .white] : [Color(hex: "#F6F6F6"), Color(hex: "#DCDCDC")]
        case .secondary:
            return state.pressed ? [Color(hex: "#101010"), Color(hex: "#1C1C1C")]
                : state.hovered ? [Color(hex: "#303030"), Color(hex: "#222222")] : [Color(hex: "#1F1F1F"), Color(hex: "#141414")]
        case .quiet: return state.pressed ? [Color(hex: "#101010"), Color(hex: "#1C1C1C")] : state.hovered ? [style.plateHover, style.plateHover] : nil
        case .destructive:
            return state.pressed ? [style.alert, style.alert]
                : state.hovered ? [Color(hex: "#3A1C1B"), Color(hex: "#2A1413")] : [Color(hex: "#1F1F1F"), Color(hex: "#141414")]
        }
    }

    private var edge: Color {
        if role == .primary { return .clear }
        if role == .destructive { return style.alert }
        return state.hovered || state.selected ? style.secondary : style.frameRule
    }
}

/// The keyboard's ring: one recipe in every layout, in the control's own outline, clear of its edge.
struct ControlFocusRing: ViewModifier {
    let shown: Bool
    @Environment(\.workspaceStyle) private var style

    func body(content: Content) -> some View {
        content.overlay {
            if shown {
                style.controlOutline.inset(by: -3)
                    .strokeBorder(style.focus, lineWidth: LineWeight.strong)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

extension View {
    func controlFocusRing(_ shown: Bool) -> some View { modifier(ControlFocusRing(shown: shown)) }
}

private struct ControlPreviewKey: EnvironmentKey {
    static let defaultValue: ControlState? = nil
}

extension EnvironmentValues {
    /// The component sheet's fixed state. Nil everywhere else.
    var controlPreview: ControlState? {
        get { self[ControlPreviewKey.self] }
        set { self[ControlPreviewKey.self] = newValue }
    }
}
