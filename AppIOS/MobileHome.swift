import DesignSystem
import FeatureTasks
import MinaCore
import SwiftUI

/// The iOS home on the theme's deep sidebar colour, as the Mac's sidebar: the date, three tiles for the smart views,
/// the lists by group with their open counts, knowledge and what runs on the Macs.
struct MobileHome: View {
    let model: MobileModel
    @State private var renaming: TaskList?
    @State private var newName = ""
    /// The group whose "+" was tapped: its section shows a focused field for the new list.
    @State private var addingListIn: ItemID?
    @State private var showsSettings = false
    @State private var deletingList: TaskList?
    @State private var deletingGroup: ListGroup?
    @Environment(\.minaPalette) private var palette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                header
                if model.isLocalOnly { localNotice }
                HStack(spacing: 12) {
                    tile(String(localized: "Today"), "sun.max.fill", count: todayCount, route: .today)
                    tile(String(localized: "Scheduled"), "calendar", count: scheduledCount, route: .scheduled)
                    tile(String(localized: "Inbox"), "tray.fill", count: openCount(.inbox), route: .list(.inbox))
                }
                ForEach(Array(model.snapshot.groups.enumerated()), id: \.element.id) { index, group in
                    section(
                        group.title, onAdd: { addingListIn = group.id }, onDelete: { deletingGroup = group },
                        group: (group.id, index),
                        content: {
                            let lists = model.snapshot.lists.filter { $0.group == group.id }
                            ForEach(Array(lists.enumerated()), id: \.element.id) { listRow($1, $0) }
                            if addingListIn == group.id {
                                InlineAddRow(
                                    label: String(localized: "New List"),
                                    placeholder: String(localized: "List name in \(group.title)"), startsAdding: true,
                                    onEnd: { addingListIn = nil }, onAdd: { model.addList($0, group: group.id) })
                            }
                        })
                }
                if ungrouped.isEmpty, !model.snapshot.groups.isEmpty {
                    VStack(alignment: .leading, spacing: 4) { addRows }.padding(.top, -14)
                } else {
                    section(
                        model.snapshot.groups.isEmpty ? String(localized: "Lists") : String(localized: "Other lists")
                    ) {
                        ForEach(Array(ungrouped.enumerated()), id: \.element.id) { listRow($1, $0) }
                        addRows
                    }
                }
                section(String(localized: "More", comment: "Home section with Knowledge and Runs")) {
                    navigationRow(.knowledge) {
                        rowLabel(String(localized: "Knowledge"), symbol: "books.vertical.fill", color: palette.sbDot2)
                    }
                    navigationRow(.runs) {
                        HStack {
                            rowLabel(
                                String(localized: "Runs on your Macs"), symbol: "desktopcomputer",
                                color: palette.sbDot1)
                            Spacer()
                            RunsIndicator(running: runningCount, needsYou: needsYouCount)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 100)
        }
        .background(palette.sidebar.ignoresSafeArea())
        .refreshable { await model.reload() }
        .alert("Rename List", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") {
                if let list = renaming { model.rename(list, to: newName) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .confirmationDialog(
            "Delete “\(deletingList?.title ?? "")”?",
            isPresented: Binding(get: { deletingList != nil }, set: { if !$0 { deletingList = nil } }),
            titleVisibility: .visible, presenting: deletingList
        ) { list in
            if openCount(.list(list.id)) + doneCount(list) > 0 {
                Button("Move Tasks to Inbox and Delete") { model.delete(list, withTasks: false) }
                Button("Delete List and Tasks", role: .destructive) { model.delete(list, withTasks: true) }
            } else {
                Button("Delete List", role: .destructive) { model.delete(list, withTasks: false) }
            }
        } message: { list in
            Text(openCount(.list(list.id)) + doneCount(list) > 0 ? "The list still has tasks." : "The list is empty.")
        }
        .confirmationDialog(
            "Delete the group “\(deletingGroup?.title ?? "")”?",
            isPresented: Binding(get: { deletingGroup != nil }, set: { if !$0 { deletingGroup = nil } }),
            titleVisibility: .visible, presenting: deletingGroup
        ) { group in
            Button("Delete Group", role: .destructive) { model.delete(group) }
        } message: { _ in
            Text("Its lists stay, without group.")
        }
        .toolbarVisibility(.hidden, for: .navigationBar)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.subheadline.weight(.medium)).foregroundStyle(palette.sbText2)
                Text("Mina").font(.largeTitle.weight(.bold)).foregroundStyle(palette.sbText)
                if model.isLoading {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small).tint(palette.sbText2)
                        Text(model.snapshot.lists.isEmpty ? "Loading…" : "Updating from iCloud…")
                    }
                    .font(.caption)
                    .foregroundStyle(palette.sbText2)
                    .transition(.opacity)
                }
            }
            .animation(.default, value: model.isLoading)
            Spacer()
            Button {
                showsSettings = true
            } label: {
                Image(systemName: "gearshape").font(.title3).foregroundStyle(palette.sbText2)
                    .frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
        .padding(.top, 12)
        .sheet(isPresented: $showsSettings) { MobileSettingsView(model: model) }
    }

    private func tile(_ title: String, _ symbol: String, count: Int, route: MobileRoute) -> some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: symbol).font(.title3).foregroundStyle(palette.sbDot1)
                Text("\(count)").font(.title.weight(.bold)).monospacedDigit().foregroundStyle(palette.sbText)
                    .contentTransition(.numericText())
                Text(title).font(.footnote.weight(.semibold)).foregroundStyle(palette.sbText2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(palette.sbSel, in: .rect(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(count)")
    }

    private func listRow(_ list: TaskList, _ index: Int) -> some View {
        navigationRow(.list(.list(list.id))) {
            HStack {
                rowLabel(
                    list.title, symbol: "circle.fill", color: index.isMultiple(of: 2) ? palette.sbDot1 : palette.sbDot2,
                    small: true)
                Spacer()
                let count = openCount(.list(list.id))
                if count > 0 {
                    Text("\(count)").font(.footnote.weight(.semibold)).monospacedDigit()
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(palette.sbBadge, in: .capsule).foregroundStyle(palette.sbBadgeText)
                }
            }
        }
        .contextMenu { listMenu(list) }
    }

    @ViewBuilder private var addRows: some View {
        InlineAddRow(label: String(localized: "New List"), placeholder: String(localized: "List name")) {
            model.addList($0)
        }
        InlineAddRow(label: String(localized: "New Group"), placeholder: String(localized: "Group name")) {
            model.addGroup($0)
        }
    }

    /// Long press on a list: move it into a group or out of it, or rename it.
    @ViewBuilder private func listMenu(_ list: TaskList) -> some View {
        Menu {
            ForEach(model.snapshot.groups) { group in
                Button(group.title) { model.move(list, toGroup: group.id) }.disabled(list.group == group.id)
            }
            Divider()
            Button("No Group") { model.move(list, toGroup: nil) }.disabled(list.group == nil)
        } label: {
            Label("Move to Group", systemImage: "folder")
        }
        Button {
            newName = list.title
            renaming = list
        } label: {
            Label("Rename…", systemImage: "pencil")
        }
        Button(role: .destructive) {
            deletingList = list
        } label: {
            Label("Delete List…", systemImage: "trash")
        }
    }

    private func doneCount(_ list: TaskList) -> Int { model.snapshot.tasks(in: .list(list.id)).filter(\.isDone).count }

    /// Without iCloud the data stays on this iPhone; say so instead of looking like it syncs.
    private var localNotice: some View {
        Label(
            """
            Not syncing: sign in to iCloud and turn on iCloud Drive in Settings. \
            What you add until then stays on this iPhone and is not moved to iCloud later.
            """,
            systemImage: "icloud.slash"
        )
        .font(.footnote)
        .foregroundStyle(palette.sbText)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.warning.opacity(0.22), in: .rect(cornerRadius: 14, style: .continuous))
    }

    private func navigationRow<Label: View>(_ route: MobileRoute, @ViewBuilder label: () -> Label) -> some View {
        NavigationLink(value: route) {
            label().padding(.vertical, 11).padding(.horizontal, 4).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func rowLabel(_ title: String, symbol: String, color: Color, small: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(small ? .system(size: 9) : .body).foregroundStyle(color).frame(width: 22)
            Text(title).font(.body).foregroundStyle(palette.sbText)
        }
    }

    private var ungrouped: [TaskList] {
        model.snapshot.lists.filter { list in !model.snapshot.groups.contains { $0.id == list.group } }
    }

    private func openCount(_ list: ListRef) -> Int {
        model.snapshot.tasks(in: list).filter { !$0.isDone && TaskSectionBuilder.isShownOpen($0, in: list) }.count
    }
    private var todayCount: Int {
        TaskSectionBuilder(snapshot: model.snapshot).today().reduce(0) { $0 + $1.tasks.count }
    }
    private var scheduledCount: Int {
        TaskSectionBuilder(snapshot: model.snapshot).scheduled().reduce(0) { $0 + $1.tasks.count }
    }
    private var runningCount: Int { model.snapshot.statuses.values.filter { $0.state == .running }.count }
    private var needsYouCount: Int { model.snapshot.statuses.values.filter { $0.state == .needsYou }.count }
}

/// The titled blocks of the home.
extension MobileHome {
    /// A titled block of the home; with `onAdd`, a "+" at the end of the title adds a list to it; with `onDelete`, a long
    /// press on the title offers to delete the group.
    fileprivate func section<Content: View>(
        _ title: String, onAdd: (() -> Void)? = nil, onDelete: (() -> Void)? = nil,
        group: (id: ItemID, index: Int)? = nil, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title.uppercased()).font(.caption.weight(.semibold)).tracking(0.6).foregroundStyle(palette.sbText2)
                Spacer()
                if let onAdd {
                    Button(action: onAdd) {
                        Image(systemName: "plus").font(.footnote.weight(.semibold)).foregroundStyle(palette.sbDot1)
                            .frame(width: 44, height: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("New List in \(title)")
                }
            }
            .padding(.leading, 4).padding(.bottom, 4)
            .contentShape(.rect)
            .contextMenu {
                if let onAdd { Button("New List", systemImage: "plus", action: onAdd) }
                if let group {
                    Button("Move Up", systemImage: "arrow.up") { model.placeGroup(group.id, at: group.index - 1) }
                        .disabled(group.index == 0)
                    Button("Move Down", systemImage: "arrow.down") { model.placeGroup(group.id, at: group.index + 1) }
                        .disabled(group.index == model.snapshot.groups.count - 1)
                }
                if let onDelete { Button("Delete Group…", systemImage: "trash", role: .destructive, action: onDelete) }
            }
            .modifier(GroupReorder(group: group) { model.placeGroup($0, at: $1) })
            content()
        }
    }
}

