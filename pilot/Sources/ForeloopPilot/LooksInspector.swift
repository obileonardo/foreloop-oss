import AppKit
import CoreText
import ForeloopCore
import SwiftUI

@MainActor
enum LookFonts {
    // Register for this process only. Leave existing Font Book installations alone.
    static func registerDefaults() {
        for suffix in ["Regular", "Bold", "Italic", "BoldItalic"] {
            let name = "JetBrainsMono-" + suffix
            guard let url = Bundle.module.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    static func families(including current: String?) -> [String] {
        var result = [WorkspaceLook.defaultFont]
        let installed = NSFontManager.shared.availableFontFamilies
        if let current, current != WorkspaceLook.defaultFont, !installed.contains(current) { result.append(current) }
        return result + installed.filter { $0 != WorkspaceLook.defaultFont }.sorted()
    }
}

/// How the terminal and the workspace look. The same frame as Settings: where you are down the side, rows beside it.
struct LooksInspector: View {
    @ObservedObject var model: PilotModel
    @State private var ansiIndex = 0
    @State private var gallerySelection: LookPreset?

    private var style: WorkspaceStyle { model.workspaceStyle }
    private static let control: CGFloat = 240

    enum Category: String, CaseIterable, Identifiable {
        case presets = "Presets"
        case palette = "Palette"
        case typography = "Typography"
        case surface = "Surface"
        case cursor = "Cursor"
        case icons = "Icons"

        var id: Self { self }

        var icon: WorkspaceIcon {
            switch self {
            case .presets: .presets
            case .palette: .looks
            case .typography: .type
            case .surface: .layers
            case .cursor: .cursor
            case .icons: .maximize
            }
        }
    }

    var body: some View {
        Group {
            if model.lookCategory == .presets, let selection = gallerySelection {
                BuiltInLookGallery(model: model, selection: selection, style: style,
                                   preview: { gallerySelection = $0 }, dismiss: { gallerySelection = nil })
            } else {
                SettingsFrame(label: "Looks", selection: Binding(get: { model.lookCategory }, set: { next in
                    model.lookCategory = next
                    model.expandedLookColor = nil
                    InterfaceSounds.shared.play(.look)
                }), options: Category.allCases.map { .init(value: $0, title: InterfaceLanguage.text($0.rawValue), icon: $0.icon) }) {
                    if let error = model.lookSettingsError { WorkspaceNotice(text: error, icon: .alert, alert: true) { EmptyView() } }
                    controls
                } foot: {
                    reset(.appearance)
                }
            }
        }
        .surfaceChrome(style)
    }

    @ViewBuilder private var controls: some View {
        switch model.lookCategory {
        case .presets: presets
        case .palette: palette
        case .typography: typography
        case .surface:
            SettingsGroup("Terminal") {
                slider("Terminal padding", value: $model.look.padding, range: 4...32, suffix: " px")
                slider("Opacity", value: $model.look.opacity, range: 0.86...1, step: 0.01, multiplier: 100, suffix: "%")
                slider("Blur", value: $model.look.blur, range: 0...40, suffix: " px")
                SettingSwitch("Terminal background gradient", isOn: optional($model.look.showBackgroundGradient, default: true))
                SettingRow(InterfaceLanguage.text("Background image"),
                           note: model.look.backgroundImagePath.map { URL(fileURLWithPath: $0).lastPathComponent }) {
                    HStack(spacing: Gap.close) {
                        if model.look.backgroundImagePath != nil {
                            WorkspaceButton("Remove", role: .quiet) { model.setWorkspaceImage(nil) }
                        }
                        WorkspaceButton("Choose…", action: model.chooseWorkspaceImage)
                    }
                }
            }
            SettingsGroup("Window") {
                SettingSwitch("Compact title bar", isOn: optional($model.look.compactTitleBar, default: false))
            }
        case .cursor:
            SettingsGroup("Cursor") {
                SettingRow(InterfaceLanguage.text("Shape")) {
                    WorkspaceSegmentedPicker(label: InterfaceLanguage.text("Shape"), selection: $model.look.cursor,
                                             options: WorkspaceLook.Cursor.allCases.map { .init(value: $0, title: InterfaceLanguage.text($0.rawValue.capitalized)) })
                        .frame(width: Self.control)
                }
                SettingSwitch("Blink", isOn: $model.look.cursorBlinks)
                color("Cursor colour", $model.look.cursorColor)
            }
        case .icons: icons
        }
    }

    // MARK: Presets

    @ViewBuilder private var presets: some View {
        SettingsGroup("Presets") {
            ForEach(LookPreset.allCases) { preset in
                let selected = model.look.preset == preset
                Button { model.selectLook(preset) } label: {
                    HStack(spacing: Gap.inside) {
                        LookSwatch(look: WorkspaceLook(preset))
                        Text(verbatim: preset.name).font(style.uiFont(.text, weight: .medium)).lineLimit(1)
                        Spacer(minLength: Gap.close)
                        if selected { CapsaGlyph(icon: .done, size: style.glyphs.control).foregroundStyle(style.ink) }
                    }
                    .padding(.vertical, Gap.close)
                }
                .buttonStyle(WorkspaceRowStyle(selected: selected, tall: true))
                .overlay(alignment: .top) { WorkspaceRule(.quiet) }
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        if style.layout != .workstation { note(InterfaceLanguage.format("%@ keeps its own colours. A Look changes its type, cursor and icons here, and every colour in Workstation.", style.layout.name)) }
        SettingsGroup("More") {
            SettingSwitch("Follow macOS appearance",
                          isOn: Binding(get: { model.terminalSettings.followSystemAppearance == true }, set: model.setFollowSystemAppearance))
            SettingRow(InterfaceLanguage.text("Built-in Looks")) {
                WorkspaceButton("Browse…", icon: .presets) {
                    gallerySelection = model.look.preset
                    InterfaceSounds.shared.play(.modelList)
                }
                .accessibilityIdentifier("looks.gallery.open")
            }
            SettingRow(InterfaceLanguage.text("Look file"), note: InterfaceLanguage.text("Keep a Look, or bring one in.")) {
                WorkspaceButton("Import or Export Look…", icon: .file, action: model.showLookFileEditor)
            }
        }
    }

    // MARK: Palette

    @ViewBuilder private var palette: some View {
        if style.layout != .workstation {
            note(InterfaceLanguage.format("%@ uses its own terminal colours. Workstation uses the ones below.", style.layout.name))
        }
        SettingsGroup("Terminal") {
            color("Terminal background", $model.look.background)
            color("Terminal text", $model.look.foreground, ratio: model.look.contrast)
            color("Workspace accent", $model.look.accent)
        }
        SettingsGroup("Selection") {
            color("Selection background", $model.look.selectionBackground)
            color("Selection text", $model.look.selectionForeground, ratio: model.look.selectionContrast)
        }
        SettingsGroup("Own colours") {
            spaceAccent
            ansiColors
        }
    }

    // MARK: Type

    @ViewBuilder private var typography: some View {
        SettingsGroup("Terminal") {
            SettingRow(InterfaceLanguage.text("Terminal font")) {
                WorkspacePicker(label: "Terminal font", selection: Binding(
                    get: { model.look.font },
                    set: { family in
                        guard family != model.look.font else { return }
                        var changed = model.look
                        changed.font = family
                        changed.fontStyle = nil
                        model.look = changed
                    }), options: LookFonts.families(including: model.look.font).map {
                        .init(value: $0, title: $0, note: $0 == WorkspaceLook.defaultFont ? InterfaceLanguage.text("Default") : nil)
                    }, fills: true)
                    .frame(width: Self.control)
            }
            SettingRow(InterfaceLanguage.text("Font face")) {
                WorkspacePicker(label: "Font face", selection: $model.look.fontStyle,
                                options: [.init(value: nil, title: InterfaceLanguage.text("Default"))] + fontFaces.map { .init(value: Optional($0), title: $0) },
                                fills: true)
                    .frame(width: Self.control)
            }
            slider("Font size", value: $model.look.fontSize, range: 10...22, suffix: " pt")
            slider("Line spacing", value: optional($model.look.lineSpacing, default: 0), range: -3...10, suffix: " px")
            slider("Letter spacing", value: optional($model.look.letterSpacing, default: 0), range: -2...6, suffix: " px")
            SettingSwitch("Ligatures", isOn: optional($model.look.ligatures, default: true))
        }
        SettingsGroup("Window") {
            SettingRow(InterfaceLanguage.text("Interface font")) {
                WorkspacePicker(label: "Interface font", selection: $model.look.interfaceFont,
                                options: [.init(value: nil, title: InterfaceLanguage.text("System"))]
                                    + LookFonts.families(including: model.look.interfaceFont).map { .init(value: Optional($0), title: $0) }, fills: true)
                    .frame(width: Self.control)
            }
        }
        HStack { reset(.typography) }
    }

    // MARK: Icons

    @ViewBuilder private var icons: some View {
        let choices: [WorkspaceLook.IconStyle] = style.layout.usesDuotoneIcons ? [.duotone, .line, .solid] : [.solid, .line]
        SettingsGroup("Icons") {
            SettingRow(InterfaceLanguage.text("Icon style")) {
                WorkspaceSegmentedPicker(label: InterfaceLanguage.text("Icon style"),
                                         selection: Binding(get: { model.look.icons.resolved(for: style.layout) }, set: { model.look.icons = $0 }),
                                         options: choices.map { .init(value: $0, title: InterfaceLanguage.text($0.rawValue.capitalized)) })
                    .frame(width: Self.control)
            }
            HStack(spacing: 0) {
                ForEach([WorkspaceIcon.terminal, .folder, .agents, .channels, .layers, .agentActivity, .settings, .bell], id: \.self) { glyph in
                    CapsaGlyph(icon: glyph, style: model.look.icons, size: style.glyphs.feature).frame(maxWidth: .infinity)
                }
            }
            .foregroundStyle(style.ink)
            .padding(.vertical, Gap.close)
            .settingRow()
            .accessibilityHidden(true)
        }
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text).lineSpacing(style.scale.lineSpacing(.text)).foregroundStyle(style.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func reset(_ scope: WorkspaceLook.ResetScope) -> some View {
        let type = scope == .typography
        let label = type ? "Reset Type" : "Reset Look"
        return WorkspaceButton(label + "…", role: .quiet) { [weak model] in
            guard let model else { return }
            let original = model.look
            model.ask(WorkspaceConfirmation(
                title: type ? "Restore default typography?" : "Restore this Look?",
                message: type
                    ? "Restore JetBrains Mono at 13 pt, the default face, spacing, ligatures and interface font. Keep other Look changes."
                    : "Restore all appearance settings for this preset, including type, colours, Space accents, background, cursor and icons. Keep your layout and terminal settings.",
                confirmTitle: label,
                confirm: { [weak model] in
                    guard let model, model.look == original else { return }
                    model.expandedLookColor = nil
                    model.look = original.resetting(scope)
                }))
        }
        .disabled(model.look == model.look.resetting(scope))
        .accessibilityIdentifier(type ? "looks.reset.type" : "looks.reset.all")
    }

    private var fontFaces: [String] {
        let members = NSFontManager.shared.availableMembers(ofFontFamily: model.look.font) ?? []
        let faces = members.compactMap { $0.dropFirst().first as? String }
        return Array(Set(faces + [model.look.fontStyle].compactMap { $0 })).sorted()
    }

    private var presetANSIPalette: [String] {
        (model.look.preset.isDark ? NeutralThemePreset.defaultDark : NeutralThemePreset.defaultLight).ansiPalette
    }

    @ViewBuilder private var ansiColors: some View {
        SettingSwitch("Custom ANSI colours", isOn: Binding(get: { model.look.ansiPalette != nil }, set: { useCustom in
            model.look.ansiPalette = useCustom ? presetANSIPalette : nil
        }))
        if let entries = model.look.ansiPalette {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Gap.tight), count: 8), spacing: Gap.tight) {
                ForEach(entries.indices, id: \.self) { index in
                    Button { InterfaceSounds.shared.press(.tint) { ansiIndex = index } } label: {
                        ColourWell(hex: entries[index], selected: index == ansiIndex).frame(height: Height.small)
                    }
                    .buttonStyle(WorkspaceBareStyle())
                    .accessibilityLabel(InterfaceLanguage.format("ANSI colour %@", String(index)))
                    .accessibilityAddTraits(index == ansiIndex ? .isSelected : [])
                }
            }
            .padding(.vertical, Gap.tight)
            .settingRow()
            color("ANSI colour", Binding(get: { model.look.ansiPalette?[ansiIndex] ?? presetANSIPalette[ansiIndex] },
                                         set: { model.look.ansiPalette?[ansiIndex] = $0 }))
        }
    }

    @ViewBuilder private var spaceAccent: some View {
        let id = model.activeSpaceID
        SettingSwitch(InterfaceLanguage.format("Accent for %@", model.activeSpace.definition.name),
                      isOn: Binding(get: { model.look.spaceAccents?[id] != nil }, set: { updateSpaceAccent($0 ? model.look.accent : nil, id: id) }))
        if model.look.spaceAccents?[id] != nil {
            color("Space accent", Binding(get: { model.look.spaceAccents?[id] ?? model.look.accent }, set: { updateSpaceAccent($0, id: id) }))
        }
    }

    private func updateSpaceAccent(_ color: String?, id: String) {
        var values = model.look.spaceAccents ?? [:]
        values[id] = color
        model.look.spaceAccents = values.isEmpty ? nil : values
    }

    private func optional<Value>(_ value: Binding<Value?>, default fallback: Value) -> Binding<Value> {
        Binding(get: { value.wrappedValue ?? fallback }, set: { value.wrappedValue = $0 })
    }

    /// A colour, its hex value, and how it reads where that matters. The well opens the spectrum under the row.
    @ViewBuilder private func color(_ label: String, _ hex: Binding<String>, ratio: Double? = nil) -> some View {
        let name = InterfaceLanguage.text(label)
        let open = model.expandedLookColor == label
        SettingRow(name) {
            HStack(spacing: Gap.close) {
                if let ratio { ContrastMark(ratio: ratio) }
                Button { InterfaceSounds.shared.press(.tint) { model.expandedLookColor = open ? nil : label } } label: {
                    ColourWell(hex: hex.wrappedValue, selected: open).frame(width: Height.control, height: Height.control)
                }
                .buttonStyle(WorkspaceBareStyle())
                .help(InterfaceLanguage.text("Pick a colour"))
                .accessibilityLabel(InterfaceLanguage.spoken(InterfaceLanguage.text("Pick a colour"), about: name))
                .accessibilityValue(InterfaceLanguage.text(open ? "Expanded" : "Collapsed"))
                HexField(label: name, hex: hex).frame(width: 104)
            }
        }
        if open { SpectrumPicker(hex: hex, style: style).padding(.vertical, Gap.tight).settingRow() }
    }

    private func slider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>,
                        step: Double = 1, multiplier: Double = 1, suffix: String) -> some View {
        let formatted = "\(Int((value.wrappedValue * multiplier).rounded()))\(suffix)"
        let name = InterfaceLanguage.text(label)
        return SettingRow(name) {
            HStack(spacing: Gap.inside) {
                WorkspaceSlider(label: name, value: value, range: range, step: step, valueText: formatted, style: style).frame(width: 168)
                Text(verbatim: formatted).font(style.monoFont(.text)).foregroundStyle(style.secondary).frame(width: 60, alignment: .trailing)
            }
        }
    }
}

/// A Look at a glance: its ground, a line of its text and its accent.
private struct LookSwatch: View {
    let look: WorkspaceLook
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        style.controlOutline.fill(Color(hex: look.background))
            .overlay(alignment: .leading) {
                HStack(spacing: Gap.tight) {
                    Rectangle().fill(Color(hex: look.accent)).frame(width: LineWeight.heavy, height: Height.mark)
                    Text(verbatim: "Aa").font(style.monoFont(.text, weight: .semibold)).foregroundStyle(Color(hex: look.foreground))
                }
                .padding(.leading, Gap.close)
            }
            .overlay { style.controlOutline.strokeBorder(style.frameRule, lineWidth: LineWeight.rule) }
            .frame(width: 56, height: Height.large)
            .accessibilityHidden(true)
    }
}

