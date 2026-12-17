/// Which tile is open in the dashboard's overlay, if any, and what that means
/// for the samplers behind it.
///
/// A detail view's per-process lists, ports and so on only run while it is on
/// screen. Every change to the overlay therefore reports a `Change`: the item
/// whose work should stop and the item whose work should start. Keeping that in
/// one pure type means the rule "one overlay at a time, and never a sampler left
/// running" is tested rather than spread over view closures.
public struct OverlayState<Item: Hashable>: Equatable {
    public struct Change: Equatable {
        public let stop: Item?
        public let start: Item?
        public init(stop: Item?, start: Item?) { self.stop = stop; self.start = start }
        public var isEmpty: Bool { stop == nil && start == nil }
    }

    public private(set) var current: Item?

    public init() {}

    /// Shows `item`. Whatever was open is replaced, not stacked.
    public mutating func open(_ item: Item) -> Change {
        guard current != item else { return Change(stop: nil, start: nil) }
        let old = current
        current = item
        return Change(stop: old, start: item)
    }

    /// Closes the overlay. Also what hiding the dashboard window does.
    public mutating func close() -> Change {
        guard let old = current else { return Change(stop: nil, start: nil) }
        current = nil
        return Change(stop: old, start: nil)
    }

    /// Moves to the item after the current one in `items`, wrapping at the end.
    /// Does nothing while closed or with no items; if the open item is no longer
    /// in the list (a tile was hidden meanwhile) it goes to the first.
    public mutating func openNext(in items: [Item]) -> Change { move(in: items, by: 1) }

    /// Moves to the item before the current one, wrapping at the start.
    public mutating func openPrevious(in items: [Item]) -> Change { move(in: items, by: -1) }

    private mutating func move(in items: [Item], by step: Int) -> Change {
        guard let current, let first = items.first else { return Change(stop: nil, start: nil) }
        guard let index = items.firstIndex(of: current) else { return open(first) }
        return open(items[(index + step + items.count) % items.count])
    }
}
