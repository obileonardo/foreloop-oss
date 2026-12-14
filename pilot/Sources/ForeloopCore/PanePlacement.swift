import Foundation

/// Coordinates are local to the grid, with the origin at the top left.
package enum PanePlacement: String, CaseIterable, Sendable {
    case left = "Move Left"
    case right = "Move Right"
    case above = "Move Above"
    case below = "Move Below"
    case swap = "Swap"

    package static func at(_ point: CGPoint, in frame: CGRect) -> Self? {
        guard frame.width > 0, frame.height > 0, frame.contains(point) else { return nil }
        let x = (point.x - frame.midX) / frame.width
        let y = (point.y - frame.midY) / frame.height
        if max(abs(x), abs(y)) < 0.22 { return .swap }
        if abs(x) >= abs(y) { return x < 0 ? .left : .right }
        return y < 0 ? .above : .below
    }
}

package enum PaneDirectory {
    /// Use only enough parent components to distinguish folders with the same name.
    /// Position numbers still distinguish two panes in exactly the same folder.
    package static func label(_ path: String, among paths: [String]) -> String {
        let parts = path.split(separator: "/")
        guard !parts.isEmpty else { return "/" }
        let peers = paths.map { $0.split(separator: "/") }.filter { $0 != parts }
        var depth = 1
        // Keep long identical suffixes compact. A position number is always visible.
        while peers.contains(where: { $0.suffix(depth) == parts.suffix(depth) }) {
            if depth == min(parts.count, 3) { return String(parts.last ?? "/") }
            depth += 1
        }
        return parts.suffix(depth).joined(separator: "/")
    }
}
