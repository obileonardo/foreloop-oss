import Foundation

public struct NeutralThemePreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let isDark: Bool
    public let backgroundHex: String
    public let surfaceHex: String
    public let borderHex: String
    public let foregroundHex: String
    public let mutedForegroundHex: String
    public let selectionBackgroundHex: String
    public let selectionForegroundHex: String
    public let cursorHex: String
    public let ansiPalette: [String]

    public init(
        id: String,
        name: String,
        isDark: Bool,
        backgroundHex: String,
        surfaceHex: String,
        borderHex: String,
        foregroundHex: String,
        mutedForegroundHex: String,
        selectionBackgroundHex: String,
        selectionForegroundHex: String,
        cursorHex: String,
        ansiPalette: [String]
    ) {
        self.id = id
        self.name = name
        self.isDark = isDark
        self.backgroundHex = backgroundHex
        self.surfaceHex = surfaceHex
        self.borderHex = borderHex
        self.foregroundHex = foregroundHex
        self.mutedForegroundHex = mutedForegroundHex
        self.selectionBackgroundHex = selectionBackgroundHex
        self.selectionForegroundHex = selectionForegroundHex
        self.cursorHex = cursorHex
        self.ansiPalette = ansiPalette
    }

    /// Strictly neutral greyscale presets for the Stage 05 pilot.
    /// Brand colours and Space accents wait for Elvis's Stage 04 taste picks.
    public static let allPresets: [NeutralThemePreset] = [
        NeutralThemePreset(
            id: "paper-light",
            name: "Paper (Light)",
            isDark: false,
            backgroundHex: "#FAFAFA",
            surfaceHex: "#F2F2F2",
            borderHex: "#DCDCDC",
            foregroundHex: "#141414",
            mutedForegroundHex: "#595959",
            selectionBackgroundHex: "#D4D4D4",
            selectionForegroundHex: "#141414",
            cursorHex: "#141414",
            ansiPalette: [
                "#141414", "#404040", "#333333", "#4D4D4D",
                "#262626", "#525252", "#383838", "#737373",
                "#595959", "#4A4A4A", "#3D3D3D", "#545454",
                "#2E2E2E", "#5C5C5C", "#424242", "#141414",
            ]
        ),
        NeutralThemePreset(
            id: "graphite-dark",
            name: "Graphite (Dark)",
            isDark: true,
            backgroundHex: "#141414",
            surfaceHex: "#1C1C1C",
            borderHex: "#2E2E2E",
            foregroundHex: "#EDEDED",
            mutedForegroundHex: "#A3A3A3",
            selectionBackgroundHex: "#383838",
            selectionForegroundHex: "#FFFFFF",
            cursorHex: "#EDEDED",
            ansiPalette: [
                "#1C1C1C", "#B8B8B8", "#C4C4C4", "#ADADAD",
                "#D1D1D1", "#A8A8A8", "#BFBFBF", "#DCDCDC",
                "#787878", "#CCCCCC", "#D6D6D6", "#C2C2C2",
                "#E0E0E0", "#BDBDBD", "#D4D4D4", "#FFFFFF",
            ]
        ),
        NeutralThemePreset(
            id: "ink-dark",
            name: "Ink (High Contrast Dark)",
            isDark: true,
            backgroundHex: "#0A0A0A",
            surfaceHex: "#121212",
            borderHex: "#2B2B2B",
            foregroundHex: "#F5F5F5",
            mutedForegroundHex: "#B0B0B0",
            selectionBackgroundHex: "#404040",
            selectionForegroundHex: "#FFFFFF",
            cursorHex: "#FFFFFF",
            ansiPalette: [
                "#121212", "#C2C2C2", "#CCCCCC", "#B8B8B8",
                "#D9D9D9", "#B5B5B5", "#C9C9C9", "#E5E5E5",
                "#8A8A8A", "#D6D6D6", "#E0E0E0", "#CFCFCF",
                "#EBEBEB", "#C7C7C7", "#DEDEDE", "#FFFFFF",
            ]
        ),
    ]

    public static let defaultLight = allPresets[0]
    public static let defaultDark = allPresets[1]
}

public enum ContrastChecker {
    public static func rgbComponents(from hex: String) -> (r: Double, g: Double, b: Double)? {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else {
            return nil
        }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return (r, g, b)
    }

    public static func relativeLuminance(hex: String) -> Double? {
        guard let (r, g, b) = rgbComponents(from: hex) else { return nil }
        func linearize(_ channel: Double) -> Double {
            channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }

    public static func contrastRatio(foregroundHex: String, backgroundHex: String) -> Double? {
        guard
            let l1 = relativeLuminance(hex: foregroundHex),
            let l2 = relativeLuminance(hex: backgroundHex)
        else {
            return nil
        }
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }
}
