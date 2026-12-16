import AppKit
import Carbon.HIToolbox
import ForeloopCore
import SwiftUI

struct SpacePairPicker: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @FocusState private var focus: String?
    @State private var selected: String?

    private var choices: [SpaceRuntime] { model.spaces.filter { $0.id != model.activeSpaceID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DialogHeader(InterfaceLanguage.format("Open Space Beside %@", model.activeSpace.definition.name), icon: .columns, onClose: { model.closeSheet() })
            ScrollViewReader { proxy in
                WorkspaceScroll {
                    VStack(spacing: 0) {
                        ForEach(choices) { space in
                            Button {
                                model.showSpaceBeside(space.id)
                            } label: {
                                HStack(spacing: Gap.inside) {
                                    SpaceMark(spaceID: space.id, size: style.glyphs.control, iconStyle: style.look.icons)
                                    Text(verbatim: space.definition.name).font(style.uiFont(.text, weight: .medium))
                                    Spacer(minLength: Gap.close)
                                    Text(verbatim: space.terminalStatus.label).font(style.uiFont(.label)).foregroundStyle(style.secondary)
                                }
                            }
                            .buttonStyle(WorkspaceRowStyle(selected: selected == space.id))
                            .focused($focus, equals: space.id)
                            .keyboardShortcut(selected == space.id ? .defaultAction : nil)
                            .accessibilityAddTraits(selected == space.id ? .isSelected : [])
                            .id(space.id)
                        }
                    }
                    .padding(.vertical, Gap.close)
                }
                .onChange(of: selected) { _, id in if let id { proxy.scrollTo(id) } }
            }
            .frame(maxHeight: min(SheetHeight.short, CGFloat(choices.count) * Height.row + Gap.close * 2))
            WorkspaceRule(.frame)
            HStack {
                Spacer()
                WorkspaceButton("Cancel", role: .quiet) { model.closeSheet() }.keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, style.gaps.group).frame(height: Height.header)
        }
        .foregroundStyle(style.ink)
        .background(style.sheetGround)
        .frame(width: style.grid.confirm)
        .onAppear { selected = choices.first?.id; focus = selected }
        .onChange(of: focus) { _, id in if let id { selected = id } }
        .background {
            SpacePickerKeys { key in
                guard model.workspaceSheet == .spacePairPicker, model.confirmation == nil,
                      let index = choices.firstIndex(where: { $0.id == selected }) ?? choices.indices.first else { return false }
                switch key {
                case .confirm: model.showSpaceBeside(choices[index].id)
                case .up, .down:
                    selected = choices[max(0, min(choices.count - 1, index + (key == .down ? 1 : -1)))].id
                    focus = selected
                }
                return true
            }
        }
    }
}

/// ModalMarker may transfer focus to the hosting view. The picker still owns its unmodified selection keys in its window.
private struct SpacePickerKeys: NSViewRepresentable {
    enum Key { case up, down, confirm }
    let handle: (Key) -> Bool

    func makeNSView(context: Context) -> KeyView { KeyView() }
    func updateNSView(_ view: KeyView, context: Context) { view.handle = handle }
    static func dismantleNSView(_ view: KeyView, coordinator: ()) { view.stop() }

    final class KeyView: NSView {
        var handle: ((Key) -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, event.window === window, window.isKeyWindow,
                      event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty else { return event }
                let key: Key
                switch Int(event.keyCode) {
                case kVK_DownArrow: key = .down
                case kVK_UpArrow: key = .up
                case kVK_Return, kVK_ANSI_KeypadEnter: key = .confirm
                default: return event
                }
                return self.handle?(key) == true ? nil : event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
