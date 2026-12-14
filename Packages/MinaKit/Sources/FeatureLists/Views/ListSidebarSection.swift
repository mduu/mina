import DesignSystem
import MinaCore
import SwiftUI

/// Sidebar entries for groups and their lists. Pure: data in, closures out; selection by tag `SidebarItem.list`.
/// Lists and groups move with the list's own reordering (drag a row): a list goes into the group whose title is above
/// where it is dropped (above every group: no group), a group goes before or after another group with its lists.
/// *Move to Group* and *Move Up* / *Move Down* in the context menus do the same. Tasks dropped on a list move into it.
public struct ListSidebarSection: View {
    let groups: [ListGroup]
    let lists: [TaskList]
    let counts: [ItemID: Int]
    let actions: ListSidebarActions

    public init(
        groups: [ListGroup], lists: [TaskList], counts: [ItemID: Int],
        actions: ListSidebarActions = ListSidebarActions()
    ) {
        self.groups = groups
        self.lists = lists
        self.counts = counts
        self.actions = actions
    }

    @Environment(\.minaPalette) private var palette

    public var body: some View {
        let rows = SidebarEntry.rows(groups: groups, lists: lists)
        Section("Lists") {
            // One sequence with the list's own reordering: custom drags in the sidebar did not end cleanly, and no
            // drag started after them.
            ForEach(rows, id: \.id) { entry in
                switch entry {
                case .list(let id, _):
                    if let list = lists.first(where: { $0.id == id }) { row(list) }
                case .group(let id):
                    if let index = groups.firstIndex(where: { $0.id == id }) { groupRow(groups[index], index: index) }
                case .empty(let group):
                    Text(group == nil ? "Drag a list here to take it out of its group" : "Drag a list here")
                        .foregroundStyle(palette.sbText2)
                        .font(.callout)
                        .moveDisabled(true)
                }
            }
            .onMove { source, destination in
                switch SidebarMove.resolve(rows, source: source, destination: destination) {
                case .placeGroup(let id, let index): actions.placeGroup(id, index)
                case .placeLists(let ids, let group, let index): actions.placeLists(ids, group, index)
                case nil: break
                }
            }
        }
    }

    /// A group's title, as a row: drag it to move the group with its lists.
    private func groupRow(_ group: ListGroup, index: Int) -> some View {
        Text(group.title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(palette.sbText2)
            .padding(.top, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contextMenu {
                Button("Group Settings…") { actions.groupSettings(group) }
                Button("Move Up") { actions.placeGroup(group.id, index - 1) }.disabled(index == 0)
                Button("Move Down") { actions.placeGroup(group.id, index + 1) }.disabled(index == groups.count - 1)
                Divider()
                Button("Delete Group…", role: .destructive) { actions.deleteGroup(group) }
            }
            .help("Drag to move the group with its lists before or after another group")
    }

    private func row(_ list: TaskList) -> some View {
        SidebarLabel(list.title, systemImage: "list.bullet")
            .badge(counts[list.id] ?? 0)
            .tag(SidebarItem.list(list.id))
            .dropDestination(for: String.self) { items, _ in
                let tasks = TaskDrag.taskIDs(items)
                guard !tasks.isEmpty else { return false }
                actions.moveTasks(tasks, .list(list.id))
                return true
            }
            .contextMenu {
                Button("List Settings…") { actions.listSettings(list) }
                if !groups.isEmpty {
                    Menu("Move to Group") {
                        ForEach(groups) { target in
                            Button(target.title) { actions.move(list, target.id) }.disabled(list.group == target.id)
                        }
                        Divider()
                        Button("No Group") { actions.move(list, nil) }.disabled(list.group == nil)
                    }
                }
                Divider()
                Button("Delete List…", role: .destructive) { actions.deleteList(list) }
            }
    }

    private func members(of group: ListGroup) -> [TaskList] { lists.filter { $0.group == group.id } }
}

/// What the sidebar's lists and groups do, from the app.
public struct ListSidebarActions {
    public var listSettings: (TaskList) -> Void
    public var groupSettings: (ListGroup) -> Void
    /// Moves a list into a group (nil: no group), at its end.
    public var move: (TaskList, ItemID?) -> Void
    /// Puts lists at an index of a group (nil: no group); the index is the drop position, counting the moving lists.
    public var placeLists: ([ItemID], ItemID?, Int) -> Void
    /// Puts a group at an index among the groups without it.
    public var placeGroup: (ItemID, Int) -> Void
    public var deleteList: (TaskList) -> Void
    public var deleteGroup: (ListGroup) -> Void
    /// Moves dragged tasks into a list.
    public var moveTasks: ([ItemID], ListRef) -> Void

    public init(
        listSettings: @escaping (TaskList) -> Void = { _ in }, groupSettings: @escaping (ListGroup) -> Void = { _ in },
        move: @escaping (TaskList, ItemID?) -> Void = { _, _ in },
        placeLists: @escaping ([ItemID], ItemID?, Int) -> Void = { _, _, _ in },
        placeGroup: @escaping (ItemID, Int) -> Void = { _, _ in }, deleteList: @escaping (TaskList) -> Void = { _ in },
        deleteGroup: @escaping (ListGroup) -> Void = { _ in },
        moveTasks: @escaping ([ItemID], ListRef) -> Void = { _, _ in }
    ) {
        self.listSettings = listSettings
        self.groupSettings = groupSettings
        self.move = move
        self.placeLists = placeLists
        self.placeGroup = placeGroup
        self.deleteList = deleteList
        self.deleteGroup = deleteGroup
        self.moveTasks = moveTasks
    }
}

/// What the sidebar can select.
public enum SidebarItem: Hashable, Sendable {
    case needsYou
    case sessions
    case today
    case scheduled
    case week
    case inbox
    case list(ItemID)
    case knowledge
    case contexts
    case hosts
    case automations
}

#Preview {
    List {
        ListSidebarSection(
            groups: [ListGroup(title: "Work")],
            lists: [TaskList(title: "Personal", folder: "personal")],
            counts: [:])
    }
    .frame(width: 240, height: 300)
}
