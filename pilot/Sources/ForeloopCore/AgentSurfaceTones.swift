import Foundation

/// Foreloop only adjusts known controls inside these agents' own terminal panes.
package enum AgentSurface: String, Sendable {
    case codex, claude, grok
}

/// Use the native layout's existing control colours. An explicit ANSI palette takes precedence.
package struct AgentSurfaceTones: Equatable, Sendable {
    package let panel: String
    package let approval: String
    package let prompt: String
    package let selection: String
    package let normalInk: String
    package let selectionInk: String

    package init?(layout: WorkspaceLayout, look: WorkspaceLook) {
        guard look.ansiPalette == nil else { return nil }
        switch layout {
        case .workstation:
            let stock = WorkspaceLook(look.preset)
            let customized = look.selectionBackground != stock.selectionBackground || look.selectionForeground != stock.selectionForeground
            func mixed(_ amount: Double) -> String {
                ControlPanelTones.mix(look.foreground, over: look.background, opacity: amount) ?? look.foreground
            }
            let dark = (ContrastChecker.relativeLuminance(hex: look.background) ?? 0) < 0.35
            panel = look.background
            approval = mixed(dark ? 0.10 : 0.05)
            prompt = mixed(dark ? 0.16 : 0.09)
            selection = customized ? look.selectionBackground : mixed(dark ? 0.80 : 0.22)
            selectionInk = customized ? look.selectionForeground : (dark ? look.background : look.foreground)
            normalInk = look.foreground
        case .roadster:
            // Keep explicit agent fills neutral even on a Mac using the original red layout.
            panel = PilotTones.roadster.terminal
            approval = "#191919"
            prompt = "#313131"
            selection = "#C6C6C6"
            selectionInk = panel
            normalInk = "#F1F1F1"
        case .severance:
            panel = SeverancePalette.glassCentre
            approval = SeverancePalette.raised
            prompt = SeverancePalette.selectionBackground
            selection = SeverancePalette.ink
            selectionInk = SeverancePalette.glassEdge
            normalInk = SeverancePalette.focus
        case .silo:
            let silo = SiloPalette.tokens(for: look.resolvedSiloTheme)
            panel = silo.panel
            approval = silo.bandFill
            prompt = silo.barTrack
            selection = silo.barBright
            selectionInk = silo.ground
            normalInk = silo.ink
        }
    }

    package static func ground(layout: WorkspaceLayout, look: WorkspaceLook) -> String {
        switch layout {
        case .workstation: look.background
        case .silo: SiloPalette.tokens(for: look.resolvedSiloTheme).ground
        case .severance: SeverancePalette.glassCentre
        case .roadster: PilotTones.roadster.terminal
        }
    }
}
