import AppKit
import ForeloopCore
import SwiftUI

/// The command palette (#66, D-052, canon `FL-PALETTE-11`): one quick picker for every Space, layout, Silo theme,
/// Look, Project and menu command, drawn in the layout's own modal (D-036). With nothing typed it lists them in
/// groups, Spaces first with the current one selected; typing lists the matches alone, best first, so Return runs
/// the best one. It opens and closes without motion, as an action taken from the keyboard many times a day should.
/// Arrows move, Return runs the selected row, Escape closes, and the terminal gets its focus back.
struct CommandPaletteView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @Environment(\.severanceProgramSize) private var programSize
    @Environment(\.severanceModalExpanded) private var modalExpanded
    @Environment(\.openWindow) private var openWindow
    @State private var query = ""
    @State private var selectedID: PaletteItem.ID?
    @FocusState private var focused: Bool

    private static let prompt = "Type a Space, layout, Look, project or command"

    private var entries: [PaletteEntry] { PaletteCatalog.entries(for: model) { openWindow(id: "remote-hosts") } }
    private var results: [PaletteItem] { PaletteSearch.results(entries.map(\.item), query: query) }
    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        let entries = entries
        let results = PaletteSearch.results(entries.map(\.item), query: query)
        let icons = Dictionary(entries.compactMap { entry in entry.icon.map { (entry.item.id, $0) } },
                               uniquingKeysWith: { first, _ in first })
        VStack(spacing: 0) {
            if style.onCRT {
                HStack(spacing: 8) {
                    Text("ENTER SYSTEM COMMAND")
                        .font(SeveranceFace.font(11.5))
                        .tracking(1.1)
                        .foregroundStyle(Color(hex: SeverancePalette.secondary))
                    Spacer(minLength: 8)
                    Text("SYS://FORELOOP")
                        .font(SeveranceFace.font(10.5))
                        .tracking(0.85)
                        .foregroundStyle(Color(hex: SeverancePalette.line))
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 2)
                .accessibilityHidden(true)
            }
            HStack(spacing: 12) {
                CapsaGlyph(icon: style.layout.hasCustomIcons ? .search : .layers, style: style.look.icons,
                           size: style.layout.hasCustomIcons ? 24 : 16, framed: true)
                    .foregroundStyle(style.secondary)
                // The prompt is drawn here, in the layout's own quiet ink (Roadster's red, D-043): macOS draws a text
                // field's own prompt in its grey whatever colour it is given. VoiceOver hears it as the field's hint.
                // In Roadster the prompt and the query share the car's one red (D-043), so they part by weight as its
                // labels and values do: the prompt regular, what you type semibold (Elvis's pick, 7 Dec 2026).
                TextField("", text: $query)
                    .textFieldStyle(.plain)
                    .font(style.uiFont(size: 16, weight: style.chrome == .pilotHUD ? .semibold : .regular))
                    // Centred, then raised half a point: macOS sets a plain field's line that much above centre (measured
                    // in the captures), so typing replaces the prompt without the line moving. The field's reported
                    // baseline is not where it draws, so baseline alignment lands a point low.
                    .overlay(alignment: .leading) {
                        if query.isEmpty {
                            Text(Self.prompt).font(style.uiFont(size: 16)).foregroundStyle(style.secondary)
                                .lineLimit(1).offset(y: -0.5).allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .focused($focused)
                    .accessibilityLabel(InterfaceLanguage.text("Command Palette"))
                    .accessibilityHint(Self.prompt)
                    .accessibilityIdentifier("command-palette-search")
                    .onSubmit { run(selectedID) }
                    .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                        move(press.key == .upArrow ? -1 : 1)
                        return .handled
                    }
                if !style.onCRT {
                    WorkspaceIconButton(icon: .close, label: "Close Command Palette", style: style, size: 26) {
                        model.workspaceSheet = nil
                    }
                }
            }
            .padding(.horizontal, 20)
            .frame(height: 56)
            SurfaceRule(style: style)
            if results.isEmpty {
                Text(InterfaceLanguage.text("No matches")).font(style.uiFont(size: 13)).foregroundStyle(style.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            if isSearching {
                                ForEach(results) { row($0, icon: icons[$0.id]) }
                            } else {
                                ForEach(Array(PaletteSearch.sections(results).enumerated()), id: \.element.kind) { index, section in
                                    Text(section.kind.group)
                                        .font(style.uiFont(size: 11, weight: .semibold))
                                        .foregroundStyle(style.secondary)
                                        .padding(.horizontal, 12)
                                        .padding(.top, index == 0 ? 4 : 14)
                                        .padding(.bottom, 5)
                                        .accessibilityAddTraits(.isHeader)
                                    ForEach(section.items) { row($0, icon: icons[$0.id]) }
                                }
                            }
                        }
                        .padding(12)
                    }
                    .onChange(of: selectedID) { _, id in if let id { proxy.scrollTo(id) } }
                }
            }
            SurfaceRule(style: style)
            HStack(spacing: 12) {
                if style.onCRT {
                    HStack(spacing: 14) {
                        severanceKeyLegend(key: "UP/DN", action: "MOVE")
                        severanceKeyLegend(key: "RET", action: "EXEC")
                        severanceKeyLegend(key: "ESC", action: "EXIT")
                    }
                    .accessibilityHidden(true)
                }
                Spacer()
                ReturnHint(verb: results.first { $0.id == selectedID }?.kind.verb ?? "Run", style: style) { run(selectedID) }
                    .disabled(selectedID == nil)
            }
            .padding(.horizontal, 20)
            .frame(height: 46)
        }
        .foregroundStyle(style.ink)
        .background(style.onCRT ? SeveranceDossierPalette.body : style.sidebar)
        .frame(
            width: min(style.onCRT ? (modalExpanded ? 940 : 760) : 740,
                       max(300, programSize?.width ?? (style.onCRT ? (modalExpanded ? 940 : 760) : 740))),
            height: min(style.onCRT && modalExpanded ? 620 : 480,
                        max(220, programSize?.height ?? (style.onCRT && modalExpanded ? 620 : 480)))
        )
        .onAppear {
            selectedID = PaletteSearch.initialSelection(in: results, query: query)
            focused = true
        }
        .onChange(of: query) { _, query in
            let results = self.results
            selectedID = PaletteSearch.initialSelection(in: results, query: query)
            announce(results.first, priority: .medium)
        }
        .onExitCommand { model.workspaceSheet = nil }
        // Escape closes the palette even in the moment before its search field takes focus, as a quick Command-K,
        // Escape needs: the window answers a cancel key whatever has focus.
        .background {
            Button("Close Command Palette") { model.workspaceSheet = nil }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .frame(width: 0, height: 0)
                .focusable(false)
                .accessibilityHidden(true)
        }
    }

    private func severanceKeyLegend(key: String, action: String) -> some View {
        HStack(spacing: 4) {
            Text(key)
                .font(SeveranceFace.font(10))
                .tracking(0.6)
                .foregroundStyle(Color(hex: SeverancePalette.dialog))
                .padding(.horizontal, 4)
                .frame(height: 16)
                .background(Color(hex: SeverancePalette.dialogBar))
            Text(action)
                .font(SeveranceFace.font(10))
                .tracking(0.75)
                .foregroundStyle(Color(hex: SeverancePalette.secondary))
        }
    }

    private func row(_ item: PaletteItem, icon: WorkspaceIcon?) -> some View {
        PaletteRow(item: item, selected: item.id == selectedID, style: style, commandIcon: icon) { run(item.id) }
            .id(item.id)
    }

    private func run(_ id: PaletteItem.ID?) {
        guard let id, let entry = entries.first(where: { $0.item.id == id }) else { return }
        model.workspaceSheet = nil
        // Once the palette has gone, so a command that opens its own sheet, panel or confirmation opens over the
        // window rather than over the palette.
        DispatchQueue.main.async { entry.run() }
    }

    private func move(_ delta: Int) {
        let results = results
        selectedID = PaletteSearch.move(from: selectedID, by: delta, in: results)
        announce(results.first { $0.id == selectedID }, priority: .high)
    }

    /// Keyboard focus stays in the search field, so VoiceOver hears the selected row from an announcement, posted
    /// on the window as VoiceOver listens for them (#79).
    private func announce(_ item: PaletteItem?, priority: NSAccessibilityPriorityLevel) {
        guard let item, NSWorkspace.shared.isVoiceOverEnabled, let window = NSApp.keyWindow ?? NSApp.mainWindow else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: "\(item.title), \(item.kind.noun)",
            .priority: priority.rawValue,
        ])
    }
}

