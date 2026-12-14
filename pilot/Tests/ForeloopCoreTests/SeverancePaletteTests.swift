import ForeloopCore
import Testing

/// The Severance screen's colours are fixed (D-030), so their legibility is checked here rather than per Look.
/// Every pair is measured against both ends of the glass: the dark edge and the bright centre.
@Test func severancePaletteMeetsContrastOnTheWholeGlass() throws {
    let glass = [SeverancePalette.glassEdge, SeverancePalette.glassCentre]
    for background in glass {
        let ratio = { (hex: String) in
            ContrastChecker.contrastRatio(foregroundHex: hex, backgroundHex: background) ?? 0
        }
        #expect(ratio(SeverancePalette.ink) >= 4.5, "ink on \(background)")
        #expect(ratio(SeverancePalette.secondary) >= 4.5, "secondary text on \(background)")
        #expect(ratio(SeverancePalette.terminalANSIRed) >= 4.5, "default ANSI removal text on the glass")
        #expect(ratio(SeverancePalette.line) >= 3, "outlines on \(background)")
        #expect(ratio(SeverancePalette.focus) >= 3, "focus ring on \(background)")
    }
    // The selected bin inverts: glass-coloured text on an ink plate.
    #expect((ContrastChecker.contrastRatio(foregroundHex: SeverancePalette.glassEdge,
                                           backgroundHex: SeverancePalette.ink) ?? 0) >= 4.5)
    #expect((ContrastChecker.contrastRatio(foregroundHex: SeverancePalette.selectionForeground,
                                           backgroundHex: SeverancePalette.selectionBackground) ?? 0) >= 4.5)
}

/// Hover fills, tiles and the inspector are raised surfaces on the glass, so every pair is measured on them too,
/// including resting labels (the ink at 82%).
@Test func severancePaletteMeetsContrastOnRaisedSurfaces() throws {
    let background = SeverancePalette.raised
    let ratio = { (hex: String) in
        ContrastChecker.contrastRatio(foregroundHex: hex, backgroundHex: background) ?? 0
    }
    #expect(ratio(SeverancePalette.ink) >= 4.5, "ink on \(background)")
    #expect(ratio(SeverancePalette.secondary) >= 4.5, "secondary text on \(background)")
    #expect(ratio(SeverancePalette.line) >= 3, "outlines on \(background)")
    #expect(ratio(SeverancePalette.focus) >= 3, "focus ring on \(background)")
    #expect(ratio(try blend(SeverancePalette.ink, 0.82, over: background)) >= 4.5, "resting label")
}

/// A colour at an opacity over a background, as the screen composites it.
private func blend(_ foreground: String, _ alpha: Double, over background: String) throws -> String {
    let f = try #require(ContrastChecker.rgbComponents(from: foreground))
    let b = try #require(ContrastChecker.rgbComponents(from: background))
    let mix = { (f: Double, b: Double) in Int(((f * alpha + b * (1 - alpha)) * 255).rounded()) }
    return String(format: "#%02X%02X%02X", mix(f.r, b.r), mix(f.g, b.g), mix(f.b, b.b))
}

@Test func severanceTerminalLookKeepsTypeAndPaletteButTakesTheScreenColours() {
    var look = WorkspaceLook(.paperStudio)
    look.font = "SF Mono"
    look.fontSize = 15
    look.ansiPalette = Array(repeating: "#123456", count: 16)
    let screen = SeverancePalette.terminalLook(from: look)
    #expect(screen.foreground == SeverancePalette.ink)
    #expect(screen.cursorColor == SeverancePalette.ink)
    #expect(screen.background == SeverancePalette.glassCentre, "minimum contrast accounts for the bright centre behind the terminal")
    #expect(screen.selectionBackground == SeverancePalette.selectionBackground)
    #expect(screen.opacity == 0, "the glass shows through behind the text")
    #expect(screen.font == "SF Mono" && screen.fontSize == 15)
    #expect(screen.ansiPalette == look.ansiPalette, "programs keep their own colours")
    #expect(screen.preset == .paperStudio, "the saved Look is untouched; only the terminal's theme changes")
}

/// The CONFIRM LIST? dialog and the bins (#94): text on the dialog's ground, the dark capitals on its keys and on the
/// bins' lit fill, and the lit bar against the ground.
@Test func severanceDialogAndBinsMeetContrast() {
    let ratio = { (foreground: String, background: String) in
        ContrastChecker.contrastRatio(foregroundHex: foreground, backgroundHex: background) ?? 0
    }
    #expect(ratio(SeverancePalette.ink, SeverancePalette.dialog) >= 4.5, "dialog text")
    #expect(ratio(SeverancePalette.secondary, SeverancePalette.dialog) >= 4.5, "dialog secondary text")
    #expect(ratio(SeverancePalette.dialog, SeverancePalette.dialogBar) >= 4.5, "a key's capitals")
    #expect(ratio(SeverancePalette.dialog, SeverancePalette.focus) >= 4.5, "the default key's capitals")
    #expect(ratio(SeverancePalette.glassEdge, SeverancePalette.bloom) >= 4.5, "a bin's reading over its fill")
    #expect(ratio(SeverancePalette.dialogBar, SeverancePalette.dialog) >= 3, "the lit bar and keys on the ground")
}

/// The Housing frame (#96) puts the title bar back on the navy housing, so its labels are measured on the housing's
/// lit top, body and shaded bottom, including the resting labels (the ink at 82%).
@Test func severancePaletteMeetsContrastOnTheHousing() throws {
    let housing = [SeverancePalette.housingTop, SeverancePalette.housing, SeverancePalette.housingBottom]
    for background in housing {
        let ratio = { (hex: String) in
            ContrastChecker.contrastRatio(foregroundHex: hex, backgroundHex: background) ?? 0
        }
        #expect(ratio(SeverancePalette.ink) >= 4.5, "ink on \(background)")
        #expect(ratio(SeverancePalette.secondary) >= 4.5, "secondary text on \(background)")
        #expect(ratio(SeverancePalette.terminalANSIRed) >= 4.5, "default ANSI removal text on the glass")
        #expect(ratio(SeverancePalette.line) >= 3, "outlines on \(background)")
        #expect(ratio(SeverancePalette.focus) >= 3, "focus ring on \(background)")
        #expect(ratio(try blend(SeverancePalette.ink, 0.82, over: background)) >= 4.5, "resting title bar label")
    }
}

@Test func severanceGlassStrengthHonorsDisplayAccommodations() {
    for setting in [0, 40, 100] {
        #expect(SeverancePalette.glowStrength(percent: setting, increasedContrast: false, reduceTransparency: false) == Double(setting) / 100)
        #expect(SeverancePalette.glowStrength(percent: setting, increasedContrast: true, reduceTransparency: false) == 0)
        #expect(SeverancePalette.glowStrength(percent: setting, increasedContrast: false, reduceTransparency: true) == 0)
    }
}
