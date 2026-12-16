import AppKit
import ForeloopCore
import SwiftUI

/// The command palette (#66, D-052, canon `FL-PALETTE-11`): one quick picker for every Space, layout, Silo theme,
/// Look, Project and menu command, drawn in the layout's own modal (D-036). With nothing typed it lists them in
/// groups, Spaces first with the current one selected; typing lists the matches alone, best first, so Return runs
/// the best one. Tools in the header opens the same list at its commands, two abreast under the menu each sits in, so
/// nothing there is nested and everything is one click away. It opens and closes without motion, as an action taken
/// from the keyboard many times a day should. Arrows move, Return runs the selected row, Escape closes, and the
/// terminal gets its focus back.
struct CommandPaletteView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @Environment(\.severanceProgramSize) private var programSize
    @State private var query = ""
    @State private var selectedID: PaletteItem.ID?
    @State private var kind: PaletteItem.Kind?
    @FocusState private var focused: Bool

    private static let prompt = "Type a Space, layout, Look, project or command"

    private struct Group: Identifiable {
        let title: String
        let items: [PaletteItem]
        var id: String { title }
    }

    private var entries: [PaletteEntry] { PaletteCatalog.entries(for: model) }
    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// Commands alone stand two abreast: the heading above already names their menu.
    private var columns: Int { kind == .command && !isSearching ? 2 : 1 }

    /// What is listed, in order and under its headings. Typing searches everything, whatever is being browsed.
    private var groups: [Group] {
        let entries = entries
        if isSearching { return [Group(title: "", items: PaletteSearch.results(entries.map(\.item), query: query))] }
        guard kind == .command else {
            return PaletteSearch.sections(PaletteSearch.results(entries.map(\.item).filter { kind == nil || $0.kind == kind }, query: ""))
                .map { Group(title: kind == nil ? $0.kind.group : "", items: $0.items) }
        }
        var menus: [String] = []
        var items: [String: [PaletteItem]] = [:]
        for entry in entries where entry.item.kind == .command {
            if items[entry.menu] == nil { menus.append(entry.menu) }
            items[entry.menu, default: []].append(entry.item)
        }
        return menus.map { Group(title: $0, items: items[$0] ?? []) }
    }

    private var results: [PaletteItem] { groups.flatMap(\.items) }
    /// The list as it is drawn, so the arrow keys move the way the eye does.
    private var lines: [[PaletteItem]] { groups.flatMap { group in Self.lines(group.items, columns) } }

    private static func lines(_ items: [PaletteItem], _ columns: Int) -> [[PaletteItem]] {
        stride(from: 0, to: items.count, by: columns).map { Array(items[$0..<min($0 + columns, items.count)]) }
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            if !isSearching {
                WorkspaceRule()
                filters
            }
            WorkspaceRule(.frame)
            list
            WorkspaceRule(.frame)
            HStack(spacing: Gap.inside) {
                Spacer(minLength: 0)
                WorkspaceButton(results.first { $0.id == selectedID }?.kind.verb ?? "Run", role: .primary) { run(selectedID) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selectedID == nil)
            }
            .padding(.horizontal, style.gaps.group)
            .frame(height: Height.header)
        }
        .foregroundStyle(style.ink)
        .background(style.sheetGround)
        .frame(width: min(style.grid.editor, programSize?.width ?? .infinity), height: min(SheetHeight.tall, programSize?.height ?? .infinity))
        .onAppear {
            kind = model.paletteKind
            choose()
            focused = true
        }
        .onChange(of: kind) { _, _ in choose(); focused = true }
        .onChange(of: query) { _, _ in
            choose()
            announce(results.first, priority: .medium)
        }
        .onExitCommand(perform: close)
        // Escape closes the palette even in the moment before its search field takes focus, as a quick Command-K,
        // Escape needs: the window answers a cancel key whatever has focus.
        .background {
            Button(InterfaceLanguage.text("Close Command Palette"), action: close)
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .frame(width: 0, height: 0)
                .focusable(false)
                .accessibilityHidden(true)
        }
    }

    private var searchBar: some View {
        HStack(spacing: Gap.inside) {
            CapsaGlyph(icon: .search, size: style.glyphs.header).foregroundStyle(style.secondary)
            // The prompt is drawn here, in the layout's own quiet ink (Roadster's red, D-043): macOS draws a text
            // field's own prompt in its grey whatever colour it is given. VoiceOver hears it as the field's hint.
            // In Roadster the prompt and the query share the car's one red (D-043), so they part by weight as its
            // labels and values do: the prompt regular, what you type semibold (Elvis's pick, 7 Dec 2026).
            TextField("", text: $query)
                .textFieldStyle(.plain)
                .font(style.uiFont(.title, weight: style.chrome == .pilotHUD ? .semibold : .regular))
                // Centred, then raised half a point: macOS sets a plain field's line that much above centre (measured
                // in the captures), so typing replaces the prompt without the line moving. The field's reported
                // baseline is not where it draws, so baseline alignment lands a point low.
                .overlay(alignment: .leading) {
                    if query.isEmpty {
                        Text(verbatim: InterfaceLanguage.text(Self.prompt)).font(style.uiFont(.title)).foregroundStyle(style.secondary)
                            .lineLimit(1).offset(y: -0.5).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .focused($focused)
                .accessibilityLabel(InterfaceLanguage.text("Command Palette"))
                .accessibilityHint(InterfaceLanguage.text(Self.prompt))
                .accessibilityIdentifier("command-palette-search")
                .onSubmit { run(selectedID) }
                .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                    move(down: press.key == .upArrow ? -1 : 1)
                    return .handled
                }
                .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
                    guard columns > 1 else { return .ignored }
                    move(across: press.key == .leftArrow ? -1 : 1)
                    return .handled
                }
            // Severance's program bar above has its own.
            if !style.onCRT { WorkspaceIconButton(icon: .close, label: "Close Command Palette", action: close) }
        }
        .padding(.leading, style.gaps.group).padding(.trailing, style.onCRT ? style.gaps.group : Gap.inside)
        .frame(height: Height.header)
    }

    private var filters: some View {
        let all: [WorkspaceChoice<PaletteItem.Kind?>] = [.init(value: nil, title: InterfaceLanguage.text("All"))]
        return WorkspaceTabs(label: "Show", selection: $kind, options: all + PaletteItem.Kind.allCases.map { .init(value: $0, title: InterfaceLanguage.text($0.group)) })
            .padding(.horizontal, Gap.close).frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var list: some View {
        let groups = groups
        let icons = Dictionary(entries.compactMap { entry in entry.icon.map { (entry.item.id, $0) } },
                               uniquingKeysWith: { first, _ in first })
        if groups.allSatisfy(\.items.isEmpty) {
            WorkspaceEmpty(icon: .search, title: "No matches", message: "Try fewer letters or another name.") { EmptyView() }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                WorkspaceScroll {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(groups) { group in
                            if !group.title.isEmpty {
                                SectionHeader(group.title).padding(.horizontal, Gap.inside)
                                    .padding(.top, group.id == groups.first?.id ? Gap.tight : style.gaps.group)
                            }
                            ForEach(Self.lines(group.items, columns), id: \.first?.id) { line in
                                HStack(spacing: Gap.close) {
                                    ForEach(line) { item in row(item, icon: icons[item.id]) }
                                    if line.count < columns { Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
                                }
                            }
                        }
                    }
                    .padding(Gap.close)
                }
                .onChange(of: selectedID) { _, id in if let id { proxy.scrollTo(id) } }
            }
        }
    }

    private func row(_ item: PaletteItem, icon: WorkspaceIcon?) -> some View {
        PaletteRow(item: item, selected: item.id == selectedID, short: columns > 1, style: style, commandIcon: icon) { run(item.id) }
            .id(item.id)
    }

    private func close() { model.closeSheet() }

    private func choose() { selectedID = PaletteSearch.initialSelection(in: results, query: query) }

    private func run(_ id: PaletteItem.ID?) {
        guard let id, let entry = entries.first(where: { $0.item.id == id }) else { return }
        let page = model.pageBehind
        model.workspaceSheet = nil
        // Once the palette has gone, so a command that opens its own sheet, panel or confirmation opens over the
        // window rather than over the palette.
        DispatchQueue.main.async {
            entry.run()
            model.keepPage(page)
        }
    }

    private func move(down step: Int) {
        let lines = lines
        guard let line = lines.firstIndex(where: { $0.contains { $0.id == selectedID } }),
              let column = lines[line].firstIndex(where: { $0.id == selectedID }) else { return select(lines.first?.first) }
        let next = lines[min(max(line + step, 0), lines.count - 1)]
        select(next[min(column, next.count - 1)])
    }

    private func move(across step: Int) {
        let results = results
        let id = PaletteSearch.move(from: selectedID, by: step, in: results)
        select(results.first { $0.id == id })
    }

    private func select(_ item: PaletteItem?) {
        selectedID = item?.id
        announce(item, priority: .high)
    }

    /// Keyboard focus stays in the search field, so VoiceOver hears the selected row from an announcement, posted
    /// on the window as VoiceOver listens for them (#79).
    private func announce(_ item: PaletteItem?, priority: NSAccessibilityPriorityLevel) {
        guard let item, NSWorkspace.shared.isVoiceOverEnabled, let window = NSApp.keyWindow ?? NSApp.mainWindow else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: "\(item.title), \(InterfaceLanguage.text(item.kind.noun))",
            .priority: priority.rawValue,
        ])
    }
}

