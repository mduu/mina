import DesignSystem
import MinaCore
import SwiftUI

/// Sidebar entries for groups and their lists. Pure: data in, closures out; selection by tag `SidebarItem.list`.
/// A list moves into a group by dragging it onto the group (its title or one of its lists), out of every group by
/// dragging it onto *Lists*, or with *Move to Group* in its context menu. Tasks dropped on a list move into it.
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
        let ungrouped = lists.filter { list in list.group == nil || !groups.contains { $0.id == list.group } }
        if !ungrouped.isEmpty || !groups.isEmpty {
            Section {
                if ungrouped.isEmpty {
                    Text("Drop a list here to take it out of its group").foregroundStyle(palette.sbText2).font(.callout)
                        .dropDestination(for: String.self) { items, _ in placeLists(items, in: nil, at: 0) }
                }
                ForEach(ungrouped) { row($0) }
                    .dropDestination(for: String.self) { items, index in _ = placeLists(items, in: nil, at: index) }
            } header: {
                Text("Lists").dropDestination(for: String.self) { items, _ in
                    placeLists(items, in: nil, at: ungrouped.count)
                }
            }
        }
        ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
            Section {
                let members = lists.filter { $0.group == group.id }
                if members.isEmpty {
                    Text("Drag a list here").foregroundStyle(palette.sbText2).font(.callout)
                        .dropDestination(for: String.self) { items, _ in placeLists(items, in: group.id, at: 0) }
                }
                ForEach(members) { row($0) }
                    .dropDestination(for: String.self) { items, position in
                        if !placeGroup(items, at: index) { _ = placeLists(items, in: group.id, at: position) }
                    }
            } header: {
                groupHeader(group, index: index, memberCount: members(of: group).count)
            }
        }
    }

    /// A group's title: drag it onto another group's title to reorder groups; drop a list on it to add the list at the
    /// end of the group.
    private func groupHeader(_ group: ListGroup, index: Int, memberCount: Int) -> some View {
        // The whole row is the handle, not only the letters of the title.
        Text(group.title)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .draggable(SidebarDrag.group(group.id).payload) {
                Label(group.title, systemImage: "folder").padding(6).background(.regularMaterial, in: .capsule)
            }
            .dropDestination(for: String.self) { items, _ in
                placeGroup(items, at: index) || placeLists(items, in: group.id, at: memberCount)
            }
            .contextMenu {
                Button("Group Settings…") { actions.groupSettings(group) }
                Button("Move Up") { actions.placeGroup(group.id, index - 1) }.disabled(index == 0)
                Button("Move Down") { actions.placeGroup(group.id, index + 1) }.disabled(index == groups.count - 1)
                Divider()
                Button("Delete Group…", role: .destructive) { actions.deleteGroup(group) }
            }
            .help("Drag to reorder groups; drop a list here to move it into \(group.title)")
    }

    private func row(_ list: TaskList) -> some View {
        SidebarLabel(list.title, systemImage: "list.bullet")
            .badge(counts[list.id] ?? 0)
            .tag(SidebarItem.list(list.id))
            .draggable(SidebarDrag.list(list.id).payload)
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

    /// Puts the dragged lists at `index` of `group` (nil: the lists without group); true when something was dropped.
    /// A dragged group takes the place of the group it is dropped on (its title or one of its lists), from above as
    /// from below.
    private func placeGroup(_ items: [String], at index: Int) -> Bool {
        guard let moved = items.compactMap(SidebarDrag.init).compactMap(\.groupID).first else { return false }
        actions.placeGroup(moved, index)
        return true
    }

    private func placeLists(_ items: [String], in group: ItemID?, at index: Int) -> Bool {
        let ids = items.compactMap(SidebarDrag.init).compactMap(\.listID).filter { id in lists.contains { $0.id == id }
        }
        guard !ids.isEmpty else { return false }
        actions.placeLists(ids, group, index)
        return true
    }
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

/// The payload of a sidebar drag: a list or a group, as a plain string.
enum SidebarDrag: Equatable {
    case list(ItemID)
    case group(ItemID)

    init?(_ payload: String) {
        let parts = payload.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let id = ItemID(parts[1]) else { return nil }
        switch parts[0] {
        case "list": self = .list(id)
        case "group": self = .group(id)
        default: return nil
        }
    }

    var payload: String {
        switch self {
        case .list(let id): "list:\(id.rawValue)"
        case .group(let id): "group:\(id.rawValue)"
        }
    }

    var listID: ItemID? { if case .list(let id) = self { id } else { nil } }
    var groupID: ItemID? { if case .group(let id) = self { id } else { nil } }
}

/// What the sidebar can select.
public enum SidebarItem: Hashable, Sendable {
    case needsYou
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
