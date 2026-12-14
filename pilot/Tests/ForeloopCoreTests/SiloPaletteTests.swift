import ForeloopCore
import Foundation
import Testing

/// One Silo's colours are fixed in every Look (D-037, D-058): text >= 4.5:1 and outlines/boundaries/focus >= 3.0:1 on
/// every surface, and every retired SiloTheme case resolves to the exact same token set.
@Test func siloPaletteMeetsContrastOnEverySurface() {
    for theme in SiloTheme.allCases {
        let t = SiloPalette.tokens(for: theme)
        #expect(t == .oneSilo)
        for background in [t.ground, t.glassEdge, t.glassCentre, t.panel, t.selectFill, t.bandFill, t.bandInactive] {
            let ratio = { (hex: String) in
                ContrastChecker.contrastRatio(foregroundHex: hex, backgroundHex: background) ?? 0
            }
            #expect(ratio(t.ink) >= 4.5, "\(theme.rawValue) ink on \(background)")
            #expect(ratio(t.dim) >= 4.5, "\(theme.rawValue) labels on \(background)")
            #expect(ratio(t.wait) >= 4.5, "\(theme.rawValue) waiting on \(background)")
            if background != t.bandFill {
                #expect(ratio(t.alert) >= 4.5, "\(theme.rawValue) alert on \(background)")
            }
            #expect(ratio(t.rule) >= 3.0, "\(theme.rawValue) outlines on \(background)")
            #expect(ratio(t.select) >= 3.0, "\(theme.rawValue) selection outline on \(background)")
            #expect(ratio(t.focus) >= 3.0, "\(theme.rawValue) focus ring on \(background)")
        }
        // Lit plates and bright bars carry ground ink cleanly across their full gradient.
        for plate in [t.plate, t.plateTop, t.plateBottom, t.plate2, t.plate2Top, t.plate2Bottom, t.plateDim,
                      t.plateHover, t.select, t.barBright] {
            #expect((ContrastChecker.contrastRatio(foregroundHex: t.ground, backgroundHex: plate) ?? 0) >= 4.5,
                    "\(theme.rawValue) text on plate \(plate)")
        }
        #expect((ContrastChecker.contrastRatio(foregroundHex: t.selectionForeground,
                                               backgroundHex: t.selectionBackground) ?? 0) >= 4.5,
                "\(theme.rawValue) terminal selection contrast")
        #expect((ContrastChecker.contrastRatio(foregroundHex: t.focus, backgroundHex: t.ground) ?? 0) >= 3.0,
                "\(theme.rawValue) focus ring outer line on ground")
    }
}

/// Zero unchosen yellow, amber, terracotta or orange in any Silo token (Elvis, Mint only, D-058).
@Test func siloPaletteHasNoYellow() throws {
    for theme in SiloTheme.allCases {
        let tokens = SiloPalette.tokens(for: theme)
        for hex in tokens.allNonAlertHexTokens {
            let rgb = try #require(ContrastChecker.rgbComponents(from: hex))
            // Yellow, amber and orange have more red than blue and red near or above green.
            #expect(!(rgb.r > rgb.b + 0.08 && rgb.r >= rgb.g - 0.05), "\(theme.rawValue) \(hex) leans yellow")
        }
    }
}

/// While Silo shows the terminal, its default text and selection follow the one Silo's phosphor (D-058), whichever
/// retired theme a saved Look names; programs keep their own ANSI colours and typography.
@Test func siloTerminalTakesThePhosphor() {
    for theme in SiloTheme.allCases {
        var look = WorkspaceLook(.paperStudio)
        look.siloTheme = theme
        look.ansiPalette = ["#112233"]
        let tokens = SiloPalette.tokens(for: .relicRegister)
        let screen = SiloPalette.terminalLook(from: look)
        #expect(screen.foreground == tokens.ink && screen.background == tokens.ground)
        #expect(screen.cursorColor == tokens.ink)
        #expect(screen.selectionBackground == tokens.selectionBackground)
        #expect(screen.selectionForeground == tokens.selectionForeground)
        #expect(screen.ansiPalette == look.ansiPalette)
        #expect(screen.font == look.font && screen.fontSize == look.fontSize)
        #expect(WindowChrome.siloRegister.palette(siloTheme: look.resolvedSiloTheme) == tokens.layoutPalette)
    }
}

