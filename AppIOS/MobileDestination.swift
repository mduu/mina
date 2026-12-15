import DesignSystem
import FeatureContext
import FeatureKnowledge
import FeatureTasks
import MinaCore
import SwiftUI

/// The screen for a route.
struct MobileDestination: View {
    let model: MobileModel
    let route: MobileRoute
    @Binding var path: [MobileRoute]
    @State private var confirmsDelete = false

    var body: some View {
        switch route {
        case .today:
            MobileToday(
                model: model, openMeeting: { path.append(.meeting($0)) }, openTask: { path.append(.task($0)) },
                openInbox: { path.append(.list(.inbox)) })
        case .scheduled:
            MobileTaskList(
                model: model, title: String(localized: "Scheduled"),
                sections: TaskSectionBuilder(snapshot: model.snapshot).scheduled(),
                addTo: nil)
        case .list(let ref):
            MobileTaskList(
                model: model, title: model.title(of: ref),
                sections: TaskSectionBuilder(snapshot: model.snapshot).list(ref, collapsingLater: false),
                addTo: ref)
        case .task(let id):
            if let task = model.snapshot.task(id) {
                TaskDetailView(
                    task: task, lists: model.listChoices, currentList: model.snapshot.listRef(of: id),
                    onChange: { model.update($0) },
                    onMove: { model.move(task, to: $0) },
                    onDelete: { confirmsDelete = true },
                    contextSection: {
                        let hostLine = model.hostLine(of: task)
                        EffectiveContextsView(
                            entries: model.snapshot.contextEntries(model.snapshot.effectiveContexts(of: task)),
                            available: model.snapshot.contextChoices,
                            host: hostLine.host, hostConflict: hostLine.conflict,
                            onAdd: { model.setContexts(task.contexts.adding($0), of: task) },
                            onRemove: { model.setContexts(task.contexts.removing($0), of: task) })
                    }
                )
                .runControl(model.runControl(of: task))
                .minaPage()
                .navigationTitle(task.title)
                .navigationBarTitleDisplayMode(.inline)
                .confirmationDialog("Delete “\(task.title)”?", isPresented: $confirmsDelete, titleVisibility: .visible)
                {
                    Button("Delete Task", role: .destructive) {
                        model.delete(task)
                        path.removeLast()
                    }
                } message: {
                    Text("The task's file is removed on all your devices.")
                }
            } else {
                missing("This task is gone", detail: "It was deleted or moved on another device.")
            }
        case .knowledge:
            MobileKnowledgeList(model: model)
        case .page(let topicID, let fileName):
            if let page = model.snapshot.topic(topicID)?.pages.first(where: { $0.fileName == fileName }) {
                PageEditorView(
                    page: page, onChange: { model.update($0, in: topicID) }, onDelete: { confirmsDelete = true }
                )
                .minaPage()
                .navigationTitle(page.title)
                .navigationBarTitleDisplayMode(.inline)
                .confirmationDialog("Delete “\(page.title)”?", isPresented: $confirmsDelete, titleVisibility: .visible)
                {
                    Button("Delete Page", role: .destructive) {
                        model.deletePage(fileName, in: topicID)
                        path.removeLast()
                    }
                } message: {
                    Text("Sessions can no longer read this page.")
                }
            } else {
                missing("This page is gone", detail: "It was deleted or renamed on another device.")
            }
        case .runs:
            MobileRunsList(model: model)
        case .meeting(let id):
            if let event = model.events.first(where: { $0.id == id }) {
                MobileMeeting(model: model, event: event) { path.append(.task($0)) }
            } else {
                missing("This meeting is gone", detail: "It was moved or cancelled in your calendar.")
            }
        }
    }

    /// A task or page that is not (or no longer) in the container, with the way back.
    private func missing(_ title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "questionmark.folder")
        } description: {
            Text(detail)
        } actions: {
            Button("Back") { path.removeLast() }
        }
        .minaPage()
    }
}

