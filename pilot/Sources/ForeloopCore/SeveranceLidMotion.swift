import Foundation

/// Project a lid onto the actual upper edge of its bin. A rotated plate's bounding
/// rectangle loses the height difference between its two hinges.
package struct SeveranceLidPlacement {
    package let origin: CGPoint
    package let width: CGFloat
    package let angle: Double

    package init?(corners: [CGPoint], visibleWidth: CGFloat) {
        guard corners.count == 2 else { return nil }
        let (left, right) = corners[0].x < corners[1].x ? (corners[0], corners[1]) : (corners[1], corners[0])
        // Allow half a point of pixel alignment at either edge, but never
        // float a lid over a partially scrolled bin.
        guard left.x >= -0.5, right.x <= visibleWidth + 0.5, left.x < right.x else { return nil }
        origin = left
        width = hypot(right.x - left.x, right.y - left.y)
        angle = atan2(right.y - left.y, right.x - left.x)
    }
}

/// Geometry shared by the two mirrored doors. Keep the blades on the flat
/// side of each 2 pt corner, including at the bottom of a closing stroke.
package struct SeveranceLidBlade {
    package static let hingeInset: CGFloat = 2.5
    package static let thickness: CGFloat = 3.6
    package static let stroke: CGFloat = 1.25
    package static let height: CGFloat = 26
    package let dx: CGFloat
    package let dy: CGFloat

    package init(open: Double, riser: Double) {
        let progress = min(1, max(0, riser))
        let rise = 17.4 + (Self.height - 17.4) * progress
        // Preserve the 18 pt resting blade. At full intake the flare still
        // leaves clearance for an adjacent lid on the 10 pt inter-bin gap.
        let reach = 4.5 + 3.5 * progress
        let length = hypot(reach, rise)
        let angle = min(1, max(0, open)) * (.pi - atan2(rise, reach))
        dx = length * cos(angle)
        dy = length * sin(angle)
    }
}

/// How a bin's lid stands in Severance's Bins Space bar, from Elvis's lid studies L1 and L2 (#98, 7 Dec 2026).
public enum SeveranceLidState: Equatable, Sendable {
    /// No lid: a Space out of sight that needs nothing.
    case hidden
    /// The selected Space, waiting for a prompt.
    case open
    /// The selected Space while its agent works on a prompt the person sent.
    case shut
    /// A Space out of sight that needs the person: its lid flaps this many times every five seconds, two for an
    /// approval and one for a question, the rhythm of D-046.
    case flapping(Int)

    public static func of(selected: Bool, working: Bool, attention: SpaceAttention?) -> Self {
        if selected { return working ? .shut : .open }
        switch attention {
        case .approval: return .flapping(2)
        case .question: return .flapping(1)
        case .finished, nil: return .hidden
        }
    }

    public var flaps: Int {
        if case .flapping(let beats) = self { beats } else { 0 }
    }
}

/// The studies' timings in seconds. A lid opens on the strong ease-out and closes on the strong ease-in-out; a sent
/// prompt falls on the strong ease-in-out.
public enum SeveranceLidTiming {
    public static let open = 0.18
    /// Longer hold so a flap reads at real window sizes (D-060, #105).
    public static let hold = 0.60
    public static let close = 0.20
    /// Between an approval's two flaps.
    public static let gap = 0.12
    public static let period = 5.0
    /// A sent prompt's fall into the open lid, then the lid closing behind it: 300 ms in all.
    public static let fall = 0.16
    public static let shut = 0.14
    /// The lid opening again when the turn ends.
    public static let reopen = 0.18
    /// Reduce Motion's stand-in for the fall: the plate lights for this long.
    public static let flash = 0.16

    /// How long one cycle's flaps take.
    public static func busy(_ flaps: Int) -> Double {
        Double(flaps) * (open + hold + close) + Double(max(0, flaps - 1)) * gap
    }
}