private struct PaletteRow: View {
    let item: PaletteItem
    let selected: Bool
    let style: WorkspaceStyle
    let commandIcon: WorkspaceIcon?
    let run: () -> Void
    @Environment(\.colorSchemeContrast) private var contrast

    private var glyphSize: CGFloat { style.chrome == .pilotHUD ? 18 : 24 }

    var body: some View {
        Button(action: run) {
            HStack(spacing: 9) {
                glyph
                    .frame(width: glyphSize, height: glyphSize)
                    .foregroundStyle(selected ? style.focus : style.secondary)
                // Title over a quiet second line, as in the Raycast picker the canon is drawn from.
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(style.uiFont(size: 13, weight: .medium)).lineLimit(1)
                    if !item.detail.isEmpty {
                        Text(item.detail).font(style.uiFont(size: 11.5)).foregroundStyle(style.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
                Spacer(minLength: 12)
                if item.isCurrent {
                    CapsaGlyph(icon: .done, style: style.look.icons, size: 13).foregroundStyle(style.secondary)
                }
                Text(item.shortcut).font(style.monoFont(size: 11)).foregroundStyle(style.secondary)
                    .frame(minWidth: 24, alignment: .trailing)
            }
            .padding(.horizontal, 12)
            .frame(height: 56)
            .background(selected ? style.elevated : .clear, in: .rect(cornerRadius: style.controlRadius))
            .overlay { selectionMark }
            .workstationRegister(style, selected: selected)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).surfaceFocusRing(style)
        .accessibilityLabel("\(item.title), \(item.kind.noun)")
        .accessibilityValue([item.detail.replacingOccurrences(of: " \u{00B7} ", with: ", "), item.isCurrent ? "current" : ""]
            .filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityHint(item.shortcut.isEmpty ? item.kind.verb : "\(item.kind.verb). \(item.shortcut)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// The selected row wears its layout's own selection mark (Elvis's pick, 7 Dec 2026), since the fill alone measured
    /// 1.02 to 1.35:1 against the list: Silo's drive selection (D-042), Roadster's ACTIVE border (D-043), a line in
    /// Severance's ink, the colour of its selected bins (its focus colour stays for focus rings), and a line in the
    /// Workstation's focus colour. Heavier with Increase Contrast. It changes at once: rows move under the arrow keys.
    @ViewBuilder private var selectionMark: some View {
        if selected {
            let width: CGFloat = contrast == .increased ? 2 : 1
            switch style.chrome {
            case .siloRegister:
                Color.clear.siloSelectionOutline(true, color: SiloColors(style.siloTheme).select)
            case .pilotHUD:
                Rectangle().strokeBorder(style.focus, lineWidth: contrast == .increased ? 2 : 1.5)
            case .severanceHousing:
                RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.ink, lineWidth: width)
            case .controlPanel:
                RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.focus, lineWidth: width)
            }
        }
    }

    @ViewBuilder private var glyph: some View {
        if let space = PaletteCatalog.spaceID(of: item) {
            SpaceMark(spaceID: space, size: 18, iconStyle: style.look.icons, framed: true)
        } else {
            CapsaGlyph(icon: icon, style: style.look.icons, size: glyphSize, framed: true)
        }
    }

    private var icon: WorkspaceIcon {
        switch item.kind {
        case .space, .layout: .presets
        case .look: .looks
        case .project: .folder
        case .command: style.layout.hasCustomIcons ? commandIcon ?? .command : .command
        }
    }
}

/// The footer's one action: what Return does to the selected row, with the Return key drawn beside it (canon
/// `FL-PALETTE-11`). Return reaches it from anywhere in the palette; VoiceOver hears the action alone.
private struct ReturnHint: View {
    let verb: String
    let style: WorkspaceStyle
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(verb).font(style.uiFont(size: 12, weight: .medium))
                Text("\u{21B5}")
                    .font(style.monoFont(size: 11))
                    .foregroundStyle(style.secondary)
                    .frame(width: 20, height: 18)
                    .overlay(RoundedRectangle(cornerRadius: style.indicatorRadius).strokeBorder(style.border))
            }
            .padding(.leading, 10)
            .padding(.trailing, 5)
            .frame(height: 28)
            .background(style.elevated, in: .rect(cornerRadius: style.controlRadius))
            .overlay(RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.border))
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).surfaceFocusRing(style)
        .keyboardShortcut(.defaultAction)
        .accessibilityLabel(verb)
    }
}
