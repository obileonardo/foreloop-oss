import Carbon.HIToolbox
import ForeloopCore
import SwiftUI

struct TabPreview: Equatable {
    let space: String
    let tab: UUID
    var highlighted: UUID?
    var keyboard: Bool { highlighted != nil }
}

extension PilotModel {
    func dismissTabPreview() {
        tabPreviewTask?.cancel()
        tabPreviewTask = nil
        if tabPreview != nil { tabPreview = nil }
    }

    func previewTab(_ tab: UUID, in space: SpaceRuntime, keyboard: Bool) {
        guard canChangeSpacePair, terminalIsFree, space.draggingPane == nil,
              isVisibleSpace(space.id), let entry = space.tabs.first(where: { $0.id == tab }) else { return }
        tabPreviewTask?.cancel()
        previewReturnPane = keyboard ? activeSpace.activePane?.id : nil
        tabPreview = TabPreview(space: space.id, tab: tab, highlighted: keyboard ? entry.selectedPaneID : nil)
    }

    /// Consume only the chooser's navigation keys. AppKit can otherwise send
    /// an arrow or Return to the live PTY while SwiftUI transfers focus.
    func handleTabPreviewKey(_ event: NSEvent) -> Bool {
        guard let preview = tabPreview, let selected = preview.highlighted else { return false }
        guard let space = spaces.first(where: { $0.id == preview.space }),
              let ids = space.tabs.first(where: { $0.id == preview.tab })?.layout.paneIDs,
              let i = ids.firstIndex(of: selected) else {
            dismissTabPreview()
            return true
        }
        let plain = event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift])
        switch plain ? Int(event.keyCode) : -1 {
        case kVK_Escape: dismissTabPreview()
        case kVK_UpArrow: tabPreview?.highlighted = ids[max(i - 1, 0)]
        case kVK_DownArrow: tabPreview?.highlighted = ids[min(i + 1, ids.count - 1)]
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space:
            selectPreviewPane(selected, tab: preview.tab, in: space)
        default:
            previewReturnPane = nil
            dismissTabPreview()
            return false
        }
        return true
    }

    func hoverTab(_ tab: UUID, in space: SpaceRuntime, inside: Bool, overPreview: Bool = false) {
        guard tabPreview?.keyboard != true else { return }
        tabPreviewTask?.cancel()
        if inside && overPreview { return }
        tabPreviewTask = Task { [weak self, weak space] in
            // Bridge the small gap between the tab strip and the preview.
            do { try await Task.sleep(for: .milliseconds(inside ? 320 : 180)) }
            catch { return }
            guard let self, let space else { return }
            if inside {
                guard NSEvent.pressedMouseButtons == 0 else { return }
                previewTab(tab, in: space, keyboard: false)
            } else if tabPreview?.tab == tab {
                dismissTabPreview()
            }
        }
    }
}

struct TabAnchorKey: PreferenceKey {
    static var defaultValue: [UUID: Anchor<CGRect>] { [:] }
    static func reduce(value: inout [UUID: Anchor<CGRect>], nextValue: () -> [UUID: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, last in last })
    }
}

extension View {
    func tabPreview(_ tab: TerminalTab, in space: SpaceRuntime, model: PilotModel) -> some View {
        anchorPreference(key: TabAnchorKey.self, value: .bounds) { [tab.id: $0] }
            .onHover { model.hoverTab(tab.id, in: space, inside: $0) }
            .onKeyPress(.downArrow) {
                model.previewTab(tab.id, in: space, keyboard: true)
                return .handled
            }
            .accessibilityHint(InterfaceLanguage.text("Press Down Arrow to show panes."))
            .accessibilityAction(named: Text(InterfaceLanguage.text("Show panes"))) {
                model.previewTab(tab.id, in: space, keyboard: true)
            }
            .onDisappear {
                if model.tabPreview?.tab == tab.id { model.dismissTabPreview() }
            }
    }
}

struct TabPanePreview: View {
    @ObservedObject var space: SpaceRuntime
    let model: PilotModel
    let preview: TabPreview
    let style: WorkspaceStyle
    let anchor: CGRect
    let size: CGSize
    @FocusState private var focused: UUID?

    var body: some View {
        if let index = space.tabs.firstIndex(where: { $0.id == preview.tab }) {
            let tab = space.tabs[index]
            let ids = tab.layout.paneIDs
            let width = min(344, size.width - 24)
            let height = CGFloat(min(6, ids.count)) * 46 + 36
            let x = max(12, min(size.width - width - 12, anchor.minX))
            let y = min(size.height - height - 12, anchor.maxY + 5)
            VStack(spacing: 0) {
                HStack(spacing: Gap.close) {
                    Text(verbatim: space.definition.name)
                    Text(InterfaceLanguage.format("Tab %@", String(index + 1))).foregroundStyle(style.secondary)
                    Spacer()
                    Text(ids.count == 1 ? "1 pane" : "\(ids.count) panes")
                        .foregroundStyle(style.secondary)
                }
                .font(style.uiFont(.text, weight: .semibold))
                .padding(.horizontal, Gap.inside).frame(height: 35)
                .background(style.consoleReadout)
                WorkspaceRule(.frame)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(ids.enumerated()), id: \.element) { position, id in
                            if let pane = space.panes.first(where: { $0.id == id }) {
                                let folder = space.folderLabel(for: id, among: ids)
                                let status = space.paneStatus(pane)
                                Button { model.selectPreviewPane(id, tab: tab.id, in: space) } label: {
                                    HStack(spacing: Gap.inside) {
                                        Text("\(position + 1)").monospacedDigit().foregroundStyle(style.secondary)
                                        VStack(alignment: .leading, spacing: Gap.hair) {
                                            Text(verbatim: folder).font(style.uiFont(.text, weight: .medium))
                                            Text(verbatim: (pane.currentDirectory as NSString).abbreviatingWithTildeInPath)
                                                .foregroundStyle(style.secondary)
                                        }
                                        .lineLimit(1).truncationMode(.middle)
                                        Spacer(minLength: 0)
                                        Text(status).fixedSize().foregroundStyle(style.secondary)
                                    }
                                    .font(style.uiFont(.label))
                                    .padding(.horizontal, Gap.inside).frame(height: 46)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(PreviewRowStyle(style: style, selected: id == (preview.highlighted ?? tab.selectedPaneID)))
                                .focused($focused, equals: id)
                                .accessibilityLabel(InterfaceLanguage.format("Pane %@", String(position + 1)) + ", " + folder + ", " + status)
                                .accessibilityValue(Text(verbatim: pane.currentDirectory))
                                .accessibilityAddTraits(id == (preview.highlighted ?? tab.selectedPaneID) ? .isSelected : [])
                            }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .frame(width: width, height: height)
            .foregroundStyle(style.ink)
            .background(style.elevated, in: .rect(cornerRadius: style.controlRadius))
            .overlay(RoundedRectangle(cornerRadius: style.controlRadius).strokeBorder(style.rim).allowsHitTesting(false))
            .onHover { model.hoverTab(tab.id, in: space, inside: $0, overPreview: true) }
            .onChange(of: preview.highlighted, initial: true) { _, next in
                if let next { focused = next }
            }
            .offset(x: x, y: y)
        }
    }
}

private struct PreviewRowStyle: ButtonStyle {
    let style: WorkspaceStyle
    let selected: Bool
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(style.focus.opacity(configuration.isPressed ? Light.low : hovered ? Light.soft : selected ? Light.faint : 0))
            .overlay(alignment: .leading) {
                if selected { Rectangle().fill(style.focus).frame(width: 2) }
            }
            .onHover { hovered = $0 }
    }
}
