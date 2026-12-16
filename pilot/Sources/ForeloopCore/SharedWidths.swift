import CoreGraphics

/// How a row of choices divides its width.
public enum SharedWidths {
    /// Equal shares while the widest label fits one. Otherwise each label gets what it needs and the rest is divided
    /// evenly. When even that is too much, all give way in proportion.
    public static func fair(wanted: [CGFloat], room: CGFloat) -> [CGFloat] {
        guard let widest = wanted.max() else { return [] }
        let share = room / CGFloat(wanted.count)
        if widest <= share { return wanted.map { _ in share } }
        let total = wanted.reduce(0, +)
        let spare = room - total
        if spare >= 0 { return wanted.map { $0 + spare / CGFloat(wanted.count) } }
        return wanted.map { $0 * room / total }
    }
}
