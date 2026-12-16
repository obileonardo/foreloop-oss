import AppKit
import ForeloopCore
import SwiftUI

private struct ModalAvailableSizeKey: EnvironmentKey {
    static let defaultValue: CGSize? = nil
}

extension EnvironmentValues {
    /// Available space for a hanging modal sheet when drawn outside Severance's tube.
    var modalAvailableSize: CGSize? {
        get { self[ModalAvailableSizeKey.self] }
        set { self[ModalAvailableSizeKey.self] = newValue }
    }
}

/// Foreloop draws its dialogs in the owning window. Severance displays them inside the tube (#121).
/// Other layouts hang the sheet below the title bar with their own frame and dimming treatment (D-036).
struct WorkspaceModal<Content: View>: View {
    let style: WorkspaceStyle
    var topInset: CGFloat = 0
    var severanceChrome = SeveranceModalChrome()
    /// False for what opens from the keyboard many times a day.
    var moves = true
    /// Confirmations centre in every layout rather than hanging from the top.
    var centered = false
    @ViewBuilder let content: Content

    var body: some View {
        if style.onCRT {
            SeveranceProgramPage {
                content.modalFrame(style, severanceChrome: severanceChrome)
                    .arrives(.window, moves: moves)
                    .background(ModalMarker())
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(.isModal)
            }
        } else {
            hangingSheet
        }
    }