/// Tasks in sections on the theme's surface, rows on cards; ticking off gives a light haptic tap.
struct MobileTaskList<Header: View>: View {
    let model: MobileModel
    let title: String
    let sections: [TaskSection]
    let addTo: ListRef?
    @ViewBuilder var header: Header
    @State private var ticks = 0
    @State private var pendingDelete: TaskItem?
    @Environment(\.minaPalette) private var palette

    var body: some View {
        List {
            if !(header is EmptyView) {
                Section { header }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }
            ForEach(sections) { section in
                Section {
                    ForEach(section.tasks) { task in
                        NavigationLink(value: MobileRoute.task(task.id)) {
                            TaskRow(task: task, status: model.statuses[task.id]) {
                                ticks += 1
                                withAnimation(.snappy) { model.toggle(task) }
                            }
                        }
                        .listRowBackground(palette.elevated)
                        .swipeActions(allowsFullSwipe: false) {
                            Button("Delete", role: .destructive) { pendingDelete = task }
                        }
                    }
                    // In a list the open tasks keep the user's order: touch and hold a task, then drag it.
                    .onMove(
                        perform: addTo != nil && section.id == "open"
                            ? { offsets, destination in
                                model.placeTasks(section.tasks, from: offsets, to: destination)
                            } : nil)
                } header: {
                    if let title = section.title { SectionTitle(id: section.id, title: title) }
                }
            }
        }
        .minaPage()
        .sensoryFeedback(.success, trigger: ticks)
        .contentMargins(.bottom, 80, for: .scrollContent)
        .overlay {
            if sections.allSatisfy(\.tasks.isEmpty), header is EmptyView {
                if model.isLoading {
                    ProgressView("Loading…").tint(palette.primary)
                } else {
                    ContentUnavailableView(
                        "Nothing here", systemImage: "checklist",
                        description: Text(addTo == nil ? "Tasks with dates show up here." : "Add the first task below.")
                    )
                }
            }
        }
        .navigationTitle(title)
        .refreshable { await model.reload() }
        .confirmationDialog(
            "Delete “\(pendingDelete?.title ?? "")”?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Task", role: .destructive) {
                if let task = pendingDelete { model.delete(task) }
                pendingDelete = nil
            }
        } message: {
            Text("The task's file is removed on all your devices.")
        }
    }
}

extension MobileTaskList where Header == EmptyView {
    init(model: MobileModel, title: String, sections: [TaskSection], addTo: ListRef?) {
        self.init(model: model, title: title, sections: sections, addTo: addTo) { EmptyView() }
    }
}

/// Topics and their pages.
struct MobileKnowledgeList: View {
    let model: MobileModel
    @State private var newPage: [ItemID: String] = [:]

    var body: some View {
        List {
            ForEach(model.snapshot.topics) { topic in
                Section(topic.title) {
                    ForEach(topic.pages) { page in
                        NavigationLink(value: MobileRoute.page(topic.id, page.fileName)) {
                            VStack(alignment: .leading) {
                                Text(page.title)
                                if !page.summary.isEmpty {
                                    Text(page.summary).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    TextField(
                        "New page",
                        text: Binding(get: { newPage[topic.id, default: ""] }, set: { newPage[topic.id] = $0 })
                    )
                    .submitLabel(.done)
                    .onSubmit {
                        let title = newPage[topic.id, default: ""].trimmingCharacters(in: .whitespaces)
                        if !title.isEmpty { model.addPage(title, to: topic.id) }
                        newPage[topic.id] = ""
                    }
                }
            }
        }
        .overlay {
            if model.snapshot.topics.isEmpty {
                ContentUnavailableView(
                    "No Knowledge", systemImage: "books.vertical",
                    description: Text("Topics you create on your Mac show up here."))
            }
        }
        .minaPage()
        .navigationTitle("Knowledge")
    }
}
