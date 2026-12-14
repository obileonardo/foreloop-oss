import Foundation

/// Travel in Space intervals. Only lookup wraps, so the last and first Spaces stay neighbours in flight.
public struct PilotWheelMotion: Equatable, Sendable {
    public let start: Double
    public let destination: Int
    public let began: TimeInterval

    public init(start: Double, destination: Int, began: TimeInterval) {
        self.start = start
        self.destination = destination
        self.began = began
    }

    public static func index(_ slot: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return ((slot % count) + count) % count
    }

    /// Keyboard selection takes the shorter arc. Clicking a visible key uses its actual slot.
    public static func nearest(_ index: Int, from slot: Int, count: Int) -> Int {
        let forward = self.index(index - slot, count: count)
        return slot + (forward > count / 2 ? forward - count : forward)
    }

    public var duration: TimeInterval { 0.32 + min(0.14, max(0, abs(Double(destination) - start) - 1) * 0.05) }

    public func position(at time: TimeInterval) -> Double {
        let progress = min(1, max(0, (time - began) / duration))
        // A short, monotone deceleration. Interrupting the wheel starts again at the displayed position.
        let t = 1 - progress
        return Double(destination) + (start - Double(destination)) * t * t * t
    }
}
