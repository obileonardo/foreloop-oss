import AppKit
import ForeloopCore
import SwiftUI

extension Color {
    init(hex: String) {
        if let rgb = ContrastChecker.rgbComponents(from: hex) {
            self.init(red: rgb.r, green: rgb.g, blue: rgb.b)
        } else {
            self.init(white: 0.5)
        }
    }
}

struct WorkspaceStyle {
    let look: WorkspaceLook
    var spaceAccent: String? = nil

    var layout: WorkspaceLayout { look.layout ?? .workstation }
    var siloTheme: SiloTheme { look.resolvedSiloTheme }
    /// How the layout dresses the window and everything it opens (D-034).
    var chrome: WindowChrome { layout.chrome }
    /// The layout's own palette (Severance's D-030, Silo's D-037), which every surface wears instead of the Look's
    /// colours: the screen and the whole window around it, its title bar, panels, sheets and menus included.
    var palette: LayoutPalette? { chrome.palette(siloTheme: siloTheme) }
    /// Severance's CRT, for what only the glass draws: bins, glow, the housing's lit edges.
    var onCRT: Bool { chrome == .severanceHousing }
    var isDark: Bool { chrome.isDark(with: look.preset) }
    var isMono: Bool { palette == nil && look.preset == .monoGrid }
    var rail: Color { tone("#0C0D10", "#EFEFF2", "#050507") }
    var sidebar: Color { tone("#101114", "#F6F7F9", "#121214") }
    var shell: Color { tone("#141416", "#F8F9FA", "#050507") }
    /// With a layout palette, raised surfaces (hover fills, tiles, the inspector) take its raised tone: on the CRT the
    /// housing's lit top, a step up from the glass that keeps every text colour, the alert red included, above 4.5:1.
    var elevated: Color { palette.map { Color(hex: $0.raised) } ?? tone("#1A1C23", "#FFFFFF", "#121214") }
    var ink: Color { palette.map { Color(hex: $0.ink) } ?? tone("#F2F5FA", "#14161A", "#F5F7FA") }
    // Shared collaboration controls follow the active layout even with Paper Studio selected.
    var collaborationFill: Color { layout == .workstation ? mist : ink }
    var collaborationInk: Color { layout == .workstation ? drawingSurface : terminal }
    var secondary: Color { palette.map { Color(hex: $0.secondary) } ?? tone("#9BA3B4", "#555B68", "#B6B8BE") }
    var border: Color {
        if let palette { return Color(hex: palette.line) }
        return isDark ? .white.opacity(isMono ? 0.14 : 0.08) : Color(hex: "#E3E5EA")
    }
    var rim: Color {
        // Roadster's dividers are the car's base lines (D-043).
        if chrome == .pilotHUD { return Color(hex: pilot.rule) }
        return palette == nil && isDark && look.preset == .midnightGlass ? Color(hex: "#6FA6CE").opacity(0.22) : border
    }
    var focus: Color {
        if let palette { return Color(hex: palette.focus) }
        return spaceAccent == nil && isDark && look.preset == .midnightGlass ? Color(hex: "#5B82E8") : accent
    }
    /// With a layout palette the primary colour is its lit plate: the ink itself on the CRT, like the selected bin.
    private var accentHex: String {
        palette?.accent ?? spaceAccent ?? look.accent
    }
    var accent: Color { Color(hex: accentHex) }
    var terminal: Color { palette.map { Color(hex: $0.surface) } ?? Color(hex: look.background) }
    var consoleReadout: Color { tone("#1A1C23", "#F8F9FA", "#121214") }
    /// The layout's corner language (D-036): every surface's radius comes from it, never from the Look.
    var corners: CornerLanguage { layout.corners }
    var workstationRadius: CGFloat { corners.panel }
    var instrumentRadius: CGFloat { corners.instrument }
    var indicatorRadius: CGFloat { corners.indicator }
    var modalRadius: CGFloat { corners.modal }
    var isSquare: Bool { corners.isSquare }
    /// A focus ring drawn `outset` points outside a control, in the control's own corner language.
    func ringRadius(outset: CGFloat = 3) -> CGFloat { corners.ring(outset: outset) }
    /// Roadster uses neutral readings and a red alert (D-074). Silo keeps its phosphor rose-crimson (D-066).
    var ok: Color { Color(hex: chrome == .pilotHUD ? pilot.ok : chrome == .siloRegister ? SiloPalette.tokens(for: siloTheme).barBright : isDark ? "#34C759" : "#15803D") }
    var alert: Color {
        switch chrome {
        case .controlPanel: Color(hex: isDark ? "#FF453A" : "#C81E1E")
        case .siloRegister: Color(hex: SiloPalette.tokens(for: siloTheme).alert)
        case .pilotHUD: Color(hex: pilot.alert)
        // This red stays legible at the brightest point on the glass.
        case .severanceHousing: Color(hex: SeverancePalette.terminalANSIRed)
        }
    }
    var controlRadius: CGFloat { corners.control }