/// A Look keeps the Silo theme it was saved with, so older files load unchanged, and every one shows the one Silo
/// (D-058); a Look without the key loads too.
@Test func siloThemePersistsAndDefaultsToRelicRegister() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    for theme in SiloTheme.allCases {
        let url = dir.appendingPathComponent("\(theme.rawValue).json")
        var look = WorkspaceLook(.midnightGlass)
        look.layout = .silo
        look.siloTheme = theme
        try look.write(to: url)
        let loaded = try WorkspaceLook.read(from: url)
        #expect(loaded.siloTheme == theme)
        #expect(loaded.resolvedSiloTheme == .relicRegister)
    }

    // Legacy Look.json without a siloTheme key must decode cleanly and default to .relicRegister.
    let legacyURL = dir.appendingPathComponent("legacy.json")
    var legacy = WorkspaceLook(.midnightGlass)
    legacy.layout = .silo
    legacy.siloTheme = nil
    try legacy.write(to: legacyURL)
    let raw = try String(contentsOf: legacyURL, encoding: .utf8)
    #expect(!raw.contains("siloTheme"))
    let decoded = try WorkspaceLook.read(from: legacyURL)
    #expect(decoded.siloTheme == nil)
    #expect(decoded.resolvedSiloTheme == .relicRegister)
}

/// One Silo's pairs: text inside a selected cell, alert red on every surface, hover plates and focus ring.
@Test func siloRegisterPairsMeetContrast() {
    let ratio = { (foreground: String, background: String) in
        ContrastChecker.contrastRatio(foregroundHex: foreground, backgroundHex: background) ?? 0
    }
    for text in [SiloPalette.ink, SiloPalette.dim, SiloPalette.wait, SiloPalette.alert] {
        #expect(ratio(text, SiloPalette.selectFill) >= 4.5, "\(text) in a selected cell")
    }
    for background in [SiloPalette.ground, SiloPalette.panel] {
        #expect(ratio(SiloPalette.alert, background) >= 4.5, "alert on \(background)")
    }
    #expect(ratio(SiloPalette.select, SiloPalette.selectFill) >= 3, "selection outline around its own fill")
    #expect(ratio(SiloPalette.rule, SiloPalette.selectFill) >= 3)
    #expect(ratio(SiloPalette.ground, SiloPalette.plateHover) >= 4.5, "text on a plate under the pointer")
    for plate in [SiloPalette.plate, SiloPalette.plate2, SiloPalette.plateDim, SiloPalette.plateHover] {
        #expect(ratio(SiloPalette.ground, plate) >= 3, "focus ring's inner line on \(plate)")
    }
    #expect(ratio(SiloPalette.focus, SiloPalette.ground) >= 3, "focus ring's outer line on the ground")
}

/// Elvis's refined One Silo direction tokens (D-058, D-066): mint and sage phosphor glass, deep phosphor header bands,
/// true mint-sage lit plates and restrained phosphor rose-crimson alert.
@Test func oneSiloDirectionTokens() {
    let t = SiloPaletteTokens.oneSilo
    #expect(t.glassEdge == "#02130F")
    #expect(t.glassCentre == "#042A25")
    #expect(t.bandFill == "#0E342A")
    #expect(t.rule == "#2DA284")
    #expect(t.ink == "#A7F4DF")
    #expect(t.dim == "#87A98A")
    #expect(t.plate == "#6FC2A6")
    #expect(t.alert == "#D47276")
    // Every non-alert token stays on the cool green-mint side (never warm red/yellow).
    for hex in t.allNonAlertHexTokens {
        guard let rgb = ContrastChecker.rgbComponents(from: hex) else { continue }
        #expect(rgb.g >= rgb.r, "\(hex) is not in the mint and sage range")
    }
}

