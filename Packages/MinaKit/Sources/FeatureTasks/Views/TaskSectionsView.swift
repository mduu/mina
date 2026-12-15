import MinaCore
import SwiftUI

/// Tasks in sections, with selection and an optional field to add tasks. Pure: data in, closures out.
public struct TaskSectionsView: View {
    let sections: [TaskSection]
    @Binding var selection: ItemID?
    let listNames: [ItemID: String]
    let statuses: [ItemID: String]
    let emptyTitle: String
    let emptyText: String
    let emptySymbol: String
    let onAdd: ((String) -> Void)?
    let onToggle: (TaskItem) -> Void
    let onDelete: (TaskItem) -> Void
    /// Tasks dropped among the open ones at an index (as SwiftUI counts it): set in a list, whose open tasks keep
    /// the order the user gives them; smart views sort by date and leave it out.
    let onPlace: (([ItemID], Int) -> Void)?

    @State private var newTitle = ""
    @State private var expanded: Set<String> = []
    /// Tasks just ticked off: shown done for a moment, then their row folds away.
    @State private var completing: Set<ItemID> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var addFieldFocused: Bool

    /// - Parameter listNames: when set, rows show the list each task belongs to (smart views).
    public init(
        sections: [TaskSection], selection: Binding<ItemID?>, listNames: [ItemID: String] = [:],
        statuses: [ItemID: String] = [:], emptyTitle: String,
        emptyText: String, emptySymbol: String = "checklist", onAdd: ((String) -> Void)? = nil,
        onToggle: @escaping (TaskItem) -> Void, onDelete: @escaping (TaskItem) -> Void,
        onPlace: (([ItemID], Int) -> Void)? = nil
    ) {
        self.sections = sections
        _selection = selection
        self.listNames = listNames
        self.statuses = statuses
        self.emptyTitle = emptyTitle
        self.emptyText = emptyText
        self.emptySymbol = emptySymbol
        self.onAdd = onAdd
        self.onToggle = onToggle
        self.onDelete = onDelete
        self.onPlace = onPlace
    }

    public var body: some View {
        List(selection: $selection) {
            ForEach(sections) { section in
                if section.collapsible {
                    // A header button rather than Section(isExpanded:), whose disclosure shows only in sidebar lists.
                    let isExpanded = expansion(section.id)
                    Section {
                        if isExpanded.wrappedValue { rows(section.tasks) }
                    } header: {
                        Button {
                            withAnimation(.snappy) { isExpanded.wrappedValue.toggle() }
                        } label: {
                            Label {
                                Text("\(section.title ?? "") (\(section.tasks.count))")
                            } icon: {
                                Image(systemName: "chevron.right").rotationEffect(
                                    .degrees(isExpanded.wrappedValue ? 90 : 0))
                            }
                        }
                        .buttonStyle(.plain)
                        .help(isExpanded.wrappedValue ? "Hide these tasks" : "Show these tasks")
                    }
                } else if let title = section.title {
                    Section(title) { rows(section.tasks) }
                } else if section.id == "open", let onPlace {
                    Section {
                        taskRows(section.tasks)
                            .dropDestination(for: String.self) { items, index in
                                onPlace(TaskDrag.taskIDs(items), index)
                            }
                    }
                } else {
                    Section { rows(section.tasks) }
                }
            }
            if onAdd != nil {
                Section { addField }
            }
        }
        // A row that leaves (ticked off, moved) folds away instead of vanishing.
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: shownIDs)
        .onChange(of: shownIDs) { _, ids in completing.formIntersection(ids) }
        .overlay {
            if isEmpty {
                ContentUnavailableView {
                    Label(emptyTitle, systemImage: emptySymbol)
                } description: {
                    Text(emptyText)
                } actions: {
                    if onAdd != nil {
                        Button("New Task") { addFieldFocused = true }
                    }
                }
                .offset(y: onAdd == nil ? 0 : 40)
            }
        }
    }

    private var isEmpty: Bool { sections.allSatisfy { $0.tasks.isEmpty } }

    private var shownIDs: [ItemID] { sections.flatMap { $0.tasks.map(\.id) } }

    /// Ticking off shows the check at once and hands the change on a moment later, so the row is seen done before
    /// it folds away; opening a task again, or with Reduce Motion, is immediate.
    private func toggle(_ task: TaskItem) {
        guard !task.isDone, !reduceMotion else { return onToggle(task) }
        guard !completing.contains(task.id) else { return }
        completing.insert(task.id)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            onToggle(task)
            // A repeating task stays, with its next date: it shows open again.
            try? await Task.sleep(for: .seconds(1))
            completing.remove(task.id)
        }
    }

    private func shown(_ task: TaskItem) -> TaskItem {
        guard completing.contains(task.id), !task.isDone else { return task }
        var done = task
        done.done = Date()
        return done
    }

    private func expansion(_ id: String) -> Binding<Bool> {
        Binding(get: { expanded.contains(id) }, set: { if $0 { expanded.insert(id) } else { expanded.remove(id) } })
    }

    private func rows(_ tasks: [TaskItem]) -> some View {
        taskRows(tasks)
    }

    /// The rows as dynamic content, so a drop between them reports its index.
    private func taskRows(_ tasks: [TaskItem]) -> some DynamicViewContent {
        ForEach(tasks) { task in
            TaskRow(task: shown(task), listName: listNames[task.id], status: statuses[task.id]) { toggle(task) }
                .tag(task.id)
                .draggable(TaskDrag.payload(task.id))
                .contextMenu {
                    Button(task.isDone ? "Mark as Not Done" : "Mark as Done") { toggle(task) }
                    Divider()
                    Button("Delete", role: .destructive) { onDelete(task) }
                }
        }
    }

    private var addField: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus.circle").font(.title3).foregroundStyle(.secondary)
            TextField("New task", text: $newTitle)
                .textFieldStyle(.plain)
                .focused($addFieldFocused)
                .onSubmit {
                    let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !title.isEmpty else { return }
                    onAdd?(title)
                    newTitle = ""
                    addFieldFocused = true
                }
        }
        .padding(.vertical, 3)
    }
}

#Preview {
    @Previewable @State var selection: ItemID?
    TaskSectionsView(
        sections: [
            TaskSection(
                id: "open", tasks: [TaskItem(title: "Buy coffee"), TaskItem(title: "Answer the review", flagged: true)]),
            TaskSection(
                id: "done", title: "Completed", tasks: [TaskItem(title: "Old thing", done: Date())], collapsible: true),
        ],
        selection: $selection, emptyTitle: "No tasks", emptyText: "Tasks you capture land here.", onAdd: { _ in },
        onToggle: { _ in }, onDelete: { _ in }
    )
    .frame(width: 520, height: 400)
}
