import Foundation

/// Legacy saved Silo theme identifiers kept only so older `Look.json` files decode without losing their stored key.
/// Every case renders the one Silo palette and layout (D-058).
public enum SiloTheme: String, Codable, CaseIterable, Identifiable, Sendable {
    case relicRegister
    case pactTerminal
    case blueprint

    public var id: Self { self }

    public var name: String { "Silo" }
    public var shortName: String { "Silo" }
    public var summary: String { "Mint and sage phosphor CRT console" }
}

/// Complete colour token set for the one Silo (D-058, D-066). Mint and sage phosphor only, with a restrained
/// phosphor rose-crimson reserved for alerts. Every text pair holds at least 4.5:1 and every outline, rule and focus
/// ring holds at least 3.0:1 across all surfaces, with zero yellow, amber or orange.
public struct SiloPaletteTokens: Sendable, Equatable {
    public let ground: String
    public let glassEdge: String
    public let glassCentre: String
    public let housingTop: String
    public let housingBottom: String
    public let panel: String
    /// Deep luminous phosphor header band for terminal, Instruments and floating window title bars (D-066).
    public let bandFill: String
    public let bandInactive: String
    public let halo: String
    public let ink: String
    public let dim: String
    public let rule: String
    public let plate: String
    public let plateTop: String
    public let plateBottom: String
    public let plate2: String
    public let plate2Top: String
    public let plate2Bottom: String
    /// Shaded lit plate for secondary accents and muted bands (D-058, D-066).
    public let plateDim: String
    public let plateHover: String
    public let select: String
    public let selectFill: String
    public let wait: String
    public let focus: String
    public let alert: String
    public let selectionBackground: String
    public let selectionForeground: String
    public let barBright: String
    public let barTrack: String

    /// All non-alert hex values in this palette, checked to ensure zero unchosen yellow, amber or orange.
    public var allNonAlertHexTokens: [String] {
        [ground, glassEdge, glassCentre, housingTop, housingBottom, panel, bandFill, bandInactive, halo, ink, dim, rule,
         plate, plateTop, plateBottom, plate2, plate2Top, plate2Bottom, plateDim, plateHover, select, selectFill,
         wait, focus, selectionBackground, selectionForeground, barBright, barTrack]
    }

    public var layoutPalette: LayoutPalette {
        LayoutPalette(
            ink: ink, secondary: dim, line: rule, focus: focus,
            surface: ground, raised: selectFill, accent: plate, accentInk: ground)
    }

    /// One Silo's refined mint-and-sage phosphor palette (D-058, D-066):
    /// - Housing: near-black console green (`#0C150F` to `#060C08`)
    /// - Glass: `#02130F` edge to `#042A25` centre
    /// - Deep phosphor bands: `#0E342A` active, `#08221B` inactive (Cryo schematic / drive CRT register)
    /// - Lit lines and frames: `#2DA284`
    /// - Ink: `#A7F4DF`, sage labels: `#87A98A`
    /// - Lit mint-sage plates: `#6FC2A6` (`#529881` shaded, `#82CEB4` pale)
    /// - Restrained phosphor rose-crimson alert: `#D47276` (>= 4.6:1 on brightest glass, zero orange/amber)
    public static let oneSilo = SiloPaletteTokens(
        ground: "#041410",
        glassEdge: "#02130F",
        glassCentre: "#042A25",
        housingTop: "#0C150F",
        housingBottom: "#060C08",
        panel: "#051F1B",
        bandFill: "#0E342A",
        bandInactive: "#08221B",
        halo: "#2DA284",
        ink: "#A7F4DF",
        dim: "#87A98A",
        rule: "#2DA284",
        plate: "#6FC2A6",
        plateTop: "#7CCCB1",
        plateBottom: "#61B498",
        plate2: "#82CEB4",
        plate2Top: "#8ED8BF",
        plate2Bottom: "#74C1A7",
        plateDim: "#529881",
        plateHover: "#84D4B9",
        select: "#9DE8D2",
        selectFill: "#092822",
        wait: "#78D8CF",
        focus: "#F2FFF9",
        alert: "#D47276",
        selectionBackground: "#1B5A4B",
        selectionForeground: "#EEFFF8",
        barBright: "#7ED3B2",
        barTrack: "#103D33"
    )

    public static let relicRegister = oneSilo
    public static let pactTerminal = oneSilo
    public static let blueprint = oneSilo
}

/// Silo's colours, fixed across every Look (D-037, D-058, D-066). Every legacy `SiloTheme` resolves to the one Silo.
public enum SiloPalette {
    public static func tokens(for theme: SiloTheme = .relicRegister) -> SiloPaletteTokens {
        _ = theme
        return .oneSilo
    }