/// Silo's 256-colour phosphor terminal palette keeps all 256 slots valid, maps ANSI blues into Silo's seafoam-mint
/// gamut, and eliminates cobalt blue bleed across the 6x6x6 cube and 24-step greyscale ramp (D-066).
@Test func siloTerminal256PaletteEliminatesBlueBleed() throws {
    #expect(SiloPalette.terminalANSIPalette.count == 16)
    #expect(SiloPalette.terminal256Palette.count == 256)
    let promptContrast = try #require(ContrastChecker.contrastRatio(foregroundHex: SiloPalette.ink,
        backgroundHex: SiloPalette.terminal256Palette[24]))
    #expect(promptContrast >= 4.6)
    for (index, hex) in SiloPalette.terminal256Palette.enumerated() {
        let rgb = try #require(ContrastChecker.rgbComponents(from: hex), "slot \(index) invalid: \(hex)")
        #expect(!(rgb.b > rgb.g + 0.04 && rgb.b > rgb.r + 0.04), "slot \(index) (\(hex)) bleeds blue")
    }
    for index in [4, 12] {
        let rgb = try #require(ContrastChecker.rgbComponents(from: SiloPalette.terminalANSIPalette[index]))
        #expect(rgb.g >= rgb.b, "ANSI blue slot \(index) must resolve to Silo phosphor mint-teal")
    }
}

/// Silo's 3D LUT harmoniser transforms blue-dominant 24-bit true-colour cells (like Severance-cached `#3A617B` or
/// `#044A6C` Codex prompt boxes and hardcoded cobalt CLI highlights) into Silo's emerald-mint gamut while leaving
/// every Silo token, muted rose alert and neutral grey untouched (D-066).
@Test func siloHarmonizePhosphorRGBEliminatesTrueColorBlueBleed() throws {
    let t = SiloPaletteTokens.oneSilo
    for hex in [t.ground, t.panel, t.bandFill, t.ink, t.dim, t.rule, t.plate, t.barBright, t.alert, "#FFFFFF", "#808080", "#BCE4B6"] {
        let rgb = try #require(ContrastChecker.rgbComponents(from: hex))
        let out = SiloPalette.harmonizePhosphorRGB(r: rgb.r, g: rgb.g, b: rgb.b)
        #expect(abs(out.r - rgb.r) < 1e-6 && abs(out.g - rgb.g) < 1e-6 && abs(out.b - rgb.b) < 1e-6,
                "Silo/neutral colour \(hex) must remain exact identity")
    }

    for blueHex in ["#3A617B", "#044A6C", "#2563EB", "#3B82F6", "#60A5FA", "#166E8C"] {
        let rgb = try #require(ContrastChecker.rgbComponents(from: blueHex))
        let out = SiloPalette.harmonizePhosphorRGB(r: rgb.r, g: rgb.g, b: rgb.b)
        #expect(out.g > out.b, "\(blueHex) must shift out of blue into Silo emerald-mint (got r=\(out.r), g=\(out.g), b=\(out.b))")
        #expect(out.g > out.r, "\(blueHex) must shift into green-dominant phosphor")
    }

    // Harmonised Codex Severance-cached prompt box keeps AAA contrast under Silo's mint ink.
    let box = SiloPalette.harmonizePhosphorRGB(r: 58 / 255.0, g: 97 / 255.0, b: 123 / 255.0)
    let boxHex = String(format: "#%02X%02X%02X", Int((box.r * 255).rounded()), Int((box.g * 255).rounded()), Int((box.b * 255).rounded()))
    let boxContrast = try #require(ContrastChecker.contrastRatio(foregroundHex: t.ink, backgroundHex: boxHex))
    #expect(boxContrast >= 6.5, "Harmonised Codex box \(boxHex) needs strong contrast under \(t.ink), got \(boxContrast)")
}
