import Foundation

/// How a layout dresses the whole window (D-034): the title bar, the frame around the terminal and every surface it
/// opens (sheets, panels, the Looks inspector, menus and alerts). Each layout is the whole window, so one value decides
/// all of them; views ask the chrome instead of checking for a layout.
public enum WindowChrome: String, CaseIterable, Sendable {
    /// Workstation: a control panel (D-035). The Look's washed backdrop is the window; the title bar is a row of chips
    /// on it and the panels sit on it with corner brackets. Sheets keep the Look's colours.
    case controlPanel
    /// Silo: the Relic register (D-037). The phosphor screen is the window; the title bar is a row of lit plates and
    /// every surface takes the show's phosphor palette, double rules and plates.
    case siloRegister
    /// Severance: the navy housing is the window (D-034, D-060), carrying the title bar on its top edge, with the navy
    /// glass inset in it growing with the window, and every surface in the D-030 palette and the screen's face.
    case severanceHousing
    /// Roadster: the Pilot HUD (D-038). The car's black is the window; the title bar and the session are status
    /// bands, the meters are tapes beside the terminal and the Spaces are tabs on the notched rule. Every surface wears
    /// the car's red on black in every Look (D-043).
    case pilotHUD

    public init(layout: WorkspaceLayout) {
        switch layout {
        case .workstation: self = .controlPanel
        case .silo: self = .siloRegister
        case .severance: self = .severanceHousing
        case .roadster: self = .pilotHUD
        }
    }

    /// The layout's own palette, which replaces the Look's colours on every surface, or nil when it follows the Look.
    public var palette: LayoutPalette? {
        palette(siloTheme: .relicRegister)
    }

    /// The layout's own palette resolved for the active Silo theme.
    public func palette(siloTheme: SiloTheme) -> LayoutPalette? {
        switch self {
        case .severanceHousing: .severance
        case .siloRegister: .silo(for: siloTheme)
        case .pilotHUD: PilotTones.roadster.layoutPalette
        case .controlPanel: nil
        }
    }

    /// Whether the window, and so its menus, alerts and system controls, draws dark with this Look.
    public func isDark(with look: LookPreset) -> Bool {
        palette == nil ? look.isDark : true
    }

    /// How roomy the space under the title bar is, from 0 at the smallest window to 1 from about 820 points tall.
    /// In a small window the bezel and the glass margins shrink, so the terminal keeps its rows.
    public static func severanceRoomy(height: Double) -> Double {
        min(1, max(0, (height - 600) / 220))
    }

    /// The navy housing around the glass, in points, below the title bar on its top edge (D-034, D-060). In a small
    /// window the housing narrows so the terminal keeps its columns and rows.
    public static func severanceBezel(roomy: Double) -> (sides: Double, top: Double, bottom: Double) {
        let roomy = min(1, max(0, roomy))
        return (sides: 14 + 8 * roomy, top: 2 + 4 * roomy, bottom: 16 + 10 * roomy)
    }
}

/// A layout's own colours, for the roles every surface uses. Layouts with a palette wear it in every Look.
public struct LayoutPalette: Sendable, Equatable {
    /// Text and lit glyphs.
    public let ink: String
    /// Labels and quieter readings.
    public let secondary: String
    /// Outlines and rules.
    public let line: String
    /// Keyboard focus rings.
    public let focus: String
    /// The ground every surface draws on: rails, sidebars, readouts and the window itself.
    public let surface: String
    /// Raised surfaces: hover fills, tiles and the inspector.
    public let raised: String
    /// The primary colour: a lit plate.
    public let accent: String
    /// Text on the accent.
    public let accentInk: String

    public static let severance = LayoutPalette(
        ink: SeverancePalette.ink, secondary: SeverancePalette.secondary, line: SeverancePalette.line,
        focus: SeverancePalette.focus, surface: SeverancePalette.glassEdge, raised: SeverancePalette.raised,
        accent: SeverancePalette.ink, accentInk: SeverancePalette.glassEdge)

    public static let silo = SiloPaletteTokens.relicRegister.layoutPalette

    public static func silo(for theme: SiloTheme) -> LayoutPalette {
        SiloPalette.tokens(for: theme).layoutPalette
    }
}

public extension WorkspaceLayout {
    var chrome: WindowChrome { WindowChrome(layout: self) }
}