private struct ColourWell: View {
    let hex: String
    let selected: Bool
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        style.controlOutline.fill(Color(hex: hex))
            .overlay { style.controlOutline.strokeBorder(selected ? style.ink : style.fieldEdge, lineWidth: selected ? LineWeight.strong : LineWeight.rule) }
    }
}

/// How well two colours read together. Under 4.5 to 1 is too little for text.
private struct ContrastMark: View {
    let ratio: Double
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        let passes = ratio >= 4.5
        WorkspaceTag(text: ratio.formatted(.number.precision(.fractionLength(1))) + ":1", icon: passes ? .done : .alert, alert: !passes)
            .help(InterfaceLanguage.text(passes ? "Contrast: easy to read" : "Contrast: too low for text"))
            .accessibilityLabel(InterfaceLanguage.text(passes ? "Contrast: easy to read" : "Contrast: too low for text"))
    }
}

private struct HexField: View {
    let label: String
    @Binding var hex: String
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        WorkspaceField("", text: $draft, name: label)
            .focused($focused)
            .onChange(of: hex, initial: true) { _, value in
                if !focused || WorkspaceLook.normalizedHex(draft) != value { draft = value }
            }
            .onChange(of: draft) { _, value in
                if let valid = WorkspaceLook.normalizedHex(value) { hex = valid }
            }
            .onChange(of: focused) { _, hasFocus in
                if !hasFocus { draft = hex }
            }
            .onSubmit { draft = hex }
    }
}

