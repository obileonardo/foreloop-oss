import ForeloopCore
import Testing

/// Roadster wears one palette in every Look, so every pair it puts together is measured once: text at
/// 4.5:1, boundaries and meaningful graphics (the pointer boxes, the notch, the needle, focus rings, outlines) at 3:1.
@Test func pilotTonesMeetContrast() throws {
    let tones = PilotTones.roadster
    for (name, foreground, background) in tones.textPairs {
        let ratio = try #require(ContrastChecker.contrastRatio(foregroundHex: foreground, backgroundHex: background))
        #expect(ratio >= 4.5, "\(name) is \(ratio):1")
    }
    for (name, foreground, background) in tones.boundaryPairs {
        let ratio = try #require(ContrastChecker.contrastRatio(foregroundHex: foreground, backgroundHex: background))
        #expect(ratio >= 3, "\(name) is \(ratio):1")
    }
}

/// Check the actual backing under the dials, including unavailable readings.
@Test func pilotGlassKeepsSignalsLegible() throws {
    let tones = PilotTones.roadster
    #expect(tones.glass == "#0E0E0E")
    for signal in [tones.ink, tones.statusWord, tones.signal, tones.fill] {
        let ratio = try #require(ContrastChecker.contrastRatio(foregroundHex: signal, backgroundHex: tones.glass))
        #expect(ratio >= 4.5)
    }
    let edge = try #require(ContrastChecker.contrastRatio(foregroundHex: tones.missingTape, backgroundHex: tones.glass))
    #expect(edge >= 3)
}

/// Only the signal and warning may carry a hue. The main reading surface stays neutral.
@Test func pilotNeutralSurfaceAndSignal() throws {
    let tones = PilotTones.roadster
    for hex in [tones.ground, tones.terminal, tones.panel, tones.sheet, tones.glass, tones.ink,
                tones.secondary, tones.mist, tones.bracket, tones.fill, tones.fillTick, tones.rule,
                tones.primary, tones.primaryInk, tones.ok, tones.statusWord, tones.activeTile] {
        let color = try #require(ContrastChecker.rgbComponents(from: hex))
        #expect(color.r == color.g && color.g == color.b, "Unexpected tint in \(hex)")
    }
    #expect(tones.signal == "#F03132" && tones.alert == tones.signal)
    #expect(tones.alertInk == tones.ground)
    let hierarchy = try [tones.ink, tones.secondary, tones.mist, tones.panel].map {
        try #require(ContrastChecker.relativeLuminance(hex: $0))
    }
    #expect(zip(hierarchy, hierarchy.dropFirst()).allSatisfy { $0 > $1 })
}

@Test func pilotLayoutSeparatesFocusFromPrimaryActions() {
    let tones = PilotTones.roadster
    let palette = tones.layoutPalette
    #expect(palette.ink == tones.ink && palette.secondary == tones.secondary && palette.focus == tones.signal)
    #expect(palette.surface == tones.ground && palette.raised == tones.panel && palette.line == tones.bracket)
    #expect(palette.accent == tones.primary && palette.accentInk == tones.ground)
    #expect(palette.focus != palette.accent)
}

@Test(arguments: LookPreset.allCases)
func pilotTerminalUsesNeutralTextInEveryLook(_ preset: LookPreset) {
    let screen = PilotTones.roadster.terminalLook(from: WorkspaceLook(preset))
    #expect(screen.foreground == "#F1F1F1" && screen.background == "#050505" && screen.cursorColor == "#F1F1F1")
    #expect(screen.selectionBackground == "#F1F1F1" && screen.selectionForeground == "#050505")
    #expect(screen.opacity == 1 && screen.blur == 0)
    #expect(screen.ansiPalette == WorkspaceLook(preset).ansiPalette, "programs keep their own colours")
}

/// The car's tints sit under 3:1 by design and are named as such; Increase Contrast lifts every one to 3:1.
@Test func pilotGraduationsLiftUnderIncreaseContrast() throws {
    let tones = PilotTones.roadster
    let names = tones.decorativePairs.map(\.0)
    #expect(names.contains("tick on fill") && names.contains("1 percent tick on trough"))
    let raised = tones.graduation(increased: true)
    for (name, foreground, background) in [("tick", raised.tick, tones.trough), ("fine tick", raised.fineTick, tones.trough),
                                           ("fill tick", raised.fillTick, tones.fill),
                                           ("alert fill tick", raised.alertFillTick, tones.alert),
                                           ("scale rule", raised.scaleRule, tones.ground)] {
        let ratio = try #require(ContrastChecker.contrastRatio(foregroundHex: foreground, backgroundHex: background))
        #expect(ratio >= 3, "Increase Contrast \(name) is \(ratio):1")
    }
    let car = tones.graduation(increased: false)
    #expect(car.tick == tones.tick && car.fineTick == tones.fineTick && car.fillTick == tones.fillTick)
    let step = try #require(ContrastChecker.contrastRatio(foregroundHex: tones.trough, backgroundHex: tones.ground))
    #expect(step > 1 && step < 1.5, "the trough is \(step):1 off the ground")
}

/// Selections differ in value from their panels even without the focus colour.
@Test func pilotActiveTileUsesNeutralBacking() {
    let tones = PilotTones.roadster
    #expect(tones.activeTile != tones.sheet && tones.activeTile != tones.signal)
    #expect(tones.textPairs.contains { $0.0 == "active tile label" && $0.2 == tones.activeTile })
}

/// The tapes graduate to the percent only where the decision is made, every 10 along the rest, and fall back to every
/// 2 where a percent is too short to hold a tick of its own.
@Test func pilotScaleGraduatesTheDecisionZone() {
    let roomy = PilotScale.ticks(zone: PilotScale.quotaZone, pointsPerPercent: 4.6)
    #expect(roomy.filter { $0 < 50 } == [0, 10, 20, 30, 40])
    #expect(roomy.filter { $0 >= 50 } == Array(50...100))
    let tight = PilotScale.ticks(zone: PilotScale.quotaZone, pointsPerPercent: 2.6)
    #expect(tight.contains(52) && !tight.contains(51) && tight.contains(55) && tight.contains(100))
    let context = PilotScale.ticks(zone: PilotScale.contextZone, pointsPerPercent: 4.6)
    #expect(context.filter { $0 > 50 } == [60, 70, 80, 90, 100])
    #expect(context.filter { $0 <= 50 } == Array(0...50))
    #expect(PilotScale.tier(90) == .major && PilotScale.tier(85) == .mid && PilotScale.tier(87) == .minor)
}
