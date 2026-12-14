import ForeloopCore
import Testing

/// The Workstation control panel (D-035) adds dedicated tones to each Look: mist for monospace sub-lines, corner
/// brackets, machined title-bar chips and active Space key fills. Every text pair is held to 4.5:1 and every
/// bracket or focus ring to 3:1 across every surface they sit on.
@Test(arguments: LookPreset.allCases)
func controlPanelTonesMeetContrastEverywhereTheySit(_ preset: LookPreset) throws {
    let tones = ControlPanelTones.tones(for: preset)
    let look = WorkspaceLook(preset)
    let secondary = preset == .paperStudio ? "#555B68" : preset == .monoGrid ? "#B6B8BE" : "#9BA3B4"
    let focus = preset == .midnightGlass ? "#5B82E8" : look.accent
    let ok = preset == .paperStudio ? "#15803D" : "#34C759"
    let alert = preset == .paperStudio ? "#C81E1E" : "#FF453A"

    let surfaces = [
        ("washedBackdropTop", tones.washedBackdropTop),
        ("backdropBottom", tones.backdropBottom),
        ("panelTop", tones.panelOver(tones.washedBackdropTop)),
        ("panelBottom", tones.panelOver(tones.backdropBottom)),
        ("chipSurface", tones.chipSurface),
    ]
    for (name, surface) in surfaces {
        let ink = try #require(ContrastChecker.contrastRatio(foregroundHex: look.foreground, backgroundHex: surface))
        let sec = try #require(ContrastChecker.contrastRatio(foregroundHex: secondary, backgroundHex: surface))
        let mist = try #require(ContrastChecker.contrastRatio(foregroundHex: tones.mist, backgroundHex: surface))
        let bracket = try #require(ContrastChecker.contrastRatio(foregroundHex: tones.bracket, backgroundHex: surface))
        let focusRatio = try #require(ContrastChecker.contrastRatio(foregroundHex: focus, backgroundHex: surface))
        #expect(ink >= 4.5, "\(preset.name) ink on \(name) (\(surface)): \(ink)")
        #expect(sec >= 4.5, "\(preset.name) secondary on \(name) (\(surface)): \(sec)")
        #expect(mist >= 4.5, "\(preset.name) mist on \(name) (\(surface)): \(mist)")
        #expect(bracket >= 3, "\(preset.name) bracket on \(name) (\(surface)): \(bracket)")
        #expect(focusRatio >= 3, "\(preset.name) focus on \(name) (\(surface)): \(focusRatio)")
    }

    // Active Space key ink, status pills and alert ink on panel surfaces.
    let activeKeyInk = try #require(ContrastChecker.contrastRatio(foregroundHex: look.foreground,
                                                                  backgroundHex: tones.activeKeyTopSurface))
    #expect(activeKeyInk >= 4.5, "\(preset.name) ink on active Space key (\(tones.activeKeyTopSurface)): \(activeKeyInk)")

    for (name, surface) in [("panelTop", tones.panelOver(tones.washedBackdropTop)),
                            ("panelBottom", tones.panelOver(tones.backdropBottom))] {
        let okRatio = try #require(ContrastChecker.contrastRatio(foregroundHex: ok, backgroundHex: surface))
        let alertRatio = try #require(ContrastChecker.contrastRatio(foregroundHex: alert, backgroundHex: surface))
        let focusText = try #require(ContrastChecker.contrastRatio(foregroundHex: focus, backgroundHex: surface))
        #expect(okRatio >= 4.5, "\(preset.name) ok status text on \(name) (\(surface)): \(okRatio)")
        #expect(alertRatio >= 4.5, "\(preset.name) alert text on \(name) (\(surface)): \(alertRatio)")
        #expect(focusText >= 4.5, "\(preset.name) focus text on \(name) (\(surface)): \(focusText)")
    }

    // Semantic status dot in title-bar chip meets >= 3:1 non-text contrast.
    let chipDot = try #require(ContrastChecker.contrastRatio(foregroundHex: ok, backgroundHex: tones.chipSurface))
    #expect(chipDot >= 3, "\(preset.name) approvals dot on chip (\(tones.chipSurface)): \(chipDot)")
}

@Test func controlPanelMixLaysOneColourOverAnother() {
    #expect(ControlPanelTones.mix("#FFFFFF", over: "#000000", opacity: 0.5) == "#808080")
    #expect(ControlPanelTones.mix("#1A4BB8", over: "#FFFFFF", opacity: 1) == "#1A4BB8")
    #expect(ControlPanelTones.mix("#1A4BB8", over: "#FFFFFF", opacity: 0) == "#FFFFFF")
    #expect(ControlPanelTones.mix("nope", over: "#FFFFFF", opacity: 0.5) == nil)
    #expect(ControlPanelTones.mix("#6FA6CE", over: "#0D0F18", opacity: 0.7) == "#527997")
    #expect(ControlPanelTones.mix("#1A4BB8", over: "#FFFFFF", opacity: 0.7) == "#5F81CD")
}
