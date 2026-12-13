import Foundation
import MinaCore

/// New `order` values when items are dragged to a new place: lists within a group, groups, tasks within a list.
public enum SidebarOrder {
    /// A drop position as SwiftUI reports it (counting the dragged items where they still are) turned into the index
    /// `reordered` expects (without them).
    public static func index(_ dropIndex: Int, among ids: [ItemID], moving: [ItemID]) -> Int {
        dropIndex - ids.prefix(max(0, dropIndex)).filter { moving.contains($0) }.count
    }

    /// The orders to write when `moving` is put at `index` among `items` (in their current order; `index` counts the
    /// items without the moving ones). Only items whose order changes are returned. Items without an order yet (files
    /// written by hand) get one, so the new place holds.
    public static func reordered(_ items: [(id: ItemID, order: String?)], moving: [ItemID], to index: Int) -> [ItemID:
        String]
    {
        var rest = items.filter { !moving.contains($0.id) }
        let moved = moving.compactMap { id in items.first { $0.id == id } ?? (id, nil) }
        let position = max(0, min(index, rest.count))
        rest.insert(contentsOf: moved, at: position)
        var changes: [ItemID: String] = [:]
        let needsAll = rest.contains { $0.order == nil }
        if needsAll {
            for (item, order) in zip(rest, FractionalIndex.sequence(after: nil, count: rest.count))
            where item.order != order {
                changes[item.id] = order
            }
            return changes
        }
        let before = position > 0 ? rest[position - 1].order : nil
        let afterIndex = position + moved.count
        let after = afterIndex < rest.count ? rest[afterIndex].order : nil
        var lower = before
        for item in moved {
            let order = FractionalIndex.between(lower, after)
            if order != item.order { changes[item.id] = order }
            lower = order
        }
        return changes
    }
}
