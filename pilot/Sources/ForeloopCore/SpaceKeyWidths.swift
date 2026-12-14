import Foundation

/// Equal Space keys in the viewport between fixed actions. A negative gap joins Silo's shared rules.
/// When a row overflows, keep a whole number of readable keys visible and scroll the rest.
public struct SpaceKeyWidths: Equatable, Sendable {
    public let cell: Double
    public let scrolls: Bool

    public init(available: Double, count: Int, minimum: Double, gap: Double = 0) {
        let step = max(1, minimum + gap)
        let capacity = max(1, floor((available + gap) / step))
        let visible = min(Double(max(1, count)), capacity)
        cell = max(minimum, (available + gap) / visible - gap)
        scrolls = Double(count) > capacity || available < minimum
    }
}