private struct PaletteRow: View {
    let item: PaletteItem
    let selected: Bool
    /// One line, where the heading above already says what the second would.
    let short: Bool
    let style: WorkspaceStyle
    let commandIcon: WorkspaceIcon?
    let run: () -> Void
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovered = false

    var body: some View {
        Button(action: run) {
            HStack(spacing: Gap.inside) {
                glyph
                    .frame(width: style.glyphs.header, height: style.glyphs.header)
                    .foregroundStyle(selected ? style.ink : style.secondary)
                // Title over a quiet second line, as in the Raycast picker the canon is drawn from.
                VStack(alignment: .leading, spacing: Gap.hair) {
                    Text(verbatim: item.title).font(style.uiFont(.text, weight: .medium)).lineLimit(1)
                    if !short, !item.detail.isEmpty {
                        Text(verbatim: item.detail).font(style.uiFont(.label)).foregroundStyle(style.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
                Spacer(minLength: Gap.close)
                if item.isCurrent { CapsaGlyph(icon: .done, size: style.glyphs.inline).foregroundStyle(style.secondary) }
                if !item.shortcut.isEmpty {
                    Text(verbatim: item.shortcut).font(style.monoFont(.label)).foregroundStyle(style.secondary)
                }
            }
            .padding(.horizontal, Gap.inside)
            .frame(height: short ? Height.row : Height.header)
            .frame(maxWidth: .infinity)
            .background { if selected || hovered { (selected ? style.selectTint : style.plateHover).clipShape(.rect(cornerRadius: style.controlRadius)) } }
            .overlay { selectionMark }
            .contentShape(Rectangle())
        }
        .buttonStyle(WorkspaceBareStyle())
        .onHover { hovered = $0 }
        .help(short ? item.detail : "")
        .accessibilityLabel("\(item.title), \(InterfaceLanguage.text(item.kind.noun))")
        .accessibilityValue([item.detail.replacingOccurrences(of: " \u{00B7} ", with: ", "), item.isCurrent ? InterfaceLanguage.text("Active") : ""]
            .filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityHint(InterfaceLanguage.text(item.kind.verb) + (item.shortcut.isEmpty ? "" : ". \(item.shortcut)"))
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
                Rectangle().strokeBorder(style.focus, lineWidth: contrast == .increased ? LineWeight.strong : LineWeight.frame)
            case .severanceHousing:
                RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.ink, lineWidth: width)
            case .controlPanel:
                RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.focus, lineWidth: width)
            }
        }
    }

    @ViewBuilder private var glyph: some View {
        if let space = PaletteCatalog.spaceID(of: item) {
            SpaceMark(spaceID: space, size: style.glyphs.control, iconStyle: style.look.icons)
        } else {
            CapsaGlyph(icon: icon, size: style.glyphs.control)
        }
    }

    private var icon: WorkspaceIcon {
        switch item.kind {
        case .space: .layers
        case .layout: .presets
        case .look: .looks
        case .project: .folder
        case .command: commandIcon ?? .command
        }
    }
}
