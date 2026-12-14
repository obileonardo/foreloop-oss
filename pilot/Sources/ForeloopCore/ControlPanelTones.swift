import Foundation

/// The Workstation control panel's own tones per Look (D-035), after Elvis's Siemens Control, UAS Mission and Sable
/// Loves: corner brackets over crisp hairlines, luminous top/left glass rim, monospace sub-lines in a mist tone,
/// machined title-bar chips and panels set on a lit backdrop. Values are solid so contrast can be measured.
public struct ControlPanelTones: Equatable, Sendable {
    /// The window behind the panels, lighter at the top where the wash falls.
    public let backdropTop: String
    public let backdropBottom: String
    /// Primary colour washed over the top-left of the backdrop, and how strongly.
    public let wash: String?
    public let washOpacity: Double
    /// Secondary Sable cobalt depth wash behind the upper-right deck, if any.
    public let secondaryWash: String?
    public let secondaryWashOpacity: Double
    /// The panels: the terminal's material, slightly translucent over the backdrop.
    public let panel: String
    public let panelOpacity: Double
    /// Monospace sub-lines and quiet readings: at least 4.5:1 on the panel, backdrop and chips.
    public let mist: String
    /// Corner brackets: at least 3:1 on the panel and the backdrop.
    public let bracket: String
    /// Crisp 1 px hairline border connecting into the corner brackets.
    public let panelBorder: String
    public let panelBorderOpacity: Double
    /// Subtle 1 px luminous top/left glass rim (canon `border.glassRim`).
    public let glassRim: String
    public let glassRimOpacity: Double
    /// Machined Siemens title-bar chip fill, border and inner top highlight.
    public let chipFill: String
    public let chipFillOpacity: Double
    public let chipBorder: String
    public let chipBorderOpacity: Double
    public let chipHighlight: String
    public let chipHighlightOpacity: Double
    /// Sable midnight-cobalt depth wash inside the live terminal well (top-left fading to clear).
    public let wellGlow: String?
    public let wellGlowOpacity: Double
    /// Active Space key gradient endpoints and opacity.
    public let keyActiveTop: String
    public let keyActiveBottom: String
    public let keyActiveTopOpacity: Double
    public let keyActiveBottomOpacity: Double

    public static func tones(for preset: LookPreset) -> ControlPanelTones {
        switch preset {
        case .midnightGlass:
            // Sable + Siemens cobalt depth on deep obsidian; bracket stays above 3:1 on washed backdrop and panel.
            ControlPanelTones(
                backdropTop: "#111520", backdropBottom: "#0C0D10",
                wash: "#1E3A8A", washOpacity: 0.28,
                secondaryWash: "#151D53", secondaryWashOpacity: 0.24,
                panel: "#0D0F18", panelOpacity: 0.84,
                mist: "#6FA6CE", bracket: "#5A85A6",
                panelBorder: "#6FA6CE", panelBorderOpacity: 0.16,
                glassRim: "#6FA6CE", glassRimOpacity: 0.26,
                chipFill: "#161A26", chipFillOpacity: 0.88,
                chipBorder: "#6FA6CE", chipBorderOpacity: 0.18,
                chipHighlight: "#DCE8F7", chipHighlightOpacity: 0.10,
                wellGlow: "#151D53", wellGlowOpacity: 0.42,
                keyActiveTop: "#2A44C0", keyActiveBottom: "#151D53",
                keyActiveTopOpacity: 0.40, keyActiveBottomOpacity: 0.18
            )
        case .paperStudio:
            // Devin + Mintlify editorial crispness: bright white panels over mist backdrop with sharp cobalt brackets.
            ControlPanelTones(
                backdropTop: "#F5F6F9", backdropBottom: "#EFEFF2",
                wash: "#1A4BB8", washOpacity: 0.04,
                secondaryWash: nil, secondaryWashOpacity: 0,
                panel: "#FFFFFF", panelOpacity: 0.96,
                mist: "#1A4BB8", bracket: "#5276C7",
                panelBorder: "#D2D7E2", panelBorderOpacity: 1.0,
                glassRim: "#FFFFFF", glassRimOpacity: 0.92,
                chipFill: "#FFFFFF", chipFillOpacity: 0.94,
                chipBorder: "#CFD5E0", chipBorderOpacity: 1.0,
                chipHighlight: "#FFFFFF", chipHighlightOpacity: 0.95,
                wellGlow: nil, wellGlowOpacity: 0,
                keyActiveTop: "#1A4BB8", keyActiveBottom: "#1A4BB8",
                keyActiveTopOpacity: 0.13, keyActiveBottomOpacity: 0.06
            )
        case .monoGrid:
            // UnoRouter OLED precision: pure #050507 void, high-contrast hairline seams and monochrome brackets.
            ControlPanelTones(
                backdropTop: "#08080A", backdropBottom: "#050507",
                wash: nil, washOpacity: 0,
                secondaryWash: nil, secondaryWashOpacity: 0,
                panel: "#121214", panelOpacity: 1.0,
                mist: "#B6B8BE", bracket: "#8E9096",
                panelBorder: "#FFFFFF", panelBorderOpacity: 0.16,
                glassRim: "#FFFFFF", glassRimOpacity: 0.22,
                chipFill: "#121214", chipFillOpacity: 1.0,
                chipBorder: "#FFFFFF", chipBorderOpacity: 0.18,
                chipHighlight: "#FFFFFF", chipHighlightOpacity: 0.08,
                wellGlow: nil, wellGlowOpacity: 0,
                keyActiveTop: "#2A2B30", keyActiveBottom: "#18191D",
                keyActiveTopOpacity: 1.0, keyActiveBottomOpacity: 1.0
            )
        }
    }

    /// The backdrop's top as it shows: the primary wash mixed into it.
    public var washedBackdropTop: String {
        guard let wash else { return backdropTop }
        return Self.mix(wash, over: backdropTop, opacity: washOpacity) ?? backdropTop
    }

    /// The title-bar chip surface as it shows over the washed top backdrop.
    public var chipSurface: String {
        Self.mix(chipFill, over: washedBackdropTop, opacity: chipFillOpacity) ?? chipFill
    }

    /// The panel as it shows over the darker or lighter end of the backdrop.
    public func panelOver(_ backdrop: String) -> String {
        Self.mix(panel, over: backdrop, opacity: panelOpacity) ?? panel
    }

    /// The active Space key surface as it shows at its brightest top edge over the bottom backdrop.
    public var activeKeyTopSurface: String {
        let base = panelOver(backdropBottom)
        return Self.mix(keyActiveTop, over: base, opacity: keyActiveTopOpacity) ?? base
    }

    /// `top` laid over `bottom` at an opacity, as a solid hex colour.
    public static func mix(_ top: String, over bottom: String, opacity: Double) -> String? {
        guard let a = ContrastChecker.rgbComponents(from: top),
              let b = ContrastChecker.rgbComponents(from: bottom) else { return nil }
        func channel(_ x: Double, _ y: Double) -> Int { Int((x * opacity + y * (1 - opacity)) * 255 + 0.5) }
        return String(format: "#%02X%02X%02X", channel(a.r, b.r), channel(a.g, b.g), channel(a.b, b.b))
    }
}
