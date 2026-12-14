import DesignSystem
import MinaCore
import SwiftUI
import UniformTypeIdentifiers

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
                        _ = placeLists(items, in: group.id, at: position)
                    }
            } header: {
                groupHeader(group, index: index, memberCount: members(of: group).count)
            }
        }
    }

    /// A group's title: drag it before or after another group's title to reorder groups (groups have a drag type of
    /// their own, so lists take no group); drop a list on it to add the list at the end of the group.
    private func groupHeader(_ group: ListGroup, index: Int, memberCount: Int) -> some View {
        GroupHeader(
            title: group.title,
            onDropGroup: { moved, after in
                guard let from = groups.firstIndex(where: { $0.id == moved }) else { return }
                let target = SidebarDrag.groupIndex(from: from, onto: index, after: after)
                if target != from { actions.placeGroup(moved, target) }
            },
            onDropLists: { items in placeLists(items, in: group.id, at: memberCount) }
        )
        .draggable(GroupDragItem(id: group.id.rawValue)) {
            Label(group.title, systemImage: "folder").padding(6).background(.regularMaterial, in: .capsule)
        }
        .contextMenu {
            Button("Group Settings…") { actions.groupSettings(group) }
            Button("Move Up") { actions.placeGroup(group.id, index - 1) }.disabled(index == 0)
            Button("Move Down") { actions.placeGroup(group.id, index + 1) }.disabled(index == groups.count - 1)
            Divider()
            Button("Delete Group…", role: .destructive) { actions.deleteGroup(group) }
        }
        .help("Drag above or below another group to reorder; drop a list here to move it into \(group.title)")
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
    private func placeLists(_ items: [String], in group: ItemID?, at index: Int) -> Bool {
        let ids = items.compactMap(SidebarDrag.init).compactMap(\.listID).filter { id in lists.contains { $0.id == id }
        }
        guard !ids.isEmpty else { return false }
        actions.placeLists(ids, group, index)
        return true
    }
}

/// A group's title row: the whole row is the drag handle. A dragged group shows a line above or below it, by the half
/// it is over, and is placed there; dragged lists move into the group.
private struct GroupHeader: View {
    let title: String
    let onDropGroup: (ItemID, Bool) -> Void
    let onDropLists: ([String]) -> Bool

    @State private var height: CGFloat = 20
    /// While a group is dragged over this title: whether it would go after it.
    @State private var groupTarget: Bool?
    @Environment(\.minaPalette) private var palette

    var body: some View {
        Text(title)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                height = $0
            }
            .overlay(alignment: groupTarget == true ? .bottom : .top) {
                if groupTarget != nil {
                    Rectangle().fill(palette.primary).frame(height: 2).allowsHitTesting(false)
                }
            }
            .onDrop(
                of: [.minaSidebarGroup, .plainText],
                delegate: GroupHeaderDrop(
                    height: height, target: $groupTarget, onDropGroup: onDropGroup, onDropLists: onDropLists))
    }
}

private struct GroupHeaderDrop: DropDelegate {
    let height: CGFloat
    @Binding var target: Bool?
    let onDropGroup: (ItemID, Bool) -> Void
    let onDropLists: ([String]) -> Bool

    func dropUpdated(info: DropInfo) -> DropProposal? {
        if info.hasItemsConforming(to: [.minaSidebarGroup]) { target = info.location.y > height / 2 }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { target = nil }

    func performDrop(info: DropInfo) -> Bool {
        let after = target ?? (info.location.y > height / 2)
        target = nil
        if let provider = info.itemProviders(for: [.minaSidebarGroup]).first {
            _ = provider.loadTransferable(type: GroupDragItem.self) { result in
                guard let id = (try? result.get()).flatMap({ ItemID($0.id) }) else { return }
                // After the drop has ended: changing the sidebar while the drop is in progress can stall it.
                DispatchQueue.main.async { onDropGroup(id, after) }
            }
            return true
        }
        guard let provider = info.itemProviders(for: [.plainText]).first else { return false }
        _ = provider.loadTransferable(type: String.self) { result in
            guard let text = try? result.get() else { return }
            DispatchQueue.main.async { _ = onDropLists([text]) }
        }
        return true
    }
}

/// A dragged group: a type of its own, so only group titles take it.
struct GroupDragItem: Codable, Transferable {
    var id: String

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .minaSidebarGroup)
    }
}

extension UTType {
    /// In-app drags of sidebar groups (never leaves Mina).
    static let minaSidebarGroup = UTType(exportedAs: "com.marcduerst.mina.sidebar-group")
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

    /// Where a group dragged from `from` goes among the groups without it, dropped before or `after` the group at
    /// `onto` (indices among all groups).
    static func groupIndex(from: Int, onto: Int, after: Bool) -> Int {
        let position = onto + (after ? 1 : 0)
        return from < position ? position - 1 : position
    }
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
