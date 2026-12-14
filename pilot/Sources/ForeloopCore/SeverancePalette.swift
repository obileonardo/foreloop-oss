import Foundation

/// The Severance screen's colours, the same in every Look (D-030). Ink, glass and bezel were measured from the show's
/// MDR frames on the theme board (#94); the supporting tones are the ink stepped down to the contrast each role needs
/// against the brightest glass, at the centre of the screen.
public enum SeverancePalette {
    /// Pale cyan phosphor: text, selected bins and meter fills (the bin-opening frame).
    public static let ink = "#ABEFF2"
    /// Labels and quieter readings: at least 4.5:1 on the brightest glass.
    public static let secondary = "#7CC3D4"
    /// Rules, frames and bin outlines: at least 3:1 on the brightest glass.
    public static let line = "#5AA2B6"
    /// Keyboard focus rings: brighter than the ink, so focus is never confused with selection.
    public static let focus = "#E6FBFF"
    /// The glow around lit phosphor on the screen's frames and rules.
    public static let halo = "#0B97BA"
    /// Sheets and confirmations: the show's CONFIRM LIST? panel, near-black navy, and its long lit bar (#94).
    public static let dialog = "#011017"
    public static let dialogBar = "#62C8C8"
    /// The terminal text's bloom: the bin-opening frame's lit fill, bright enough to read as glow around a thin stroke.
    public static let bloom = "#5FDFE8"
    /// The glass, darkest at its edges and glowing toward the centre. The centre is the MDR work screen behind the
    /// number grid; the logo screen's brighter centre would leave the ink too faint for a terminal.
    public static let glassEdge = "#001935"
    public static let glassCentre = "#044A6C"
    /// The blue ceiling-light reflections sampled from the MDR monitor, visible in the dark glass only.
    public static let reflection = "#3F8AB3"
    /// Foregrounds drawn by the renderer, including indexed and true-colour text on explicit panels.
    public static let terminalMinimumContrast = 5.5
    /// Ghostty's stock ANSI red (#CC6666), tinted 40% toward white to remain red on the brightest glass.
    public static let terminalANSIRed = "#E0A3A3"
    /// Raised surfaces on the glass: hover fills, tiles and the inspector.
    public static let raised = "#00203C"
    /// The navy housing (D-034, D-060) as the whole window: lit from above, its top edge carries the title bar.
    public static let housing = "#001B33"
    public static let housingTop = "#00203C"
    public static let housingBottom = "#00172C"
    /// Terminal selection: light text on a mid teal.
    public static let selectionBackground = "#1F6680"
    public static let selectionForeground = "#E6FBFF"

    public static func glowStrength(percent: Int, increasedContrast: Bool, reduceTransparency: Bool) -> Double {
        guard !increasedContrast, !reduceTransparency else { return 0 }
        return Double(min(100, max(0, percent))) / 100
    }

    /// The terminal's theme while the Severance screen shows it. Type settings and the ANSI palette stay the Look's,
    /// so programs keep their own colours; the default text and cursor turn to the ink, and the background turns
    /// clear so the glass glows behind the text.
    public static func terminalLook(from look: WorkspaceLook) -> WorkspaceLook {
        var screen = look
        screen.foreground = ink
        // Ghostty uses this colour for contrast decisions and OSC 11 even with a clear surface.
        // Use the brightest part of the real underlay so a dim ANSI foreground survives across the tube.
        screen.background = glassCentre
        screen.cursorColor = ink
        screen.selectionBackground = selectionBackground
        screen.selectionForeground = selectionForeground
        screen.opacity = 0
        screen.blur = 0
        return screen
    }
}
