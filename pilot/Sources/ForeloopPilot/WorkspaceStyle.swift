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
    /// The window is under `DesignScale.compactBelow`, so the page grid takes its compact steps.
    var compact = false

    /// The layout's spacing, page grid and icon sizes for this window.
    var scale: DesignScale { .scale(for: layout, compact: compact) }
    var gaps: DesignScale.Gaps { scale.gaps }
    var grid: DesignScale.Grid { scale.grid }
    var glyphs: DesignScale.Glyphs { scale.glyphs }
    private var tones: SurfaceTones { .tones(for: layout, preset: look.preset) }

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
    /// Hints, units, shortcuts and times.
    var tertiary: Color { Color(hex: tones.tertiary) }
    /// The label of a control that can't be used now.
    var disabledInk: Color { Color(hex: tones.disabled) }
    /// The rule that frames a surface.
    var frameRule: Color { Color(hex: tones.frameRule) }
    /// The rule between things of one kind.
    var quietRule: Color { Color(hex: tones.quietRule) }
    /// A control or a card at rest, and under the pointer.
    var plate: Color { Color(hex: tones.plate) }
    var plateHover: Color { Color(hex: tones.plateHover) }
    /// A selected row or tile. Small controls take the full selected colour; large ones take this and a mark.
    var selectTint: Color { Color(hex: tones.selectTint) }
    var litEdge: Color { Color(hex: tones.litEdge) }
    var shadeEdge: Color { Color(hex: tones.shadeEdge) }
    var shade: Color { Color(hex: tones.shadow) }
    var border: Color {
        if let palette { return Color(hex: palette.line) }
        return isDark ? .white.opacity(isMono ? 0.14 : 0.08) : Color(hex: "#E3E5EA")
    }
    var rim: Color {
        // Roadster's dividers are the car's base lines (D-043).
        if chrome == .pilotHUD { return Color(hex: pilot.rule) }
        return palette == nil && isDark && look.preset == .midnightGlass ? Color(hex: "#5B82E8").opacity(0.24) : border
    }
    var focus: Color {
        // Red marks the place and warns in the cockpit, so the keyboard's ring there is white (D-091).
        if chrome == .pilotHUD { return ink }
        if let palette { return Color(hex: palette.focus) }
        return spaceAccent == nil && isDark && look.preset == .midnightGlass ? Color(hex: "#5B82E8") : accent
    }
    /// The cockpit's red: the selected Space, the notch and a reading past its limit. The focus colour elsewhere.
    var signal: Color { palette.map { Color(hex: $0.focus) } ?? focus }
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

    /// The interface face at one of the scale's steps.
    func uiFont(_ step: DesignScale.TypeStep, weight: Font.Weight = .regular) -> Font {
        uiFont(size: scale.size(step), weight: weight)
    }

    /// Paths, code, readings and anything that counts.
    func monoFont(_ step: DesignScale.TypeStep, weight: Font.Weight = .regular) -> Font {
        monoFont(size: scale.size(step), weight: weight)
    }

    /// For drawings whose type follows their own size. Surfaces ask for a step.
    func uiFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        // Severance: headings in the system face, like the Space name in its header, everything else in the screen's
        // monospace. Silo speaks SF Mono throughout.
        if chrome == .siloRegister || (onCRT && size < 14) {
            return .system(size: size, weight: weight, design: .monospaced)
        }
        if palette == nil || chrome == .pilotHUD, let font = look.interfaceFont,
           let face = NSFontManager.shared.font(withFamily: font, traits: [], weight: 5, size: size) {
            return .custom(face.fontName, size: size).weight(weight)
        }
        return .system(size: size, weight: weight)
    }

    /// Tabular monospace for numeric counters, paths, timestamps and code blocks, at a drawing's own size.
    func monoFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced).monospacedDigit()
    }

    /// The AppKit face matching `fieldFont` or `monoFont(.text)` for `WorkspaceEditor`'s native `NSTextView`.
    func editorNSFont(code: Bool) -> NSFont {
        let size = scale.size(.text)
        if code || onCRT || chrome == .siloRegister {
            return .monospacedSystemFont(ofSize: size, weight: .regular)
        }
        if palette == nil || chrome == .pilotHUD, let family = look.interfaceFont,
           let face = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size) {
            return face
        }
        return .systemFont(ofSize: size, weight: .regular)
    }

    /// With a layout palette every surface is its ground: on the CRT the glass's darkest tone, so cards read as
    /// plates set into the screen; in Silo the phosphor screen.
    private func tone(_ dark: String, _ light: String, _ mono: String) -> Color {
        Color(hex: palette?.surface ?? (isMono ? mono : isDark ? dark : light))
    }
}

enum WorkspaceIcon: String, CaseIterable {
    case sidebar = "panel-left"
    case soundOn = "volume-2"
    case soundOff = "volume-x"
    case mic
    case micOff = "mic-off"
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

private struct WorkspaceStyleKey: EnvironmentKey {
    static let defaultValue = WorkspaceStyle(look: WorkspaceLook())
}

private struct WorkspaceIconStyleKey: EnvironmentKey {
    static let defaultValue: WorkspaceLook.IconStyle = .automatic
}

extension EnvironmentValues {
    /// The window's style. Every component reads it, so a control takes its layout's dress wherever it is placed.
    var workspaceStyle: WorkspaceStyle {
        get { self[WorkspaceStyleKey.self] }
        set { self[WorkspaceStyleKey.self] = newValue }
    }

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
        // The engraved cut needs room. Below 24 pt its dots close up, so the two screens use a clean one.
        let small: Variant = pack == .severance && Self.strokeMarks.contains(icon) ? .line : .solid
        let variant: Variant = size < 24 && (framed || regular == .duotone) ? small
            : framed && pack.variants.contains(.framed) ? .framed : regular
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

    /// Marks that are only strokes. Severance's solid cut boxes them, which reads as a checkbox beside a word.
    private static let strokeMarks: Set<WorkspaceIcon> = [.close, .done, .plus, .chevron, .chevronRight, .stop]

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


/// Decorative reflections stay off the terminal, functional edges and high-contrast surfaces.
struct SurfaceLight: DynamicProperty {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    func applies(to style: WorkspaceStyle) -> Bool {
        guard !opaque, contrast != .increased, style.isDark else { return false }
        return style.layout == .roadster || (style.layout == .workstation && style.look.preset == .midnightGlass)
    }

    func edge(_ style: WorkspaceStyle, active: Bool) -> LinearGradient {
        LinearGradient(colors: [style.ink.opacity(active ? Light.half : Light.low),
                                style.ink.opacity(Light.faint), style.shade.opacity(Light.mid)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    func face(_ style: WorkspaceStyle, raised: Bool = false) -> LinearGradient {
        LinearGradient(colors: [style.ink.opacity(raised ? Light.faint : Light.trace),
                                .clear, style.shade.opacity(Light.soft)], startPoint: .top, endPoint: .bottom)
    }
}

struct RailSurface: View {
    let style: WorkspaceStyle
    var side = false
    var light = SurfaceLight()

    var body: some View {
        if light.applies(to: style) {
            if side {
                LinearGradient(colors: [style.plate.opacity(Light.mid), style.plate.opacity(Light.soft)],
                               startPoint: .top, endPoint: .bottom)
            } else {
                light.face(style)
                    .overlay(alignment: .top) {
                        LinearGradient(colors: [style.ink.opacity(Light.soft), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(height: LineWeight.rule)
                    }
            }
        }
    }
}
