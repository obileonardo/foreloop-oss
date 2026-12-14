import Foundation

/// Approvals asked about one at a time, in the order they came (#75). Nothing in it is dropped: an item that arrives
/// while another is being asked about waits its turn, and leaves only when it is answered.
public struct ApprovalQueue<Item: Identifiable> {
    /// The item being asked about now.
    public private(set) var current: Item?
    /// Items waiting behind it, oldest first.
    public private(set) var waiting: [Item] = []

    public init() {}

    /// Every item not yet answered, the current one first.
    public var all: [Item] { (current.map { [$0] } ?? []) + waiting }

    public mutating func add(_ item: Item) {
        waiting.append(item)
    }

    /// Makes the oldest waiting item current when none is, and returns it; otherwise returns nil.
    public mutating func advance() -> Item? {
        guard current == nil, !waiting.isEmpty else { return nil }
        current = waiting.removeFirst()
        return current
    }

    /// Takes out the item `id`, current or waiting, and returns it; nil when it was already answered.
    public mutating func remove(_ id: Item.ID) -> Item? {
        if let item = current, item.id == id {
            current = nil
            return item
        }
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return nil }
        return waiting.remove(at: index)
    }
}
