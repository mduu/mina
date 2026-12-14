import Foundation
import MinaCore

/// The sidebar's lists and groups as one sequence of rows, as the sidebar shows them: the lists without a group, then
/// each group's title row followed by its lists. Moving a row with the list's own reordering (`onMove`) is turned
/// into what it means here.
public enum SidebarEntry: Hashable, Sendable {
    case list(ItemID, group: ItemID?)
    case group(ItemID)
    /// The hint in an empty group (or in the empty part without a group); it does not move.
    case empty(group: ItemID?)

    public var id: String {
        switch self {
        case .list(let id, _): "list:\(id.rawValue)"
        case .group(let id): "group:\(id.rawValue)"
        case .empty(let group): "empty:\(group?.rawValue ?? "")"
        }
    }

    /// The rows for `groups` (in order) and `lists` (in order).
    public static func rows(groups: [ListGroup], lists: [TaskList]) -> [SidebarEntry] {
        let known = Set(groups.map(\.id))
        let ungrouped = lists.filter { $0.group.map { !known.contains($0) } ?? true }
        var rows: [SidebarEntry] =
            ungrouped.isEmpty ? [.empty(group: nil)] : ungrouped.map { .list($0.id, group: nil) }
        for group in groups {
            rows.append(.group(group.id))
            let members = lists.filter { $0.group == group.id }
            rows += members.isEmpty ? [.empty(group: group.id)] : members.map { .list($0.id, group: group.id) }
        }
        return rows
    }
}

/// What moving a sidebar row does.
public enum SidebarMove: Equatable, Sendable {
    /// Put the group at this index among the groups without it.
    case placeGroup(ItemID, Int)
    /// Put the lists into the group (nil: no group) at this index among its lists, counting the moving ones where
    /// they are (as `ListSidebarActions.placeLists` takes it).
    case placeLists([ItemID], ItemID?, Int)

    /// The move for rows at `source` dropped before the row at `destination` (as `onMove` reports it). A group goes
    /// only between groups: dropped among another group's lists, it goes to the nearer end of that group. A list goes
    /// into the group whose title is above the drop point.
    public static func resolve(_ rows: [SidebarEntry], source: IndexSet, destination: Int) -> SidebarMove? {
        guard let first = source.first, rows.indices.contains(first) else { return nil }
        switch rows[first] {
        case .group(let id):
            return groupMove(id, rows: rows, from: first, destination: destination)
        case .list:
            let ids = source.compactMap { index -> ItemID? in
                if case .list(let id, _) = rows[index] { id } else { nil }
            }
            let above = rows[..<min(destination, rows.count)].lastIndex {
                if case .group = $0 { true } else { false }
            }
            let group: ItemID? = above.flatMap { if case .group(let id) = rows[$0] { id } else { nil } }
            let start = above.map { $0 + 1 } ?? 0
            let index = rows[start..<max(start, min(destination, rows.count))].filter {
                if case .list = $0 { true } else { false }
            }.count
            return .placeLists(ids, group, index)
        case .empty:
            return nil
        }
    }

    private static func groupMove(_ id: ItemID, rows: [SidebarEntry], from: Int, destination: Int) -> SidebarMove? {
        let groupRows = rows.indices.filter { if case .group = rows[$0] { true } else { false } }
        // The group boundary nearest to the drop point: a group's title, or the end of the rows.
        let boundaries = groupRows + [rows.count]
        guard let nearest = boundaries.min(by: { abs($0 - destination) < abs($1 - destination) }) else { return nil }
        let before = groupRows.filter { $0 < nearest && $0 != from }.count
        let current = groupRows.filter { $0 < from }.count
        return before == current ? nil : .placeGroup(id, before)
    }
}
