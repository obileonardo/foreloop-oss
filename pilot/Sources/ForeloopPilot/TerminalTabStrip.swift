import ForeloopCore
import SwiftUI

// A Space's tabs, the same in every layout: the name you gave, the program or the folder, one press to switch, a double
// click to rename. Tabs share the strip's width and give way together; past that the strip scrolls, keeps the open tab
// in view and lists them all in one menu.

struct TerminalTabStrip: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    @Environment(\.workspaceStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0
    @State private var content: CGFloat = 0
    @State private var viewport: CGFloat = 0
    @State private var renaming: UUID?
    /// The tab the strip last moved to.
    @State private var followed: UUID?
    @State private var anchor = MenuAnchor()

    static let narrowest: CGFloat = 144
    static let widest: CGFloat = 200
    private static let listWidth: CGFloat = 96

    var body: some View {
        let count = CGFloat(max(1, space.tabs.count))
        let room = width - 2 * Gap.close - Height.control - Gap.tight
        let share = (room - (count - 1) * Gap.tight) / count
        let overflows = width > 0 && share < Self.narrowest
        let tabWidth = max(Self.narrowest, min(Self.widest, share))
        HStack(spacing: Gap.tight) {
            if space.tabs.isEmpty {
                Text(verbatim: InterfaceLanguage.text("No session")).font(style.uiFont(.label)).foregroundStyle(style.secondary)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(spacing: Gap.tight) {
                            ForEach(Array(space.tabs.enumerated()), id: \.element.id) { index, tab in
                                TabCell(model: model, space: space, tab: tab, position: index + 1, renaming: $renaming)
                                    .frame(width: tabWidth).id(tab.id)
                            }
                        }
                        // Room for the focus ring and, when scrolling, for the edge fade so the first and last tabs
                        // (including their close button) sit clear of the fade mask.
                        .padding(.vertical, LineWeight.strong + LineWeight.rule)
                        .padding(.horizontal, overflows ? Gap.inside : LineWeight.strong + LineWeight.rule)
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { content = $0 }
                    }
                    .scrollIndicators(.hidden)
                    .scrollDisabled(!overflows)
                    .frame(maxWidth: overflows ? .infinity : count * tabWidth + (count - 1) * Gap.tight + 2 * (LineWeight.strong + LineWeight.rule))
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewport = $0 }
                    .mask { if overflows { edgeFade } else { Rectangle() } }
                    .task(id: Following(tab: space.activeTabID, content: content, viewport: viewport, layout: style.layout)) {
                        // Once the tabs and the strip have both been laid out, or it would scroll to where the tab was.
                        try? await Task.sleep(for: .milliseconds(30))
                        guard !Task.isCancelled, overflows, let id = space.activeTabID else { return }
                        let anchor: UnitPoint = id == space.tabs.last?.id ? .trailing : id == space.tabs.first?.id ? .leading : .center
                        // A change of tab glides. A change of size goes straight there, or the next one would stop it part way.
                        withAnimation(reduceMotion || followed == id ? nil : WorkspaceMotion.move(MotionStep.state)) { proxy.scrollTo(id, anchor: anchor) }
                        followed = id
                    }
                }
            }
            WorkspaceIconButton(icon: .plus, label: "New Tab", shortcut: model.shortcut(.newTab).label) {
                if model.activeSpaceID != space.id { model.selectSpace(id: space.id) }
                model.newTab()
            }
            if overflows { list } else { Spacer(minLength: 0) }
        }
        .padding(.horizontal, Gap.close)
        .frame(height: Height.row)
        .background { TabStripGround() }
        .overlay(alignment: .bottom) { WorkspaceRule(.quiet) }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(InterfaceLanguage.text("Tabs"))
    }

    /// Every tab by name, once they no longer all fit.
    private var list: some View {
        Button {
            anchor.show(space.tabs.enumerated().map { index, tab in
                PickerMenuItem(title: "\(index + 1)  " + space.title(of: tab), selected: tab.id == space.activeTabID) { open(tab.id) }
            }, style: style)
        } label: {
            HStack(spacing: Gap.tight) {
                Text(verbatim: InterfaceLanguage.format("%@ tabs", space.tabs.count.formatted())).monospacedDigit()
                CapsaGlyph(icon: .chevron, size: style.glyphs.inline)
            }
        }
        .buttonStyle(WorkspaceButtonStyle(role: .quiet)).fixedSize()
        .background(MenuAnchorView(anchor: anchor))
        .accessibilityHint(InterfaceLanguage.text("Shows every tab"))
    }

    private func open(_ tab: UUID) {
        if model.activeSpaceID != space.id { model.selectSpace(id: space.id) }
        model.selectTab(tab)
    }

    private var edgeFade: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: Gap.inside)
            Rectangle()
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: Gap.inside)
        }
    }

    private struct Following: Equatable {
        let tab: UUID?
        let content: CGFloat
        let viewport: CGFloat
        let layout: WorkspaceLayout
    }
}

