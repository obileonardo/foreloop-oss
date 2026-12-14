import Foundation

/// Visible Space positions and keyboard focus are independent. Resizing or swapping never changes the focused Space.
public struct SpacePair: Codable, Equatable, Sendable {
    public private(set) var left: String
    public private(set) var right: String
    public private(set) var focused: String
    public private(set) var leftFraction: Double

    public init?(left: String, right: String) {
        guard left != right, !left.isEmpty, !right.isEmpty else { return nil }
        self.left = left
        self.right = right
        focused = left
        leftFraction = 0.60
    }

    public func contains(_ id: String) -> Bool { id == left || id == right }

    public var isValid: Bool {
        !left.isEmpty && !right.isEmpty && left != right && contains(focused) && (0.35...0.65).contains(leftFraction)
    }

    public mutating func select(_ id: String) {
        guard !id.isEmpty else { return }
        if !contains(id) {
            if focused == left { left = id } else { right = id }
        }
        focused = id
    }

    /// Choosing the visible partner focuses it. A new partner takes the seat opposite the focused Space.
    public mutating func openBeside(_ id: String) {
        guard !id.isEmpty else { return }
        if contains(id) { focused = id }
        else if focused == left { right = id }
        else { left = id }
    }

    public mutating func swapSides() { (left, right) = (right, left) }

    public mutating func resize(to fraction: Double) {
        if fraction.isFinite { leftFraction = max(0.35, min(0.65, fraction)) }
    }

    /// Each terminal keeps at least 208 points where the window has room. Below 416 points they share the space.
    public func displayedFraction(width: Double) -> Double {
        guard width > 0 else { return 0.5 }
        let minimum = min(0.5, 208 / width)
        return max(minimum, min(1 - minimum, leftFraction))
    }
}