    private var hangingSheet: some View {
        GeometryReader { geometry in
            let available = CGSize(
                width: max(320, geometry.size.width - style.gaps.group * 2),
                height: max(200, geometry.size.height - topInset - Gap.inside - style.gaps.group)
            )
            ZStack(alignment: centered || style.chrome == .pilotHUD ? .center : .top) {
                Rectangle()
                    .fill(style.chrome == .pilotHUD ? PilotMetrics.scrim(style) : Color.black.opacity(style.isDark ? Light.mid : Light.low))
                    .contentShape(Rectangle())
                    .onTapGesture {}
                    .accessibilityHidden(true)
                content
                    .environment(\.modalAvailableSize, available)
                    // A sheet window had its own background behind any pane that draws none; the modal's frame brings
                    // the layout's, so the terminal never shows through.
                    .modalFrame(style)
                    .arrives(.window, moves: moves)
                    .background(ModalMarker())
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(.isModal)
                    .padding(.top, topInset + Gap.inside)
                    .padding(.horizontal, style.gaps.group)
                    .padding(.bottom, style.gaps.group)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

extension View {
    /// An inactive program or part of the housing remains mounted, while Tab and VoiceOver stay in the dialog.
    @ViewBuilder func behindWorkspaceModal(_ covered: Bool) -> some View {
        if #available(macOS 15, *) {
            disabled(covered).accessibilityHidden(true, isEnabled: covered)
        } else {
            disabled(covered).accessibilityElement(children: .contain).accessibilityHidden(covered)
        }
    }

    /// Shows `content` as a modal over this view while `isPresented` is true: a confirmation inside a sheet, say.
    func workspaceModal<Modal: View>(isPresented: Bool, style: WorkspaceStyle,
                                      @ViewBuilder content: () -> Modal) -> some View {
        let modal = content()
        return behindWorkspaceModal(isPresented)
            .opacity(style.onCRT && isPresented ? 0 : 1)
            .overlay {
                if isPresented { WorkspaceModal(style: style) { modal } }
            }
    }
}

/// The modals each window is showing, topmost last. The shortcut monitor and the probes ask it, as they once asked
/// `attachedSheet`.
@MainActor
enum ModalRegistry {
    fileprivate static var shown: [ObjectIdentifier: [WeakMarker]] = [:]

    fileprivate static var pendingFocus: [ObjectIdentifier: () -> Void] = [:]

    /// SwiftUI can publish the closed state before it unmounts the final native marker.
    static func afterClosing(in window: NSWindow?, perform action: @escaping () -> Void) {
        if let window, isShowing(in: window) {
            pendingFocus[ObjectIdentifier(window)] = action
        } else {
            action()
        }
    }

    fileprivate struct WeakMarker { weak var view: NSView? }

    fileprivate static func markers(in window: NSWindow) -> [NSView] {
        shown[ObjectIdentifier(window)]?.compactMap(\.view).filter { $0.window === window } ?? []
    }

    static func isShowing(in window: NSWindow) -> Bool { !markers(in: window).isEmpty }

    /// The topmost modal's frame, in the window's coordinates.
    static func frame(in window: NSWindow) -> NSRect? {
        markers(in: window).last.map { $0.convert($0.bounds, to: nil) }
    }
}

extension NSWindow {
    /// The window's system sheet (an open or save panel), or the window itself while Foreloop draws a modal in it.
    @MainActor var openModal: NSWindow? { attachedSheet ?? (ModalRegistry.isShowing(in: self) ? self : nil) }
}

/// Marks the modal in its window for as long as it is on screen, and takes keyboard focus off whatever lies behind it
/// (the terminal, usually), so a key typed while it is open never reaches what it covers.
private struct ModalMarker: NSViewRepresentable {
    func makeNSView(context: Context) -> MarkerView { MarkerView() }
    func updateNSView(_ nsView: MarkerView, context: Context) {}

    final class MarkerView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            guard let window, window !== newWindow else { return }
            let key = ObjectIdentifier(window)
            let wasFront = ModalRegistry.markers(in: window).last === self
            ModalRegistry.shown[key]?.removeAll { $0.view == nil || $0.view === self }
            if ModalRegistry.shown[key]?.isEmpty == true {
                ModalRegistry.shown.removeValue(forKey: key)
                if let restore = ModalRegistry.pendingFocus.removeValue(forKey: key) {
                    DispatchQueue.main.async { [weak window] in
                        if let window, !ModalRegistry.isShowing(in: window) { restore() }
                    }
                }
            }
            if wasFront {
                // The underlying editor has kept its state. Once SwiftUI reenables it, return keys to its field.
                DispatchQueue.main.async { [weak window] in
                    guard let window, let parent = ModalRegistry.markers(in: window).last as? MarkerView else { return }
                    parent.takeFocus()
                }
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            let key = ObjectIdentifier(window)
            ModalRegistry.shown[key] = (ModalRegistry.shown[key] ?? []).filter { $0.view != nil && $0.view !== self }
                + [ModalRegistry.WeakMarker(view: self)]
            // After layout, so the modal has its frame and its own field may have taken focus.
            DispatchQueue.main.async { [weak self] in self?.takeFocus() }
        }

        private func takeFocus() {
            guard let window, ModalRegistry.markers(in: window).last === self else { return }
            let modal = convert(bounds, to: nil)
            var responder = window.firstResponder as? NSView
            // A field's editor stands in for its field.
            if let editor = responder as? NSTextView, editor.isFieldEditor, let field = editor.delegate as? NSView {
                responder = field
            }
            if let responder, responder !== window.contentView, modal.contains(responder.convert(responder.bounds, to: nil)) {
                return
            }
            // As a sheet window did: its first text field, top to bottom and left to right, takes the keys.
            if let field = textFields(in: window.contentView).filter({ modal.contains($0.convert($0.bounds, to: nil)) })
                .min(by: { first, second in
                    let a = first.convert(first.bounds, to: nil), b = second.convert(second.bounds, to: nil)
                    return a.maxY != b.maxY ? a.maxY > b.maxY : a.minX < b.minX
                }) {
                window.makeFirstResponder(field)
            } else {
                window.makeFirstResponder(window.contentView)
            }
        }

        private func textFields(in view: NSView?) -> [NSTextField] {
            guard let view, !view.isHiddenOrHasHiddenAncestor else { return [] }
            let own = (view as? NSTextField).flatMap { $0.isEditable && $0.isEnabled ? [$0] : nil } ?? []
            return own + view.subviews.flatMap(textFields)
        }
    }
}


/// Consume a primary click in the owning window outside a transient picker. The
/// marker measures the actual frame, including the CRT title bar and any resize.
/// A drag from the field or a click through a confirmation never dismisses it.
struct PickerBackdrop: NSViewRepresentable {
    enum Placement { case overWindow, behindLayoutList }
    var placement: Placement = .overWindow
    let dismiss: () -> Void

    func makeNSView(context: Context) -> Shield { Shield() }
    func updateNSView(_ view: Shield, context: Context) {
        view.placement = placement
        view.dismiss = dismiss
    }

    static func dismantleNSView(_ view: Shield, coordinator: ()) { view.stop() }

    /// AppKit can route the release to the CRT scroll view after hitting its
    /// field editor. Keep both halves of an outside click in this window.
    final class Shield: NSView {
        var placement: Placement = .overWindow
        var dismiss: (() -> Void)?
        private var monitor: Any?
        private weak var pressed: NSView?
        private var tracking = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) {
                [weak self] event in
                guard let self, let window = self.window, event.window === window else { return event }
                return self.consume(event, in: window) ? nil : event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            tracking = false
            pressed = nil
        }

        private func outside(_ point: NSPoint, in window: NSWindow) -> NSView? {
            let markers = ModalRegistry.markers(in: window)
            guard window.attachedSheet == nil else { return nil }
            let panel: NSView
            switch placement {
            case .overWindow:
                guard markers.count == 1, let modal = markers.first,
                      bounds.contains(convert(point, from: nil)) else { return nil }
                panel = modal
            case .behindLayoutList:
                guard markers.isEmpty, let content = window.contentView,
                      content.bounds.contains(content.convert(point, from: nil)) else { return nil }
                panel = self
            }
            let frame = panel.convert(panel.bounds, to: nil)
            return !frame.isEmpty && !frame.contains(point) ? panel : nil
        }

        private func consume(_ event: NSEvent, in window: NSWindow) -> Bool {
            switch event.type {
            case .leftMouseDown:
                pressed = outside(event.locationInWindow, in: window)
                tracking = pressed != nil
                return tracking
            case .leftMouseDragged:
                pressed = nil
                return tracking
            case .leftMouseUp where tracking:
                tracking = false
                defer { pressed = nil }
                if let pressed, pressed === outside(event.locationInWindow, in: window) { dismiss?() }
                return true
            default:
                return false
            }
        }
    }
}
