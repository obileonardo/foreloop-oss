import Foundation
import ForeloopCore
import Testing

/// Each layout is the whole window (D-034); one value decides its chrome, starting with Severance.
@Test func severanceIsTheWholeWindowAndDressesEverySurface() {
    let chrome = WorkspaceLayout.severance.chrome
    #expect(chrome == .severanceHousing)
    #expect(chrome.palette == .severance, "sheets, panels and menus take the CRT palette")
    for preset in LookPreset.allCases {
        #expect(chrome.isDark(with: preset), "the navy housing draws dark in \(preset.name)")
    }
}

@Test func workstationIsAControlPanelThatFillsTheWindowInTheLooksColours() {
    let chrome = WorkspaceLayout.workstation.chrome
    #expect(chrome == .controlPanel)
    #expect(chrome.palette == nil, "sheets keep the Look's colours")
    for preset in LookPreset.allCases {
        #expect(chrome.isDark(with: preset) == preset.isDark, "the control panel follows \(preset.name)")
    }
}

/// Silo wears the show's phosphor in every Look (D-037), as Severance wears the MDR cyan, so it draws dark in each.
@Test func siloIsTheRegisterInThePhosphorInEveryLook() {
    let chrome = WorkspaceLayout.silo.chrome
    #expect(chrome == .siloRegister)
    #expect(chrome.palette == .silo)
    for preset in LookPreset.allCases {
        #expect(chrome.isDark(with: preset), "the phosphor screen draws dark in \(preset.name)")
    }
}

/// Roadster is the Pilot HUD (D-038) in the car's red on black in every Look (D-043), so it draws dark in each.
@Test func roadsterIsThePilotHUDInTheCarsPaletteInEveryLook() {
    let chrome = WorkspaceLayout.roadster.chrome
    #expect(chrome == .pilotHUD)
    #expect(chrome.palette == PilotTones.roadster.layoutPalette)
    for preset in LookPreset.allCases {
        #expect(chrome.isDark(with: preset), "Roadster's black draws dark in \(preset.name)")
    }
}

/// Every layout has its own chrome: no two share one.
@Test func everyLayoutHasItsOwnChrome() {
    #expect(Set(WorkspaceLayout.allCases.map(\.chrome)).count == WorkspaceLayout.allCases.count)
}

@Test func severanceBezelFollowsTheHousingAndGrowsWithTheWindow() {
    #expect(WindowChrome.severanceRoomy(height: 400) == 0)
    #expect(WindowChrome.severanceRoomy(height: 2000) == 1)
    let small = WindowChrome.severanceBezel(roomy: 0)
    let roomy = WindowChrome.severanceBezel(roomy: 1)
    for bezel in [small, roomy] {
        #expect(bezel.bottom > bezel.sides, "the lower housing bezel is the deepest")
        #expect(bezel.top < bezel.sides, "the top bezel's depth is the title bar above this inset")
    }
    #expect(roomy.sides > small.sides && roomy.bottom > small.bottom, "a small window gives the terminal the room")
    #expect(WindowChrome.severanceBezel(roomy: 3) == roomy, "clamped")
}

/// Saved Terminal.json files from before D-060 (#105) may still hold monitor, housing, orbs, bins or tabs; every
/// combination, or neither key, must decode cleanly without losing any other settings.
@Test func severanceRetiredSettingsDecodeCleanly() throws {
    let cases: [[String: Any]] = [
        ["copyOnSelect": true, "profiles": [], "severanceGlow": 80, "severanceFrame": "monitor", "severanceSpaceBar": "orbs"],
        ["copyOnSelect": true, "profiles": [], "severanceGlow": 80, "severanceFrame": "housing", "severanceSpaceBar": "bins"],
        ["copyOnSelect": true, "profiles": [], "severanceGlow": 80, "severanceFrame": "housing", "severanceSpaceBar": "tabs"],
        ["copyOnSelect": true, "profiles": [], "severanceGlow": 80, "severanceFrame": "monitor"],
        ["copyOnSelect": true, "profiles": [], "severanceGlow": 80, "severanceSpaceBar": "orbs"],
        ["copyOnSelect": true, "profiles": [], "severanceGlow": 80],
    ]
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent("foreloop-d060-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: temp) }
    for (index, payload) in cases.enumerated() {
        let file = temp.appendingPathComponent("Terminal-\(index).json")
        let data = try JSONSerialization.data(withJSONObject: payload)
        try data.write(to: file)
        let decoded = try TerminalSettings.read(from: file)
        #expect(decoded.copyOnSelect == true)
        #expect(decoded.severanceGlow == 80)
    }
}

@Test func eachLayoutOwnsOneCornerLanguageForEverySurface() {
    #expect(WorkspaceLayout.workstation.corners == .flat)
    #expect(WorkspaceLayout.severance.corners == .flat)
    #expect(WorkspaceLayout.silo.corners == .square)
    #expect(WorkspaceLayout.roadster.corners == .square)
    // Flat is flat on every surface: no radius above a softened 2 pt corner, square panels, 1 pt instruments/indicators.
    let flat = CornerLanguage.flat
    #expect(!flat.isSquare)
    #expect(flat.control == 2)
    #expect(flat.modal == 2)
    #expect(flat.instrument == 1)
    #expect(flat.indicator == 1)
    #expect(flat.panel == 0)
    #expect(flat.ring(outset: 0) == flat.control)
    #expect(flat.ring(outset: 3) == flat.control)
    #expect([flat.control, flat.instrument, flat.indicator, flat.panel, flat.modal, flat.ring()].allSatisfy { $0 <= 2 })
    // Square is strictly 0 pt on every surface, focus rings and indicators included.
    let square = CornerLanguage.square
    #expect(square.isSquare)
    #expect(square.ring(outset: 0) == 0)
    #expect(square.ring(outset: 3) == 0)
    #expect([square.control, square.instrument, square.indicator, square.panel, square.modal, square.ring()].allSatisfy { $0 == 0 })
}