/// What runs on the Macs, quietly: a pulsing dot while something runs, the number that needs you.
struct RunsIndicator: View {
    let running: Int
    let needsYou: Int
    @Environment(\.minaPalette) private var palette

    var body: some View {
        HStack(spacing: 8) {
            if running > 0 {
                Image(systemName: "circle.fill").font(.system(size: 8)).foregroundStyle(palette.sbDot1)
                    .symbolEffect(.pulse, options: .repeating)
                    .accessibilityLabel("\(running) running")
            }
            if needsYou > 0 {
                Label("\(needsYou)", systemImage: "exclamationmark.bubble.fill").font(.footnote.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(palette.warning, in: .capsule).foregroundStyle(palette.onPrimary)
                    .accessibilityLabel("\(needsYou) need you")
            }
        }
    }
}

/// A group's title on the home: drag it onto another group's title to take its place. Nothing for other sections.
private struct GroupReorder: ViewModifier {
    let group: (id: ItemID, index: Int)?
    let place: (ItemID, Int) -> Void

    func body(content: Content) -> some View {
        if let group {
            content
                .draggable("group:\(group.id.rawValue)")
                .dropDestination(for: String.self) { items, _ in
                    guard let payload = items.first, payload.hasPrefix("group:"),
                        let moved = ItemID(String(payload.dropFirst("group:".count)))
                    else { return false }
                    place(moved, group.index)
                    return true
                }
        } else {
            content
        }
    }
}