private struct SpectrumPicker: View {
    @Binding var hex: String
    let style: WorkspaceStyle
    private var radius: CGFloat { style.controlRadius }
    @State private var hue = 0.0
    @State private var saturation = 0.0
    @State private var brightness = 1.0
    @State private var lastPickerHex: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Gap.close) {
            GeometryReader { geometry in
                let marker: CGFloat = 11
                let width = max(0, geometry.size.width - marker)
                let height = max(0, geometry.size.height - marker)
                ZStack(alignment: .topLeading) {
                    LinearGradient(colors: [.white, Color(hue: hue, saturation: 1, brightness: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                    RoundedRectangle(cornerRadius: radius == 0 ? 0 : 1)
                        .strokeBorder(.white, lineWidth: LineWeight.strong)
                        .overlay {
                            RoundedRectangle(cornerRadius: radius == 0 ? 0 : 1)
                                .inset(by: 2).strokeBorder(.black, lineWidth: LineWeight.rule)
                        }
                        .frame(width: marker, height: marker)
                        .offset(x: saturation * width, y: (1 - brightness) * height)
                }
                .clipShape(.rect(cornerRadius: radius))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    saturation = min(1, max(0, (drag.location.x - marker / 2) / max(1, width)))
                    brightness = min(1, max(0, 1 - (drag.location.y - marker / 2) / max(1, height)))
                    commit()
                })
                .accessibilityHidden(true)
            }
            .frame(height: 112)

            WorkspaceHueSlider(hue: $hue, style: style, onCommit: commit)
        }
        .onChange(of: hex, initial: true) { _, value in
            guard value != lastPickerHex, let initial = color(value) else { return }
            lastPickerHex = nil
            hue = initial.saturationComponent > 0 ? initial.hueComponent : color(style.look.accent)?.hueComponent ?? 0
            saturation = initial.saturationComponent
            brightness = initial.brightnessComponent
        }
    }

    private func color(_ hex: String) -> NSColor? {
        guard let rgb = ContrastChecker.rgbComponents(from: hex) else { return nil }
        return NSColor(srgbRed: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1)
    }

    private func commit() {
        let rgb = NSColor(colorSpace: .sRGB, hue: hue, saturation: saturation, brightness: brightness, alpha: 1)
        let bytes = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
            .map { Int((min(1, max(0, $0)) * 255).rounded()) }
        let value = String(format: "#%02X%02X%02X", bytes[0], bytes[1], bytes[2])
        lastPickerHex = value
        hex = value
    }
}
