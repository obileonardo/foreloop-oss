import Foundation

/// The colours every surface shares beyond its palette, each one solid and drawn from the ground it sits on: blue
/// greys on Severance's navy, sage on Silo's glass, neutral greys on Roadster's black. Quieter text is a darker
/// colour here, never ink at part opacity, so its contrast is known before it reaches the screen.
public struct SurfaceTones: Sendable, Equatable {
    /// Hints, units, shortcuts and times: the third step under ink and secondary.
    public let tertiary: String
    /// The label of a control that can't be used now. Still readable; the control also loses its plate.
    public let disabled: String
    /// The rule that frames a surface: a header's lower edge, a dialog's outline, a panel's outline.
    public let frameRule: String
    /// The rule that separates things of one kind: list rows, fields, table lines.
    public let quietRule: String
    /// A plate one step above the ground: a control at rest, a card.
    public let plate: String
    /// The same plate under the pointer.
    public let plateHover: String
    /// A selected row or tile: the layout's selected colour, let down until ink and secondary both read on it.
    public let selectTint: String
    /// The top edge that catches the layout's light, and the bottom edge that turns from it.
    public let litEdge: String
    public let shadeEdge: String
    /// What a shadow is made of: the ground's own colour, darker.
    public let shadow: String
    /// The brightest ground text stands on, for contrast checks.
    public let brightestGround: String

    public static func tones(for layout: WorkspaceLayout, preset: LookPreset = .midnightGlass) -> SurfaceTones {
        switch layout {
        case .severance: severance
        case .silo: silo
        case .roadster: roadster
        case .workstation:
            switch preset {
            case .midnightGlass: midnight
            case .paperStudio: paper
            case .monoGrid: mono
            }
        }
    }

    /// Light comes from the centre of the tube, so plates glow from within and edges fall to navy.
    public static let severance = SurfaceTones(
        tertiary: "#79C4D6", disabled: "#3E9AB0", frameRule: "#5AA2B6", quietRule: "#1C5570",
        plate: "#06263F", plateHover: "#08304B", selectTint: "#10496A", litEdge: "#7CC3D4", shadeEdge: "#00101F",
        shadow: "#000A16", brightestGround: "#044A6C")
    /// Light comes from the phosphor itself: lit cells on dark glass, with the tube's darkness around them.
    public static let silo = SurfaceTones(
        tertiary: "#7BA27F", disabled: "#608664", frameRule: "#2DA284", quietRule: "#154A3D",
        plate: "#08221B", plateHover: "#0B2B22", selectTint: "#103C32", litEdge: "#8ED8BF", shadeEdge: "#02130F",
        shadow: "#010A08", brightestGround: "#092822")
    /// Light comes from the top edge of the cluster: machined plates with a fine lit shoulder.
    public static let roadster = SurfaceTones(
        tertiary: "#8D8D8D", disabled: "#7C7C7C", frameRule: "#777777", quietRule: "#333333",
        plate: "#161616", plateHover: "#1E1E1E", selectTint: "#2E2E2E", litEdge: "#5A5A5A", shadeEdge: "#000000",
        shadow: "#000000", brightestGround: "#141414")
    /// Light sits in the desk's glass: flat keys with an even lit edge.
    public static let midnight = SurfaceTones(
        tertiary: "#8B94A8", disabled: "#7B859C", frameRule: "#5B82E8", quietRule: "#273041",
        plate: "#1A2130", plateHover: "#242D40", selectTint: "#1E2C54", litEdge: "#46566E", shadeEdge: "#07080D",
        shadow: "#04060C", brightestGround: "#1A1C23")
    public static let paper = SurfaceTones(
        tertiary: "#5F6674", disabled: "#697080", frameRule: "#5276C7", quietRule: "#D2D7E2",
        plate: "#FFFFFF", plateHover: "#F0F3FA", selectTint: "#E1E9F8", litEdge: "#FFFFFF", shadeEdge: "#BCC4D4",
        shadow: "#2B3A5C", brightestGround: "#EFEFF2")
    public static let mono = SurfaceTones(
        tertiary: "#8E9199", disabled: "#7C808B", frameRule: "#8E9096", quietRule: "#2C2D31",
        plate: "#17171A", plateHover: "#232328", selectTint: "#2A2B30", litEdge: "#4A4B52", shadeEdge: "#000000",
        shadow: "#000000", brightestGround: "#121214")
}
