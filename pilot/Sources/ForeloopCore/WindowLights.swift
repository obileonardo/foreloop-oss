import CoreGraphics

/// Where Foreloop puts the window's traffic lights, and how tall a title bar must be to hold them.
///
/// Foreloop's window has no toolbar, so macOS puts the lights 9 points from its top and left edges, tight in the
/// rounded corner, and every layout's title row sat just as close to the top. Foreloop moves the lights to where macOS
/// itself puts them in a window with a toolbar, measured on macOS 27.2 on 7 Dec 2026: with a unified toolbar the close
/// button is 19 points in from the top and left edges, with a compact one 12 in and 13 down. The compact place is for
/// the compact title bar. Each layout's title row is centred on the lights, wherever they are.
public enum WindowLights {
    /// The close button's left and top edges, in points from the window's top left corner.
    public static func inset(compact: Bool) -> (left: Double, top: Double) {
        compact ? (12, 13) : (19, 19)
    }

    /// The buttons' diameter on macOS 26 and later.
    public static let buttonSize: Double = 14

    /// AppKit can reset the buttons one at a time. Learn the native gap from an evenly spaced group
    /// before moving it, then retain that gap as the window changes size or title-bar density.
    public struct Spacing {
        public private(set) var gap: CGFloat?
        public init() {}

        public mutating func measure(close: CGRect, minimize: CGRect, zoom: CGRect) {
            guard gap == nil, !close.isEmpty, !minimize.isEmpty, !zoom.isEmpty else { return }
            let first = minimize.minX - close.maxX
            let second = zoom.minX - minimize.maxX
            guard first > 0, abs(first - second) < 0.5 else { return }
            gap = first
        }
    }

    /// Reserve only the part of a display cutout that overlaps the full-screen window.
    public static func fullScreenInset(windowTop: CGFloat, screenTop: CGFloat, safeTop: CGFloat) -> CGFloat {
        min(safeTop, max(0, windowTop - (screenTop - safeTop)))
    }

    /// The lights' centre, in points below the window's top edge.
    public static func centre(compact: Bool) -> Double {
        inset(compact: compact).top + buttonSize / 2
    }

    /// The height of a title bar that holds the lights with as much room below them as above.
    public static func bandHeight(compact: Bool) -> Double {
        2 * inset(compact: compact).top + buttonSize
    }
}
