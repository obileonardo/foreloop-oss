import ForeloopCore
import Testing

@Test(arguments: WorkspaceLayout.allCases, LookPreset.allCases)
func agentSurfaceContrast(layout: WorkspaceLayout, preset: LookPreset) throws {
    let tones = try #require(AgentSurfaceTones(layout: layout, look: WorkspaceLook(preset)))
    let pairs = [(tones.panel, tones.normalInk), (tones.prompt, tones.normalInk),
                 (tones.approval, tones.normalInk), (tones.selection, tones.selectionInk)]
    for (fill, ink) in pairs {
        let ratio = try #require(ContrastChecker.contrastRatio(foregroundHex: ink, backgroundHex: fill))
        #expect(ratio >= 4.5, "\(layout) \(preset), \(ink) on \(fill) gave \(ratio)")
    }
    #expect(tones.prompt != tones.panel)
    #expect(tones.prompt != tones.approval)
    #expect(tones.prompt != tones.selection)
    if layout == .silo {
        let palette = SiloPalette.tokens()
        #expect(tones.panel == palette.panel)
        #expect(tones.prompt == palette.barTrack)
        #expect(tones.selection == palette.barBright)
    }
    if layout == .roadster {
        for hex in [tones.panel, tones.prompt, tones.approval, tones.normalInk, tones.selection] {
            let rgb = try #require(ContrastChecker.rgbComponents(from: hex))
            #expect(rgb.r == rgb.g && rgb.g == rgb.b)
        }
    }
}

@Test func agentSurfaceScopeAndCustomPalette() {
    #expect(AgentSurface(rawValue: "shell") == nil)
    #expect(AgentSurface(rawValue: "custom") == nil)
    for agent in ["codex", "claude", "grok"] {
        #expect(AgentSurface(rawValue: agent) != nil)
    }
    var look = WorkspaceLook(.paperStudio)
    look.selectionBackground = "#111111"
    look.selectionForeground = "#F1F1F1"
    let tones = AgentSurfaceTones(layout: .workstation, look: look)
    #expect(tones?.selection == look.selectionBackground)
    #expect(tones?.selectionInk == look.selectionForeground)
    look.ansiPalette = SiloPalette.terminalANSIPalette
    for layout in WorkspaceLayout.allCases {
        #expect(AgentSurfaceTones(layout: layout, look: look) == nil)
    }
}