    var accentInk: Color {
        if let palette { return Color(hex: palette.accentInk) }
        let white = ContrastChecker.contrastRatio(foregroundHex: "#FFFFFF",
                                                  backgroundHex: accentHex) ?? 0
        return white >= 4.5 ? .white : Color(hex: "#050507")
    }

    func forSpace(_ id: String) -> Self {
        var style = self
        style.spaceAccent = look.spaceAccents?[id]
        return style
    }

    /// Unified surface typography: routes through `uiFont` so every panel and sheet honors the layout's face and
    /// the Look's custom interface font consistently.
    func surfaceFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        uiFont(size: size, weight: weight)
    }

    func uiFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        if onCRT {
            // The screen's type (D-034): headings in the system face, like the Space name in the header; everything
            // else in the screen's monospace, half a point smaller so a line keeps close to its width.
            return size >= 14 ? .system(size: size, weight: weight)
                : .system(size: max(9.5, size - 0.5), weight: weight, design: .monospaced)
        }
        if chrome == .siloRegister {
            // Silo's sheets and panels speak SF Mono across every shared surface so explicit font calls never
            // snap back to SF Pro Sans.
            return .system(size: max(9.5, size - 0.5), weight: weight, design: .monospaced)
        }
        if let font = look.interfaceFont,
           let face = NSFontManager.shared.font(withFamily: font, traits: [], weight: 5, size: size) {
            return .custom(face.fontName, size: size).weight(weight)
        }
        return .system(size: size, weight: weight)
    }

    /// Tabular monospace for numeric counters, paths, timestamps and code blocks.
    func monoFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced).monospacedDigit()
    }

    /// With a layout palette every surface is its ground: on the CRT the glass's darkest tone, so cards read as
    /// plates set into the screen; in Silo the phosphor screen.
    private func tone(_ dark: String, _ light: String, _ mono: String) -> Color {
        Color(hex: palette?.surface ?? (isMono ? mono : isDark ? dark : light))
    }
}

enum WorkspaceIcon: String, CaseIterable {
    case sidebar = "panel-left"
    case terminal = "code-2"
    case folder, activity
    case looks = "swatch-book"
    case shield = "shield-check"
    case chevron = "chevron-down"
    case refresh = "rotate-cw"
    case close = "x"
    case type, layers
    case cursor = "mouse-pointer"
    case presets = "layout-grid"
    case plus, download, bot
    case externalLink = "external-link"
    case clock
    case alert = "triangle-alert"
    case approval = "shield-alert"
    case question = "circle-help"
    case done = "check"
    case command
    case gitFolder = "folder-git-2"
    case file = "file-text"
    case sourceFile = "file-code-2"
    case columns = "columns-2"
    case rows = "rows-3"
    case search
    case chevronRight = "chevron-right"
    case maximize = "maximize-2"
    case upload, copy, pencil
    case trash = "trash-2"
    case lock, bell
    case branch = "git-branch"
    case history
    case channel = "message-square-text"
    case skill, mcp, plug
    case memory = "hard-drive"
    case settings = "sliders-horizontal"
    case play
    case stop = "square"
    case workflow
    case agents, channels
    case agentActivity = "agent-activity"
    case localCall = "local-call"
}

private struct WorkspaceLayoutKey: EnvironmentKey {
    static let defaultValue: WorkspaceLayout = .workstation
}

private struct WorkspaceIconStyleKey: EnvironmentKey {
    static let defaultValue: WorkspaceLook.IconStyle = .automatic
}

extension EnvironmentValues {
    var workspaceLayout: WorkspaceLayout {
        get { self[WorkspaceLayoutKey.self] }
        set { self[WorkspaceLayoutKey.self] = newValue }
    }

    var workspaceIconStyle: WorkspaceLook.IconStyle {
        get { self[WorkspaceIconStyleKey.self] }
        set { self[WorkspaceIconStyleKey.self] = newValue }
    }
}

struct CapsaGlyph: View {
    let icon: WorkspaceIcon
    var style: WorkspaceLook.IconStyle? = nil
    var size: CGFloat = 16
    var layout: WorkspaceLayout? = nil
    var framed: Bool = false
    @Environment(\.workspaceLayout) private var envLayout
    @Environment(\.workspaceIconStyle) private var envStyle

