import Foundation

public enum WorkspaceLayout: String, Codable, CaseIterable, Identifiable, Sendable {
    case workstation, silo, severance, roadster

    public var id: Self { self }

    public var hasCustomIcons: Bool { self == .workstation || self == .roadster || usesDuotoneIcons }
    public var usesDuotoneIcons: Bool { self == .severance || self == .silo }

    public var name: String {
        switch self {
        case .workstation: "Workstation"
        case .silo: "Silo"
        case .severance: "Severance"
        case .roadster: "Roadster"
        }
    }
}

public enum LookPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case midnightGlass, paperStudio, monoGrid

    public var id: Self { self }

    public var name: String {
        switch self {
        case .midnightGlass: "Midnight Glass"
        case .paperStudio: "Paper Studio"
        case .monoGrid: "Mono Grid"
        }
    }

    public var isDark: Bool { self != .paperStudio }
}

public struct WorkspaceLook: Codable, Equatable, Sendable {
    public enum IconStyle: String, Codable, CaseIterable, Sendable {
        case solid, line, duotone, automatic

        public func resolved(for layout: WorkspaceLayout) -> Self {
            switch self {
            case .automatic: layout.usesDuotoneIcons ? .duotone : .solid
            case .duotone where !layout.usesDuotoneIcons: .solid
            default: self
            }
        }
    }

    public enum Cursor: String, Codable, CaseIterable, Sendable {
        case block, bar, underline
    }

    public let preset: LookPreset
    public var foreground: String
    public var background: String
    public var accent: String
    public var selectionBackground: String
    public var selectionForeground: String
    public var cursorColor: String
    public static let defaultFont = "JetBrains Mono"
    public var font = Self.defaultFont
    public var fontSize = 13.0
    public var padding = 16.0
    public var opacity = 1.0
    public var blur = 0.0
    public var cursor: Cursor = .block
    public var cursorBlinks = true
    public var icons: IconStyle = .automatic
    public var layout: WorkspaceLayout?
    public var siloTheme: SiloTheme?
    public var ansiPalette: [String]?
    public var spaceAccents: [String: String]?
    public var fontStyle: String?
    public var lineSpacing: Double?
    public var letterSpacing: Double?
    public var ligatures: Bool?
    public var interfaceFont: String?
    public var workspaceRadius: Double?
    public var backgroundImagePath: String?
    public var showBackgroundGradient: Bool?
    public var compactTitleBar: Bool?

    public init(_ preset: LookPreset = .midnightGlass) {
        self.preset = preset
        switch preset {
        case .midnightGlass:
            foreground = "#F2F5FA"
            background = "#0D0F18"
            accent = "#2A44C0"
            selectionBackground = "#2A44C0"
            selectionForeground = "#F2F5FA"
            cursorColor = "#F2F5FA"
            opacity = 0.90
            blur = 18
        case .paperStudio:
            foreground = "#14161A"
            background = "#FFFFFF"
            accent = "#1A4BB8"
            selectionBackground = "#1A4BB8"
            selectionForeground = "#FFFFFF"
            cursorColor = "#14161A"
        case .monoGrid:
            foreground = "#F5F7FA"
            background = "#050507"
            accent = "#F5F7FA"
            selectionBackground = "#F5F7FA"
            selectionForeground = "#050507"
            cursorColor = "#F5F7FA"
        }
    }

    public enum ResetScope: Sendable { case typography, appearance }

    /// A Look reset never changes the active layout, preset or terminal preferences.
    public func resetting(_ scope: ResetScope) -> Self {
        var defaults = Self(preset)
        defaults.layout = layout
        defaults.siloTheme = siloTheme
        switch scope {
        case .appearance:
            return defaults
        case .typography:
            var result = self
            result.font = defaults.font
            result.fontStyle = defaults.fontStyle
            result.fontSize = defaults.fontSize
            result.interfaceFont = defaults.interfaceFont
            result.letterSpacing = defaults.letterSpacing
            result.lineSpacing = defaults.lineSpacing
            result.ligatures = defaults.ligatures
            return result
        }
    }

    /// Silo is one design (D-058, #99): a Look saved with PACT Terminal or Blueprint still loads and shows it.
    public var resolvedSiloTheme: SiloTheme { .relicRegister }

    public var contrast: Double {
        ContrastChecker.contrastRatio(foregroundHex: foreground, backgroundHex: background) ?? 0
    }

    public var selectionContrast: Double {
        ContrastChecker.contrastRatio(foregroundHex: selectionForeground, backgroundHex: selectionBackground) ?? 0
    }

    public static func normalizedHex(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let hex = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        guard hex.utf8.count == 6, hex.utf8.allSatisfy({
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }) else { return nil }
        return "#" + hex.uppercased()
    }

    public var isValid: Bool {
        [foreground, background, accent, selectionBackground, selectionForeground, cursorColor]
            .allSatisfy { Self.normalizedHex($0) != nil }
            && (10...22).contains(fontSize) && (4...32).contains(padding)
            && (0.86...1).contains(opacity) && (0...40).contains(blur)
            && ansiPalette.map { $0.count == 16 && $0.allSatisfy { Self.normalizedHex($0) != nil } } != false
            && spaceAccents?.values.allSatisfy { Self.normalizedHex($0) != nil } != false
            && (-3...10).contains(lineSpacing ?? 0) && (-2...6).contains(letterSpacing ?? 0)
            && (0...20).contains(workspaceRadius ?? 0)
            && [font, fontStyle, interfaceFont].compactMap { $0 }.allSatisfy {
                !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            }
    }

    public static func read(from url: URL) throws -> Self {
        let look = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        guard look.isValid else { throw CocoaError(.fileReadCorruptFile) }
        return look
    }

    public func write(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