    public static let ground = SiloPaletteTokens.oneSilo.ground
    public static let glassEdge = SiloPaletteTokens.oneSilo.glassEdge
    public static let glassCentre = SiloPaletteTokens.oneSilo.glassCentre
    public static let housingTop = SiloPaletteTokens.oneSilo.housingTop
    public static let housingBottom = SiloPaletteTokens.oneSilo.housingBottom
    public static let panel = SiloPaletteTokens.oneSilo.panel
    public static let bandFill = SiloPaletteTokens.oneSilo.bandFill
    public static let bandInactive = SiloPaletteTokens.oneSilo.bandInactive
    public static let halo = SiloPaletteTokens.oneSilo.halo
    public static let ink = SiloPaletteTokens.oneSilo.ink
    public static let dim = SiloPaletteTokens.oneSilo.dim
    public static let rule = SiloPaletteTokens.oneSilo.rule
    public static let plate = SiloPaletteTokens.oneSilo.plate
    public static let plateTop = SiloPaletteTokens.oneSilo.plateTop
    public static let plateBottom = SiloPaletteTokens.oneSilo.plateBottom
    public static let plate2 = SiloPaletteTokens.oneSilo.plate2
    public static let plate2Top = SiloPaletteTokens.oneSilo.plate2Top
    public static let plate2Bottom = SiloPaletteTokens.oneSilo.plate2Bottom
    public static let plateDim = SiloPaletteTokens.oneSilo.plateDim
    public static let select = SiloPaletteTokens.oneSilo.select
    public static let selectFill = SiloPaletteTokens.oneSilo.selectFill
    public static let plateHover = SiloPaletteTokens.oneSilo.plateHover
    public static let alert = SiloPaletteTokens.oneSilo.alert
    public static let wait = SiloPaletteTokens.oneSilo.wait
    public static let focus = SiloPaletteTokens.oneSilo.focus
    public static let selectionBackground = SiloPaletteTokens.oneSilo.selectionBackground
    public static let selectionForeground = SiloPaletteTokens.oneSilo.selectionForeground

    /// Curated 16-colour phosphor ANSI palette applied on Silo when no custom Look ANSI palette is set (D-066).
    /// Eliminates stock cobalt blues, unchosen yellows and harsh neon reds from hosted CLIs (Codex, Antigravity,
    /// Claude, shell tools) while keeping clear semantic distinction for diffs, links and highlights.
    public static let terminalANSIPalette: [String] = [
        "#041410", // 0  Black (ground)
        "#D47276", // 1  Red (restrained phosphor rose-crimson)
        "#4EC99B", // 2  Green (phosphor emerald)
        "#8EC9A3", // 3  Yellow -> luminous sage-mint (zero unchosen amber/yellow)
        "#3CB89B", // 4  Blue -> Silo phosphor seafoam-teal
        "#6EB5A8", // 5  Magenta -> soft mist-teal phosphor
        "#62D6C0", // 6  Cyan -> bright aqua-mint phosphor
        "#A7F4DF", // 7  White -> Silo ink
        "#5C8A7A", // 8  Bright Black / Dim -> Silo muted sage
        "#DE8488", // 9  Bright Red -> luminous muted rose
        "#78E4BA", // 10 Bright Green -> bright phosphor emerald
        "#B4E4C5", // 11 Bright Yellow -> pale sage-mint
        "#6CDDC4", // 12 Bright Blue -> bright phosphor mint-teal
        "#92D2C7", // 13 Bright Magenta -> pale seafoam
        "#8FEEE0", // 14 Bright Cyan -> crisp phosphor cyan-mint
        "#E5FFF7", // 15 Bright White -> peak phosphor white-mint
    ]

