import AppKit
import Carbon.HIToolbox
import SwiftUI

struct SpacePairPicker: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @FocusState private var focus: String?
    @State private var selected: String?

    private var choices: [SpaceRuntime] { model.spaces.filter { $0.id != model.activeSpaceID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SurfaceTitle("Open Space Beside \(model.activeSpace.definition.name)", style: style, size: 15)
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
            Divider().overlay(style.border)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(choices) { space in
                            Button {
                                model.showSpaceBeside(space.id)
                            } label: {
                                HStack(spacing: 12) {
                                    SpaceMark(spaceID: space.id, size: 16, iconStyle: style.look.icons)
                                    Text(space.definition.name).font(style.uiFont(size: 13.5, weight: .medium))
                                    Spacer()
                                    Text(space.terminalStatus.label).font(style.uiFont(size: 11.5)).foregroundStyle(style.secondary)
                                }
                                .padding(.horizontal, 14).frame(height: 42)
                                .contentShape(Rectangle())
                                .overlay { Rectangle().strokeBorder(selected == space.id ? style.focus : .clear) }
                            }
                            .buttonStyle(.plain)
                            .focused($focus, equals: space.id)
                            .keyboardShortcut(selected == space.id ? .defaultAction : nil)
                            .accessibilityAddTraits(selected == space.id ? .isSelected : [])
                            .id(space.id)
                        }
                    }.padding(12)
                }
                .onChange(of: selected) { _, id in if let id { proxy.scrollTo(id) } }
            }
            .frame(maxHeight: min(300, CGFloat(choices.count * 46 + 24)))
            Divider().overlay(style.border)
            HStack {
                Spacer()
                Button("Cancel") { model.workspaceSheet = nil }
                    .quietButton(style).keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 16).padding(.vertical, 12)
        }
        .foregroundStyle(style.ink)
        .background(style.onCRT ? SeveranceDossierPalette.body : style.elevated)
        .frame(width: 420)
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
