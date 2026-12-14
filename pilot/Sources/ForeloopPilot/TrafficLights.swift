import AppKit
import ForeloopCore

/// Keeps a window's traffic lights where `WindowLights` puts them (macOS's own place in a window with a toolbar).
///
/// macOS lays the title bar out again on a resize, a return from full screen, a key change or a display change, and each
/// time it puts the lights back where a window without a toolbar has them. Every move it makes to the buttons or their
/// title bar is answered in the same pass, so the lights never visibly jump. The title bar's container grows to hold
/// them with as much room below as above; it is transparent, so clicks still reach the layout's controls under it.
/// In full screen AppKit moves these controls to a different window. The workspace then hosts its own group.
@MainActor
final class TrafficLights {
    private static var placements: [ObjectIdentifier: TrafficLights] = [:]

    /// Places the window's lights, in the compact place or the regular one, and keeps them there while it is open.
    static func place(in window: NSWindow, compact: Bool) {
        let key = ObjectIdentifier(window)
        if let placement = placements[key] {
            guard placement.compact != compact else { return }
            placement.compact = compact
            placement.apply()
            return
        }
        let placement = TrafficLights(window: window, compact: compact)
        placements[key] = placement
        placement.apply()
    }

    private weak var window: NSWindow?
    private var compact: Bool
    private var applying = false
    private var spacing = WindowLights.Spacing()
    private var windowObservers: [NSObjectProtocol] = []
    private var viewObservers: [NSObjectProtocol] = []
    private var watched: [ObjectIdentifier] = []

    private init(window: NSWindow, compact: Bool) {
        self.window = window
        self.compact = compact
        let key = ObjectIdentifier(window)
        let names: [Notification.Name] = [
            NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification, NSWindow.didExitFullScreenNotification,
            NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
            NSWindow.didChangeBackingPropertiesNotification, NSWindow.didChangeScreenNotification,
        ]
        for name in names {
            windowObservers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: nil) {
                [weak self] _ in Self.onMain { self?.apply() }
            })
        }
        windowObservers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: nil) { _ in
            Self.onMain { Self.placements[key]?.stop() }
        })
    }

    /// Runs at once on the main thread, in the same pass as the move it answers; AppKit posts these there.
    private nonisolated static func onMain(_ work: @escaping @MainActor () -> Void) {
        if Thread.isMainThread { MainActor.assumeIsolated(work) } else { DispatchQueue.main.async(execute: work) }
    }

    private func stop() {
        (windowObservers + viewObservers).forEach(NotificationCenter.default.removeObserver)
        windowObservers = []
        viewObservers = []
        if let window { Self.placements[ObjectIdentifier(window)] = nil }
    }

    /// The three buttons and the title bar views that hold them, while the window has them and is not full screen.
    private var parts: (buttons: [NSButton], bar: NSView, container: NSView)? {
        guard let window, !window.styleMask.contains(.fullScreen),
              let close = window.standardWindowButton(.closeButton),
              let minimize = window.standardWindowButton(.miniaturizeButton),
              let zoom = window.standardWindowButton(.zoomButton),
              close.window === window, let bar = close.superview, let container = bar.superview,
              container.superview != nil else { return nil }
        return ([close, minimize, zoom], bar, container)
    }

    func apply() {
        guard !applying, let parts, let frameView = parts.container.superview else { return }
        let (buttons, bar, container) = parts
        applying = true
        defer { applying = false }
        watch([container, bar] + buttons)

        spacing.measure(close: buttons[0].frame, minimize: buttons[1].frame, zoom: buttons[2].frame)
        guard let gap = spacing.gap else { return }
        let inset = WindowLights.inset(compact: compact)
        let size = buttons[0].frame.height
        let height = (2 * inset.top + size).rounded()
        var frame = container.frame
        if frame.height != height || frame.width != frameView.bounds.width {
            frame.size = NSSize(width: frameView.bounds.width, height: height)
            frame.origin.y = frameView.isFlipped ? 0 : frameView.bounds.height - height
            container.frame = frame
        }
        if bar.frame != container.bounds { bar.frame = container.bounds }
        // Keep macOS's own spacing between the buttons; only the group moves.
        var left = inset.left
        for button in buttons {
            let origin = NSPoint(x: left,
                                 y: bar.isFlipped ? inset.top : height - inset.top - size)
            if button.frame.origin != origin { button.setFrameOrigin(origin) }
            left += button.frame.width + gap
        }
    }

    /// Hears every move macOS makes to the buttons and their title bar, including views it has replaced since.
    private func watch(_ views: [NSView]) {
        let ids = views.map(ObjectIdentifier.init)
        guard ids != watched else { return }
        viewObservers.forEach(NotificationCenter.default.removeObserver)
        viewObservers = views.map { view in
            view.postsFrameChangedNotifications = true
            return NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: view,
                                                          queue: nil) { [weak self] _ in
                Self.onMain { self?.apply() }
            }
        }
        watched = ids
    }
}