    /// Full 256-colour Silo terminal palette (`0..255`): uses `terminalANSIPalette` for `0..15`, remaps blue-dominant
    /// cells of the 6x6x6 xterm cube (`16..231`) into Silo's emerald-mint phosphor gamut, and tints the 24-step
    /// greyscale ramp (`232..255`) onto Silo's cool dark-emerald-to-mint axis so 256-colour TUIs stay cohesive.
    public static let terminal256Palette: [String] = {
        var colors = terminalANSIPalette
        colors.reserveCapacity(256)
        let levels = [0, 95, 135, 175, 215, 255]
        for rIdx in 0..<6 {
            for gIdx in 0..<6 {
                for bIdx in 0..<6 {
                    var r = levels[rIdx]
                    var g = levels[gIdx]
                    var b = levels[bIdx]
                    if b > g && b >= r {
                        // Blue/indigo/slate-blue slice -> Silo phosphor emerald-teal gamut (G >= B > R).
                        let luma = 0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)
                        let peak = Double(b)
                        let newG = min(255, Int((max(luma * 1.12, peak * 0.84)).rounded()))
                        let newB = min(255, Int((Double(newG) * 0.85).rounded()))
                        let newR = min(newG, Int((Double(newG) * 0.44 + Double(r) * 0.16).rounded()))
                        r = newR
                        g = newG
                        b = newB
                    } else if r == g && g == b && r > 0 {
                        // Neutral cube tones gently align with Silo's emerald glass.
                        let v = Double(r)
                        r = max(0, Int((v * 0.76).rounded()))
                        g = min(255, Int((v * 1.04 + 8).rounded()))
                        b = min(255, Int((v * 0.94 + 4).rounded()))
                    } else if r > b + 60 && g > b + 40 {
                        // Loud amber/yellow cube cells soften into luminous sage-mint.
                        let luma = 0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)
                        r = min(255, Int((luma * 0.74).rounded()))
                        g = min(255, Int((luma * 1.06).rounded()))
                        b = min(255, Int((luma * 0.88).rounded()))
                    }
                    colors.append(String(format: "#%02X%02X%02X", r, g, b))
                }
            }
        }
        // Codex quantizes its two steel prompt surfaces to slot 24. Keep Silo's mint ink readable on it.
        colors[24] = ControlPanelTones.mix(ground, over: colors[24], opacity: 0.06) ?? colors[24]
        // 24-step greyscale ramp (232..255) tinted onto Silo's dark-emerald-to-mint neutral axis.
        for step in 0..<24 {
            let v = Double(8 + step * 10)
            let r = max(4, min(255, Int((v * 0.72).rounded())))
            let g = min(255, Int((v * 1.04 + 10).rounded()))
            let b = min(255, Int((v * 0.94 + 6).rounded()))
            colors.append(String(format: "#%02X%02X%02X", r, g, b))
        }
        return colors
    }()

    /// Maps blue-dominant sRGB pixels (such as 24-bit true-colour Codex prompt boxes cached from Severance's
    /// `#044A6C` glass via OSC 11, or hardcoded cobalt CLI accents) smoothly into Silo's emerald-mint phosphor gamut.
    /// Every Silo mint, emerald, sage, muted rose and neutral grey/white pixel passes through as an exact identity
    /// (D-066).
    public static func harmonizePhosphorRGB(r: Double, g: Double, b: Double) -> (r: Double, g: Double, b: Double) {
        let blueOverGreen = b - (g - 0.015)
        let blueOverRed = b - (r + 0.025)
        let bleed = min(blueOverGreen, blueOverRed)
        guard bleed > 0.005 else { return (r, g, b) }

        func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
            let t = max(0, min(1, (x - edge0) / (edge1 - edge0)))
            return t * t * (3 - 2 * t)
        }

        let weight = smoothstep(0.005, 0.065, bleed)
        let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let floor = min(r, min(g, b))

        // Bright saturated blue glyphs keep high legibility on Silo's dark glass; mid/dark steel-blue boxes
        // settle into recessed emerald glass so light mint text stays crisp on top.
        let brightMix = smoothstep(0.50, 0.80, b)
        let energy = max(luma, b * (0.56 + 0.10 * brightMix))
        let targetLuma = energy * (0.68 + 0.38 * brightMix)

        let axisR = 0.36, axisG = 1.05, axisB = 0.88
        let axisLuma = 0.2126 * axisR + 0.7152 * axisG + 0.0722 * axisB
        let k = targetLuma / axisLuma

        let whiteKeep = floor * (0.18 + 0.42 * brightMix)
        let tr = min(1, max(0, axisR * k + whiteKeep * (1 - axisR / 1.05)))
        let tg = min(1, max(0, axisG * k + whiteKeep * 0.12))
        let tb = min(1, max(0, axisB * k + whiteKeep * 0.12))

        return (
            r: r + (tr - r) * weight,
            g: g + (tg - g) * weight,
            b: b + (tb - b) * weight
        )
    }

    /// The terminal's theme while Silo shows it. Default text, cursor and selection turn to Silo's phosphor, and the
    /// background turns clear so the CRT glass sits behind the text. Any explicit custom ANSI palette on the Look stays
    /// intact; otherwise Silo applies `terminal256Palette` at render time.
    public static func terminalLook(from look: WorkspaceLook, theme: SiloTheme? = nil) -> WorkspaceLook {
        let active = tokens(for: theme ?? look.resolvedSiloTheme)
        var screen = look
        screen.foreground = active.ink
        screen.background = active.ground
        screen.cursorColor = active.ink
        screen.selectionBackground = active.selectionBackground
        screen.selectionForeground = active.selectionForeground
        screen.opacity = 0
        screen.blur = 0
        return screen
    }
}
