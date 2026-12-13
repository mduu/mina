import Foundation
import MinaCore
import MinaStore

/// The user's own order: tasks within a list, groups on the home.
extension MobileModel {
    /// Moves open tasks of a list to `destination` among `tasks` (the open tasks as shown), as `onMove` reports it.
    func placeTasks(_ tasks: [TaskItem], from offsets: IndexSet, to destination: Int) {
        let moving = offsets.map { tasks[$0].id }
        let position = ManualOrder.index(destination, among: tasks.map(\.id), moving: moving)
        let changes = ManualOrder.reordered(tasks.map { ($0.id, $0.order) }, moving: moving, to: position)
        for task in tasks {
            guard let order = changes[task.id] else { continue }
            var updated = task
            updated.order = order
            update(updated)
        }
    }

    /// Puts a group at `index` among the others.
    func placeGroup(_ id: ItemID, at index: Int) {
        let groups = snapshot.groups
        let changes = ManualOrder.reordered(groups.map { ($0.id, $0.order) }, moving: [id], to: index)
        for group in groups {
            guard let order = changes[group.id] else { continue }
            var updated = group
            updated.order = order
            let final = updated
            perform { try await $0.update(final) }
        }
    }
}
