import Foundation

/// Bounded LIFO stack of snapshots for undo. The oldest entries are dropped past `limit`.
public struct UndoStack<Element: Sendable>: Sendable {
    public let limit: Int
    private var items: [Element] = []

    public init(limit: Int = 50) { self.limit = max(1, limit) }

    public var isEmpty: Bool { items.isEmpty }
    public var count: Int { items.count }

    public mutating func push(_ element: Element) {
        items.append(element)
        if items.count > limit { items.removeFirst(items.count - limit) }
    }

    public mutating func pop() -> Element? { items.popLast() }

    public mutating func clear() { items.removeAll() }
}
