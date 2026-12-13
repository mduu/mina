import Testing

@testable import MinaCore

struct ManualOrderTests {
    let a = ItemID.random()
    let b = ItemID.random()
    let c = ItemID.random()

    func apply(_ items: [(id: ItemID, order: String?)], _ changes: [ItemID: String]) -> [ItemID] {
        items.map { ($0.id, changes[$0.id] ?? $0.order ?? "") }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// Regression: dragging a list down landed one place too far (the drop index counts the dragged list).
    @Test func dropIndexWithoutTheDraggedItems() {
        let d = ItemID.random()
        let items: [(id: ItemID, order: String?)] = [(a, "a0"), (b, "a1"), (c, "a2"), (d, "a3")]
        // A dropped between C and D: SwiftUI reports 3.
        let position = ManualOrder.index(3, among: items.map(\.id), moving: [a])
        #expect(position == 2)
        #expect(apply(items, ManualOrder.reordered(items, moving: [a], to: position)) == [b, c, a, d])
        // From another section nothing is subtracted; upwards neither.
        #expect(ManualOrder.index(1, among: items.map(\.id), moving: [ItemID.random()]) == 1)
        #expect(ManualOrder.index(0, among: items.map(\.id), moving: [d]) == 0)
    }

    @Test func moveToTheFrontAndBetween() {
        let items: [(id: ItemID, order: String?)] = [(a, "a0"), (b, "a1"), (c, "a2")]
        let front = ManualOrder.reordered(items, moving: [c], to: 0)
        #expect(front.keys.map { $0 } == [c])
        #expect(apply(items, front) == [c, a, b])
        let middle = ManualOrder.reordered(items, moving: [a], to: 1)
        #expect(apply(items, middle) == [b, a, c])
    }

    @Test func itemsWithoutOrderAreNumbered() {
        let items: [(id: ItemID, order: String?)] = [(a, nil), (b, nil), (c, nil)]
        let changes = ManualOrder.reordered(items, moving: [c], to: 0)
        #expect(changes.count == 3)
        #expect(apply(items, changes) == [c, a, b])
    }

    @Test func comingFromAnotherGroup() {
        let items: [(id: ItemID, order: String?)] = [(a, "a0"), (b, "a1")]
        let changes = ManualOrder.reordered(items, moving: [c], to: 1)
        #expect(apply(items + [(c, nil)], changes) == [a, c, b])
    }
}
