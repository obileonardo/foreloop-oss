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

struct LooksInspector: View {
    @ObservedObject var model: PilotModel
    @State private var ansiIndex = 0
    @State private var gallerySelection: LookPreset?
    @Environment(\.embeddedInFloatingWindow) private var embedded
    private var category: Category { model.lookCategory }

    private var style: WorkspaceStyle { model.workspaceStyle }

    enum Category: String, CaseIterable, Identifiable {
        case presets = "Presets"
        case palette = "Palette"
        case typography = "Typography"
        case surface = "Surface"
        case cursor = "Cursor"
        case icons = "Icons"

        var id: Self { self }

        var shortLabel: String {
            switch self {
            case .presets: InterfaceLanguage.text("Presets")
            case .palette: InterfaceLanguage.text("Palette")
            case .typography: "Type"
            case .surface: InterfaceLanguage.text("Surface")
            case .cursor: InterfaceLanguage.text("Cursor")
            case .icons: InterfaceLanguage.text("Icons")
            }
        }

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
        VStack(spacing: 0) {
            if category == .presets, let selection = gallerySelection {
                BuiltInLookGallery(model: model, selection: selection, style: style,
                                   preview: { gallerySelection = $0 }, dismiss: { gallerySelection = nil })
            } else if style.onCRT {
                SeveranceDossierBanner(
                    title: InterfaceLanguage.text("Looks"),
                    subtitle: "Preset: \(style.look.preset.name) // Surface & Type",
                    badgeCode: "PRESET: ACTIVE",
                    icon: .looks,
                    iconStyle: style.look.icons
                ) {
                    SeveranceDossierActionButton(title: InterfaceLanguage.text("Settings"), icon: .settings, iconStyle: style.look.icons) {
                        model.openFloatingWindow(.settings)
                    }
                    .help("Open Settings (\(model.shortcut(.settings).label))")
                }
                SeveranceDossierTabBar(
                    tabs: Category.allCases,
                    selection: Binding(
                        get: { model.lookCategory },
                        set: { next in
                            model.lookCategory = next
                            model.expandedLookColor = nil
                        }
                    ),
                    label: \.shortLabel
                )
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        SeveranceDossierSectionHeader(
                            title: InterfaceLanguage.text(category.rawValue),
                            detail: style.look.preset.name
                        )
                        controls
                        if let error = model.lookSettingsError {
                            Text(error).font(style.surfaceFont(size: 11.5)).foregroundStyle(style.alert)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                SeveranceDossierFooter(status: "Live preview · \(style.look.preset.name)") {
                    HStack(spacing: 10) {
                        reset(.appearance)
                        SeveranceDossierActionButton(title: "Look File…", icon: .file, iconStyle: style.look.icons, action: model.showLookFileEditor)
                        if embedded {
                            SeveranceDossierActionButton(title: InterfaceLanguage.text("Done"), primary: true, iconStyle: style.look.icons) {
                                model.closeFloatingWindow(.looks)
                            }
                        }
                    }
                }
            } else {
                if !embedded {
                    HStack {
                        switch style.chrome {
                        case .siloRegister: SurfaceTitle(InterfaceLanguage.text("Looks"), style: style, size: 15)
                        case .pilotHUD:
                            Text(InterfaceLanguage.text("Looks")).font(PilotType.title(15)).accessibilityAddTraits(.isHeader)
                        case .controlPanel:
                            VStack(alignment: .leading, spacing: 2) {
                                Text(InterfaceLanguage.text("Looks"))
                                    .textCase(.uppercase)
                                    .font(style.uiFont(size: 12.5, weight: .semibold))
                                    .tracking(1.15)
                                    .foregroundStyle(style.ink)
                                    .accessibilityAddTraits(.isHeader)
                                Text(style.look.preset.name)
                                    .textCase(.uppercase)
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(style.mist)
                                    .lineLimit(1)
                            }
                        case .severanceHousing:
                            Text(InterfaceLanguage.text("Looks")).font(style.surfaceFont(size: 15, weight: .semibold))
                                .accessibilityAddTraits(.isHeader)
                        }
                        Spacer()
                        WorkspaceIconButton(icon: .close, label: InterfaceLanguage.text("Close Looks"), style: style) {
                            model.showThemeInspector = false
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(height: style.chrome == .controlPanel ? 52 : 44)

                    SurfaceRule(style: style)
                }

                HStack(alignment: .top, spacing: 0) {
                    navigation
                    Rectangle().fill(style.border).frame(width: 1)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 17) {
                            HStack(spacing: 8) {
                                if style.chrome == .siloRegister {
                                    CapsaGlyph(icon: category.icon, style: style.look.icons, size: 22, layout: .silo, framed: true)
                                        .foregroundStyle(style.ink)
                                }
                                Text(style.chrome == .siloRegister ? InterfaceLanguage.text(category.rawValue).uppercased() : InterfaceLanguage.text(category.rawValue))
                                    .font(style.surfaceFont(size: 14, weight: .semibold))
                                    .tracking(style.chrome == .siloRegister ? 1.0 : 0)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            controls
                            if let error = model.lookSettingsError {
                                Text(error).font(style.surfaceFont(size: 11.5)).foregroundStyle(style.alert)
                            }
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .background(style.chrome == .controlPanel ? Color.clear
                    : style.onCRT ? SeveranceDossierPalette.body
                    : style.chrome == .siloRegister ? SiloColors(style.siloTheme).ground
                    : style.elevated)
    }

    private var navigation: some View {
        let onSilo = style.chrome == .siloRegister
        let inverse = style.onCRT || style.chrome == .pilotHUD
        let siloColors = SiloColors(style.siloTheme)
        return VStack(spacing: onSilo ? 4 : 3) {
            ForEach(Category.allCases) { item in
                let selected = category == item
                Button {
                    model.lookCategory = item
                    model.expandedLookColor = nil
                } label: {
                    HStack(spacing: onSilo ? 9 : style.chrome == .pilotHUD ? 17 : 7) {
                        CapsaGlyph(
                            icon: item.icon,
                            style: style.look.icons,
                            size: onSilo ? 20 : style.chrome == .pilotHUD ? 18 : 14,
                            layout: style.layout,
                            framed: onSilo
                        )
                        .foregroundStyle(style.chrome == .pilotHUD && !selected ? style.focus : selected ? (inverse ? style.accentInk : style.ink) : style.secondary)
                        Text(onSilo ? InterfaceLanguage.text(item.rawValue).uppercased() : InterfaceLanguage.text(item.rawValue))
                            .minimumScaleFactor(0.82)
                            .tracking(onSilo ? 0.55 : 0)
                            .lineLimit(1).minimumScaleFactor(style.chrome == .pilotHUD ? 0.81 : 1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, onSilo ? 8 : style.chrome == .pilotHUD ? 7 : 7)
                    .frame(height: onSilo || style.chrome == .pilotHUD ? 36 : 32)
                    .contentShape(Rectangle())
                    .foregroundStyle(selected ? (inverse ? style.accentInk : style.ink) : style.secondary)
                    // The CRT and Roadster invert the chosen category. Silo carries its phosphor band.
                    .background(
                        selected
                            ? (inverse ? (style.onCRT ? style.ink : .clear) : onSilo ? siloColors.bandFill : style.chrome == .pilotHUD ? .clear : style.sidebar)
                            : .clear,
                        in: .rect(cornerRadius: style.controlRadius)
                    )
                    .overlay(alignment: .leading) {
                        if selected && onSilo {
                            Rectangle()
                                .fill(siloColors.ink.opacity(0.9))
                                .frame(width: 2)
                                .accessibilityHidden(true)
                        }
                    }
                    .overlay {
                        if selected && onSilo {
                            Rectangle()
                                .strokeBorder(siloColors.rule.opacity(0.75), lineWidth: 1)
                                .accessibilityHidden(true)
                        }
                    }
                    .modifier(PilotMenuKey(style: style, selected: selected))
                    .workstationRegister(style, selected: selected)
                }
                .buttonStyle(.plain).surfaceFocusRing(style)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
            Spacer()
            reset(.appearance)
        }
        .font(style.uiFont(size: onSilo ? 11.5 : 12, weight: .medium))
        .padding(8)
        .frame(width: onSilo ? 152 : style.chrome == .pilotHUD ? 160 : 132)
        .background(onSilo ? siloColors.panel : .clear)
    }

    @ViewBuilder
    private var controls: some View {
        switch category {
        case .presets:
            Toggle(InterfaceLanguage.text("Follow macOS appearance"), isOn: Binding(get: { model.terminalSettings.followSystemAppearance == true },
                                                          set: model.setFollowSystemAppearance))
            Button(InterfaceLanguage.text("Browse Built-in Looks") + "…") { gallerySelection = model.look.preset }
                .accessibilityIdentifier("looks.gallery.open")
            ForEach(LookPreset.allCases) { preset in
                presetButton(preset)
            }
            if !style.onCRT {
                Button(InterfaceLanguage.text("Import or Export Look") + "…", action: model.showLookFileEditor)
            }
        case .palette:
            if style.layout != .workstation {
                Text("\(style.layout.name) uses its own terminal colours. Workstation uses the text and selection colours below.")
                    .font(style.surfaceFont(size: 12))
                    .foregroundStyle(style.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            color(InterfaceLanguage.text("Terminal background"), $model.look.background)
            color(InterfaceLanguage.text("Terminal text"), $model.look.foreground)
            contrast("Text", ratio: model.look.contrast)
            color(InterfaceLanguage.text("Workspace accent"), $model.look.accent)
            color(InterfaceLanguage.text("Selection background"), $model.look.selectionBackground)
            color(InterfaceLanguage.text("Selection text"), $model.look.selectionForeground)
            contrast("Selection", ratio: model.look.selectionContrast)
            spaceAccent
            ansiColors
        case .typography:
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(InterfaceLanguage.text("Terminal font")).font(style.uiFont(size: 12.5, weight: .medium))
                    Spacer(minLength: 4)
                    reset(.typography)
                }
                WorkspaceMenuPicker(label: InterfaceLanguage.text("Terminal font"), selection: Binding(
                    get: { model.look.font },
                    set: { family in
                        guard family != model.look.font else { return }
                        var changed = model.look
                        changed.font = family
                        changed.fontStyle = nil
                        model.look = changed
                    }),
                    options: LookFonts.families(including: model.look.font).map {
                        .init(value: $0, title: $0 == WorkspaceLook.defaultFont ? $0 + " · " + InterfaceLanguage.text("Default") : $0)
                    }, style: style,
                                    showsLabel: false, fillWidth: true)
            }
            slider(InterfaceLanguage.text("Font size"), value: $model.look.fontSize, range: 10...22, suffix: " pt")
            VStack(alignment: .leading, spacing: 6) {
                Text(InterfaceLanguage.text("Font face")).font(style.uiFont(size: 12.5, weight: .medium))
                WorkspaceMenuPicker(label: InterfaceLanguage.text("Font face"), selection: $model.look.fontStyle,
                                    options: [.init(value: nil, title: InterfaceLanguage.text("Default"))]
                                        + fontFaces.map { .init(value: Optional($0), title: $0) },
                                    style: style, showsLabel: false, fillWidth: true)
            }
            slider(InterfaceLanguage.text("Line spacing"), value: optional($model.look.lineSpacing, default: 0), range: -3...10, suffix: " px")
            slider(InterfaceLanguage.text("Letter spacing"), value: optional($model.look.letterSpacing, default: 0), range: -2...6, suffix: " px")
            Toggle(InterfaceLanguage.text("Ligatures"), isOn: optional($model.look.ligatures, default: true))
            VStack(alignment: .leading, spacing: 6) {
                Text(InterfaceLanguage.text("Interface font")).font(style.uiFont(size: 12.5, weight: .medium))
                WorkspaceMenuPicker(label: InterfaceLanguage.text("Interface font"), selection: $model.look.interfaceFont,
                                    options: [.init(value: nil, title: InterfaceLanguage.text("System"))]
                                        + LookFonts.families(including: model.look.interfaceFont).map { .init(value: Optional($0), title: $0) },
                                    style: style, showsLabel: false, fillWidth: true)
            }
        case .surface:
            slider(InterfaceLanguage.text("Terminal padding"), value: $model.look.padding, range: 4...32, suffix: " px")
            slider(InterfaceLanguage.text("Opacity"), value: $model.look.opacity, range: 0.86...1, step: 0.01, multiplier: 100, suffix: "%")
            slider(InterfaceLanguage.text("Blur"), value: $model.look.blur, range: 0...40, suffix: " px")
            Toggle(InterfaceLanguage.text("Compact title bar"), isOn: optional($model.look.compactTitleBar, default: false))
            Toggle(InterfaceLanguage.text("Terminal background gradient"), isOn: optional($model.look.showBackgroundGradient, default: true))
            Button(InterfaceLanguage.text("Choose Background Image") + "…", action: model.chooseWorkspaceImage)
            if model.look.backgroundImagePath != nil {
                Button(InterfaceLanguage.text("Remove Background Image")) { model.setWorkspaceImage(nil) }
            }
        case .cursor:
            WorkspaceSegmentedPicker(label: InterfaceLanguage.text("Shape"), selection: $model.look.cursor,
                                     options: WorkspaceLook.Cursor.allCases.map {
                                         .init(value: $0, title: $0.rawValue.capitalized)
                                     }, style: style, showsLabel: true)
            Toggle(InterfaceLanguage.text("Blink"), isOn: $model.look.cursorBlinks)
            color(InterfaceLanguage.text("Cursor colour"), $model.look.cursorColor)
        case .icons:
            let choices: [WorkspaceLook.IconStyle] = style.layout.usesDuotoneIcons ? [.duotone, .line, .solid] : [.solid, .line]
            let selection = Binding(
                get: { model.look.icons.resolved(for: style.layout) },
                set: { model.look.icons = $0 }
            )
            WorkspaceSegmentedPicker(label: InterfaceLanguage.text("Icon style"), selection: selection,
                                     options: choices.map {
                                         .init(value: $0, title: $0.rawValue.capitalized)
                                     }, style: style, showsLabel: true)
            if style.layout.hasCustomIcons {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(style.layout.name) icon set preview")
                        .font(style.uiFont(size: 11.5, weight: .medium))
                        .foregroundStyle(style.secondary)
                    HStack(spacing: 12) {
                        ForEach([WorkspaceIcon.terminal, .folder, .bot, .looks, .settings, .shield], id: \.self) { glyph in
                            VStack(spacing: 6) {
                                CapsaGlyph(icon: glyph, style: model.look.icons, size: 22, layout: style.layout)
                                    .foregroundStyle(style.ink)
                                if style.layout == .roadster {
                                    CapsaGlyph(icon: glyph, style: model.look.icons, size: 13, layout: .roadster)
                                        .foregroundStyle(style.secondary)
                                } else if style.layout.usesDuotoneIcons {
                                    CapsaGlyph(icon: glyph, style: model.look.icons, size: 24, layout: style.layout, framed: true)
                                        .foregroundStyle(style.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(style.terminal.opacity(0.65), in: .rect(cornerRadius: style.controlRadius))
                            .overlay(RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.border.opacity(0.65), lineWidth: 1))
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private func reset(_ scope: WorkspaceLook.ResetScope) -> some View {
        let type = scope == .typography
        let label = type ? "Reset type" : "Reset Look"
        return Button(InterfaceLanguage.text(label) + "…") { [weak model] in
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
        .lineLimit(1).minimumScaleFactor(0.8)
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

    private var ansiColors: some View {
        let enabled = Binding(get: { model.look.ansiPalette != nil }, set: { useCustom in
            model.look.ansiPalette = useCustom ? presetANSIPalette : nil
        })
        return VStack(alignment: .leading, spacing: 10) {
            Toggle("Custom ANSI colours", isOn: enabled)
            if let entries = model.look.ansiPalette {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8), spacing: 4) {
                    ForEach(entries.indices, id: \.self) { index in
                        Button { ansiIndex = index } label: {
                            RoundedRectangle(cornerRadius: style.controlRadius).fill(Color(hex: entries[index]))
                                .frame(height: 19)
                                .overlay {
                                    RoundedRectangle(cornerRadius: style.controlRadius)
                                        .strokeBorder(index == ansiIndex ? style.focus : style.border, lineWidth: 1)
                                }
                        }
                        .buttonStyle(.plain).surfaceFocusRing(style)
                        .accessibilityLabel("ANSI colour \(index)")
                        .accessibilityAddTraits(index == ansiIndex ? .isSelected : [])
                    }
                }
                color("ANSI colour \(ansiIndex)", Binding(get: { model.look.ansiPalette?[ansiIndex] ?? presetANSIPalette[ansiIndex] },
                                                         set: { model.look.ansiPalette?[ansiIndex] = $0 }))
            }
        }
    }

    private var spaceAccent: some View {
        let id = model.activeSpaceID
        let name = model.activeSpace.definition.name
        return VStack(alignment: .leading, spacing: 10) {
            Toggle("Accent for \(name)", isOn: Binding(get: { model.look.spaceAccents?[id] != nil }, set: { enabled in
                updateSpaceAccent(enabled ? model.look.accent : nil, id: id)
            }))
            if model.look.spaceAccents?[id] != nil {
                color("Space accent", Binding(get: { model.look.spaceAccents?[id] ?? model.look.accent },
                                              set: { updateSpaceAccent($0, id: id) }))
            }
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

    private func presetName(_ preset: LookPreset, selected: Bool) -> some View {
        Text(preset.name)
            .font(style.surfaceFont(size: 12.5, weight: selected ? .semibold : .regular))
            .lineLimit(1)
    }

    private var activeLabel: some View {
        Text(InterfaceLanguage.text("Active")).font(style.surfaceFont(size: 11.5)).foregroundStyle(style.secondary)
    }

    private func presetButton(_ preset: LookPreset) -> some View {
        let selected = model.look.preset == preset
        let preview = WorkspaceLook(preset)
        let onSilo = style.chrome == .siloRegister
        let siloColors = SiloColors(style.siloTheme)
        return Button { model.selectLook(preset) } label: {
            HStack(spacing: 9) {
                RoundedRectangle(cornerRadius: style.controlRadius)
                    .fill(Color(hex: preview.background))
                    .frame(width: 30, height: 22)
                    .overlay {
                        RoundedRectangle(cornerRadius: style.instrumentRadius).fill(Color(hex: preview.accent)).frame(width: 12, height: 3)
                    }
                    .overlay(RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.border, lineWidth: 1))
                // The screen's monospace runs wider, so on the CRT "Active" sits under the name, which then keeps
                // its whole width in the narrow drawer at the minimum window.
                if style.onCRT {
                    VStack(alignment: .leading, spacing: 3) {
                        presetName(preset, selected: selected)
                        if selected { activeLabel }
                    }
                    Spacer(minLength: 0)
                } else {
                    presetName(preset, selected: selected)
                    Spacer()
                    if selected { activeLabel }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 50)
            .background(
                selected
                    ? (style.onCRT ? SeveranceDossierPalette.card : onSilo ? siloColors.bandFill : style.sidebar)
                    : (style.onCRT ? SeveranceDossierPalette.body : onSilo ? siloColors.panel : .clear),
                in: .rect(cornerRadius: style.controlRadius)
            )
            .modifier(PilotRegisterCard(style: style, selected: selected))
            .overlay(alignment: .leading) {
                if selected && onSilo {
                    Rectangle().fill(siloColors.ink.opacity(0.9)).frame(width: 2).accessibilityHidden(true)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(
                    style.chrome == .pilotHUD ? .clear : selected && style.onCRT ? SeveranceDossierPalette.ink
                        : style.onCRT ? SeveranceDossierPalette.divider
                        : onSilo ? siloColors.rule.opacity(selected ? 0.85 : 0.42)
                        : style.border,
                    lineWidth: 1
                )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).surfaceFocusRing(style)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func color(_ label: String, _ hex: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(style.surfaceFont(size: 12.5, weight: .medium))
            HStack(spacing: 8) {
                Button {
                    model.expandedLookColor = model.expandedLookColor == label ? nil : label
                } label: {
                    RoundedRectangle(cornerRadius: style.controlRadius)
                        .fill(Color(hex: hex.wrappedValue))
                        .frame(width: 28, height: 28)
                        .overlay(RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.border, lineWidth: 1))
                }
                .buttonStyle(.plain).surfaceFocusRing(style)
                .accessibilityLabel("Pick \(label.lowercased())")
                .accessibilityValue(model.expandedLookColor == label ? "Expanded" : "Collapsed")

                HexField(label: label, hex: hex)
            }
            .padding(.horizontal, 5)
            .frame(height: 38)
            .overlay(RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.border, lineWidth: 1))
            if model.expandedLookColor == label {
                SpectrumPicker(hex: hex, style: style)
            }
        }
    }

    private func contrast(_ label: String, ratio: Double) -> some View {
        let value = ratio.formatted(.number.precision(.fractionLength(2)))
        let passes = ratio >= 4.5
        return Text("\(label) contrast \(value):1 · \(passes ? "AA" : "Below AA")")
            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
            .foregroundStyle(passes ? style.ink : style.alert)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(style.sidebar, in: .rect(cornerRadius: style.controlRadius))
    }

    private func slider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>,
                        step: Double = 1, multiplier: Double = 1, suffix: String) -> some View {
        let formatted = "\(Int((value.wrappedValue * multiplier).rounded()))\(suffix)"
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(style.uiFont(size: 12.5, weight: .medium))
                Spacer()
                Text(formatted)
                    .font(style.monoFont(size: 11.5))
                    .foregroundStyle(style.secondary)
            }
            WorkspaceSlider(label: label, value: value, range: range, step: step, valueText: formatted, style: style)
        }
    }
}

private struct HexField: View {
    let label: String
    @Binding var hex: String
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(label, text: $draft)
            .labelsHidden()
            .font(.system(size: 13, design: .monospaced))
            .textFieldStyle(.plain)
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
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geometry in
                let marker: CGFloat = 11
                let width = max(0, geometry.size.width - marker)
                let height = max(0, geometry.size.height - marker)
                ZStack(alignment: .topLeading) {
                    LinearGradient(colors: [.white, Color(hue: hue, saturation: 1, brightness: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                    RoundedRectangle(cornerRadius: radius == 0 ? 0 : 1)
                        .strokeBorder(.white, lineWidth: 2)
                        .overlay {
                            RoundedRectangle(cornerRadius: radius == 0 ? 0 : 1)
                                .inset(by: 2).strokeBorder(.black, lineWidth: 1)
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