    private var activeLayout: WorkspaceLayout { layout ?? envLayout }

    var body: some View {
        let pack = Self.pack(for: activeLayout)
        let style = style ?? envStyle
        let regular = Variant(style.resolved(for: activeLayout))
        let variant: Variant = framed && pack.variants.contains(.framed) ? .framed : regular
        let fallback = Variant(style.resolved(for: .workstation))
        if let image = Self.images(pack, variant)[icon] ?? Self.images(pack, regular)[icon]
            ?? Self.images(.capsa, fallback)[icon] {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .interpolation(pack == .severance ? .none : .high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }

    enum Variant: String, CaseIterable {
        case solid, line, duotone, framed

        init(_ style: WorkspaceLook.IconStyle) {
            switch style {
            case .line: self = .line
            case .duotone: self = .duotone
            case .solid, .automatic: self = .solid
            }
        }
    }

    enum Pack: String, CaseIterable {
        case capsa
        case workstation
        case severance
        case silo
        case roadster

        var variants: [Variant] {
            switch self {
            case .capsa, .workstation, .roadster: [.solid, .line]
            case .severance, .silo: Variant.allCases
            }
        }

        func subdirectory(for style: Variant) -> String {
            switch self {
            case .capsa: "Glyphs/\(style.rawValue)"
            case .workstation: "Glyphs/workstation/\(style.rawValue)"
            case .severance: "Glyphs/severance/\(style.rawValue)"
            case .silo: "Glyphs/silo/\(style.rawValue)"
            case .roadster: "Glyphs/roadster/\(style.rawValue)"
            }
        }
    }

    static func pack(for layout: WorkspaceLayout) -> Pack {
        switch layout {
        case .severance: .severance
        case .silo: .silo
        case .roadster: .roadster
        case .workstation: .workstation
        }
    }

    static func template(_ icon: WorkspaceIcon, style: WorkspaceLook.IconStyle, pack: Pack) -> NSImage? {
        let variant = Variant(style)
        return images(pack, variant)[icon] ?? images(.capsa, variant)[icon]
    }

    // Avoid opening every PNG in all fourteen icon sets on first paint.
    // A variant is immutable and shared by all controls that use it.
    private static var cache: [Pack: [Variant: [WorkspaceIcon: NSImage]]] = [:]

    static func images(_ pack: Pack, _ variant: Variant) -> [WorkspaceIcon: NSImage] {
        if let loaded = cache[pack]?[variant] { return loaded }
        guard pack.variants.contains(variant) else { return [:] }
        var loaded: [WorkspaceIcon: NSImage] = [:]
        for icon in WorkspaceIcon.allCases {
            guard let url = Bundle.module.url(forResource: icon.rawValue, withExtension: "png",
                                              subdirectory: pack.subdirectory(for: variant)),
                  let image = NSImage(contentsOf: url) else { continue }
            image.isTemplate = true
            loaded[icon] = image
        }
        cache[pack, default: [:]][variant] = loaded
        return loaded
    }
}

struct WorkspaceIconButton: View {
    let icon: WorkspaceIcon
    let label: String
    let style: WorkspaceStyle
    var selected = false
    var size: CGFloat = 30
    let action: () -> Void

    @FocusState private var focused: Bool
    @State private var hovered = false

    private var glyphSize: CGFloat { min(16, max(12, size - 8)) }

    var body: some View {
        let pilotFramed = style.chrome == .pilotHUD && size >= 24
        Button(action: action) {
            CapsaGlyph(icon: icon, style: style.look.icons, size: pilotFramed ? 13 : glyphSize)
                .frame(width: size, height: size)
                .foregroundStyle(selected || hovered ? style.ink : style.secondary)
                .background(selected || hovered ? style.elevated : .clear, in: .rect(cornerRadius: style.controlRadius))
                .contentShape(Rectangle())
                .overlay {
                    if pilotFramed {
                        Rectangle().strokeBorder(hovered || selected ? style.mist : style.bracket, lineWidth: 1)
                    } else {
                        RoundedRectangle(cornerRadius: style.ringRadius())
                            .strokeBorder(focused ? style.focus : .clear, lineWidth: 1.5)
                    }
                }
                .overlay {
                    if pilotFramed && focused {
                        Rectangle().inset(by: -2).strokeBorder(style.focus, lineWidth: 2)
                    }
                }
        }
        .buttonStyle(.plain)
        .focused($focused)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}