private struct TabCell: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var space: SpaceRuntime
    let tab: TerminalTab
    let position: Int
    @Binding var renaming: UUID?
    @Environment(\.workspaceStyle) private var style
    @State private var hovered = false
    @FocusState private var focused: Bool

    var body: some View {
        let selected = tab.id == space.activeTabID
        let title = space.title(of: tab)
        let state = ControlState(hovered: hovered, focused: focused, selected: selected)
        ZStack {
            if renaming == tab.id {
                SessionNameField(name: tab.name ?? "") { name in
                    if let name { space.renameSession(name, tab: tab.id, pane: nil) }
                    renaming = nil
                    model.restoreAfterSheet()
                }
                .padding(.horizontal, Gap.hair)
            } else {
                HStack(spacing: 0) {
                    Button(action: select) {
                        HStack(spacing: Gap.close) {
                            Text(verbatim: "\(position)").font(style.monoFont(.label)).foregroundStyle(selected ? style.ink : style.secondary)
                            Text(verbatim: title).font(style.uiFont(.label, weight: selected ? .semibold : .medium)).lineLimit(1).truncationMode(.tail)
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, Gap.close)
                        .padding(.trailing, selected || hovered ? 0 : Gap.tight)
                        .frame(height: Height.control)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(WorkspaceBareStyle())
                    .focused($focused)
                    .accessibilityLabel(title)
                    .accessibilityValue(InterfaceLanguage.text("Tab") + " \(position) / \(space.tabs.count)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityAction(named: Text(InterfaceLanguage.text("Rename Tab…"))) { renaming = tab.id }
                    .tabPreview(tab, in: space, model: model)
                    .draggable(tab.id.uuidString)
                    .simultaneousGesture(TapGesture(count: 2).onEnded { renaming = tab.id })
                    .accessibilityAction(named: Text(InterfaceLanguage.text("Close Tab"))) { close() }
                    // Only the tab that shows it gives up room for it, so the others keep theirs for the name.
                    if selected || hovered {
                        WorkspaceIconButton(icon: .close, label: "Close Tab", size: .small, action: close)
                            .accessibilityLabel(InterfaceLanguage.format("Close %@", title))
                            .padding(.trailing, Gap.hair)
                    }
                }
                .foregroundStyle(selected || hovered ? style.ink : style.secondary)
            }
        }
        .frame(height: Height.control)
        .background { TabFace(state: state) }
        .onHover { hovered = $0 }
        .contextMenu {
            Button(InterfaceLanguage.text("Rename Tab…")) { renaming = tab.id }
            Button(InterfaceLanguage.text("Close Tab")) { model.closeTab(tab.id) }
        }
        .dropDestination(for: String.self) { items, _ in
            guard let token = items.first, let source = UUID(uuidString: token) else { return false }
            return space.moveTab(source, to: tab.id)
        }
    }

    private func close() {
        if model.activeSpaceID != space.id { model.selectSpace(id: space.id) }
        model.closeTab(tab.id)
    }

    private func select() {
        if model.activeSpaceID != space.id { model.selectSpace(id: space.id) }
        model.selectTab(tab.id)
    }
}

/// Nothing on the tube: its strip is part of the glass, so no band of another blue cuts across the curve.
struct TabStripGround: View {
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        switch style.chrome {
        case .severanceHousing: Color.clear
        case .siloRegister: style.plate
        case .controlPanel, .pilotHUD: style.consoleReadout
        }
    }
}

/// A tab's or a pane's ground: lit where you are, with the layout's mark under it. The register boxes every cell.
struct TabFace: View {
    let state: ControlState
    @Environment(\.workspaceStyle) private var style

    var body: some View {
        ZStack(alignment: .bottom) {
            if state.selected { style.controlOutline.fill(style.selectTint) } else if state.hovered { style.controlOutline.fill(style.plateHover) }
            if style.chrome == .siloRegister {
                Rectangle().strokeBorder(state.selected ? style.selectMark : style.frameRule, lineWidth: LineWeight.rule)
            } else if state.selected {
                Rectangle().fill(style.selectMark).frame(height: LineWeight.strong)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A name typed where it will stand. Return or leaving the field keeps it, Escape leaves the old one, and an empty name
/// goes back to the folder's.
struct SessionNameField: View {
    @State var name: String
    let done: (String?) -> Void
    @FocusState private var focused: Bool
    @State private var answered = false

    var body: some View {
        WorkspaceField("Name", text: $name, size: .small)
            .focused($focused)
            .onSubmit { answer(name) }
            .onExitCommand { answer(nil) }
            .onChange(of: focused) { _, now in if !now { answer(name) } }
            .onAppear { focused = true }
            .workspaceHelp("Use up to 64 characters. Clear the name to restore the default. Names are saved with your local layout.")
            .accessibilityIdentifier("session.name")
    }

    private func answer(_ text: String?) {
        guard !answered else { return }
        answered = true
        done(text.flatMap { TerminalTab.validName($0) ? $0 : nil })
    }
}

extension SpaceRuntime {
    /// The name you gave a tab, else the program running in it, else the folder it works in.
    func title(of tab: TerminalTab) -> String {
        tab.name ?? programs[tab.selectedPaneID] ?? folderLabel(for: tab.selectedPaneID, among: tabs.map(\.selectedPaneID))
    }
}
