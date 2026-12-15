import DesignSystem
import FeatureActivity
import FeatureAutomations
import FeatureContext
import FeatureHosts
import FeatureKnowledge
import FeatureLists
import FeaturePlanning
import FeatureSessions
import FeatureTasks
import MinaCore
import SwiftUI

/// The main window: sidebar, list and detail (specs/ux_design.md §2).
struct RootView: View {
    @Bindable var model: AppModel
    @Environment(\.minaPalette) var palette
    /// Column widths and the window frame, per screen combination.
    let displays = DisplaySetupMonitor.shared
    /// The width of Today's meetings column, dragged by the user (ColumnSplitter), remembered per screen setup.
    @State var meetingsWidth = Double(DisplaySetupMonitor.shared.width(.meetings))
    /// The day (`yyyy-MM-dd`) the briefing band was hidden on this Mac: it comes back the next day.
    @AppStorage("today.briefingHiddenOn") var briefingHiddenOn = ""
    /// Whether *Today* shows the briefing (Settings).
    @AppStorage(BriefingSettings.shownKey) var showsBriefing = true
    @AppStorage(BriefingSettings.startEarlyKey) var briefingStartEarly = true
    @AppStorage(BriefingSettings.upcomingKey) var briefingUpcoming = true
    @State var briefingExpanded = false
    /// The week calendar shows Monday to Friday only.
    @AppStorage("week.workWeek") var showsWorkWeek = false
    @State private var newListTitle = ""
    @State var showsNewList = false
    @State private var newGroupTitle = ""
    @State var showsNewGroup = false
    @State var showsProblems = false
    @State private var settingsTarget: SettingsTarget?
    @State private var listToDelete: TaskList?
    @State private var groupToDelete: ListGroup?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        NavigationSplitView {
            sidebar
        } content: {
            content
        } detail: {
            detail
                .navigationSplitViewColumnWidth(min: 380, ideal: 480)
                // One colour under the toolbar, whatever the detail shows at its top: else the title bar took the
                // colour of the first view below it, and kept a grey one until the next redraw.
                .background(palette.elevated)
        }
        // Built anew with the widths of another screen combination when the screens change.
        .id(displays.setup)
        .onAppear { displays.start() }
        // An opaque title bar in the theme's colour: the translucent one took the colours of the desktop and of
        // whatever column scrolled under it, a different shade over each column.
        .toolbarBackground(palette.surface, for: .windowToolbar)
        .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        .tint(palette.primary)
        .sheet(isPresented: $model.showsCommandPalette) { CommandPalette(model: model) }
        .sheet(item: $settingsTarget) { target in ListSettingsSheet(model: model, target: target) }
        .modifier(DeleteListDialogs(model: model, list: $listToDelete, group: $groupToDelete))
        .onChange(of: model.terminalWindowRequest) { _, id in
            guard let id else { return }
            openWindow(id: "terminal", value: id)
            model.terminalWindowRequest = nil
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(get: { model.errorMessage != nil }, set: { _ in model.dismissError() })
        ) {
            Button("OK") { model.dismissError() }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        List(selection: $model.selection) {
            Section {
                SidebarLabel("Needs you", systemImage: "exclamationmark.bubble")
                    .badge(model.sessions.needingYou.count + model.newResults.count)
                    .tag(SidebarItem.needsYou)
                SidebarLabel("Sessions", systemImage: "terminal").badge(model.activeSessionRows.count)
                    .tag(SidebarItem.sessions)
                SidebarLabel("Today", systemImage: "sun.max").badge(todayCount).tag(SidebarItem.today)
                SidebarLabel("Scheduled", systemImage: "calendar").tag(SidebarItem.scheduled)
                SidebarLabel("Week", systemImage: "calendar.day.timeline.left").tag(SidebarItem.week)
                SidebarLabel("Inbox", systemImage: "tray").badge(openCount(.inbox)).tag(SidebarItem.inbox)
                    .dropDestination(for: String.self) { items, _ in moveTasks(TaskDrag.taskIDs(items), to: .inbox) }
            }
            ListSidebarSection(
                groups: model.snapshot.groups, lists: model.snapshot.lists, counts: listCounts,
                actions: ListSidebarActions(
                    listSettings: { settingsTarget = .list($0.id) }, groupSettings: { settingsTarget = .group($0.id) },
                    move: { model.move($0, to: $1) }, placeLists: { model.placeLists($0, inGroup: $1, at: $2) },
                    placeGroup: { model.placeGroup($0, at: $1) }, deleteList: { listToDelete = $0 },
                    deleteGroup: { groupToDelete = $0 }, moveTasks: { _ = moveTasks($0, to: $1) }))
            Section("More") {
                SidebarLabel("Knowledge", systemImage: "books.vertical").badge(model.snapshot.proposals.count)
                    .tag(SidebarItem.knowledge)
                SidebarLabel("Contexts", systemImage: "square.stack.3d.up").tag(SidebarItem.contexts)
                SidebarLabel("Automations", systemImage: "clock.arrow.2.circlepath").badge(model.newResults.count)
                    .tag(SidebarItem.automations)
                SidebarLabel("Hosts", systemImage: "desktopcomputer").tag(SidebarItem.hosts)
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.sidebar)
        .foregroundStyle(palette.sbText)
        .tint(palette.sbDot1)
        .listItemTint(.fixed(palette.sbDot1))
        .rememberedColumn(.sidebar, ideal: displays.width(.sidebar))
        .navigationSplitViewColumnWidth(
            min: ColumnLayout.Column.sidebar.range.lowerBound, ideal: displays.width(.sidebar),
            max: ColumnLayout.Column.sidebar.range.upperBound
        )
        // The footer has the sidebar's own background: the list scrolls above it, never under it.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Rectangle().fill(palette.sbLine).frame(height: 1)
                sidebarFooter
            }
            .background(palette.sidebar)
        }
        .alert("New List", isPresented: $showsNewList) {
            TextField("Name", text: $newListTitle)
            Button("Create") {
                model.addList(newListTitle)
                newListTitle = ""
            }
            Button("Cancel", role: .cancel) { newListTitle = "" }
        }
        .alert("New Group", isPresented: $showsNewGroup) {
            TextField("Name", text: $newGroupTitle)
            Button("Create") {
                model.addGroup(newGroupTitle)
                newGroupTitle = ""
            }
            Button("Cancel", role: .cancel) { newGroupTitle = "" }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.selection {
        case .inbox:
            taskSections(
                title: String(localized: "Inbox"), empty: String(localized: "Tasks you capture land here."),
                addTo: .inbox)
        case .list(let id):
            if let list = model.snapshot.list(id) {
                taskSections(
                    title: list.title, empty: String(localized: "Add the first task of \(list.title)."),
                    addTo: .list(id))
            } else {
                ContentUnavailableView("List not found", systemImage: "questionmark.folder")
            }
        case .today:
            todayContent
        case .scheduled:
            taskSections(
                title: String(localized: "Scheduled"),
                empty: String(localized: "Tasks with a start or due date, by week."), symbol: "calendar",
                showsLists: true)
        case .week:
            weekContent
        case .knowledge:
            KnowledgeOutlineView(
                topics: model.snapshot.topics, selection: $model.knowledgeSelection, onAddTopic: { model.addTopic($0) },
                onAddPage: { model.addPage($1, to: $0) }, proposalCount: model.snapshot.proposals.count
            )
            .scrollContentBackground(.hidden)
            .background(palette.surface)
            .navigationTitle("Knowledge")
            .listColumn()
        case .contexts:
            ContextListView(
                contexts: model.snapshot.contexts, selection: $model.selectedContextID, hostNames: model.hostNames,
                onAdd: { model.addContext($0) }
            )
            .scrollContentBackground(.hidden)
            .background(palette.surface)
            .navigationTitle("Contexts")
            .listColumn()
        case .automations:
            AutomationListView(automations: model.automationRows, selection: $model.selectedAutomationID) {
                model.addAutomation(for: model.selectedTask)
            }
            .scrollContentBackground(.hidden)
            .background(palette.surface)
            .navigationTitle("Automations")
            .listColumn()
        case .hosts:
            HostListView(hosts: model.hostRows)
                .scrollContentBackground(.hidden)
                .background(palette.surface)
                .navigationTitle("Hosts")
                .listColumn()
        case .sessions:
            SessionsOverviewView(
                active: model.activeSessionRows, recent: model.recentSessionRows,
                onOpen: { model.openOverviewRow($0) }, onStop: { model.stopOverviewRow($0) }
            )
            .scrollContentBackground(.hidden)
            .background(palette.surface)
            .navigationTitle("Sessions")
            .listColumn()
        case .needsYou:
            taskSections(
                title: String(localized: "Needs you"),
                empty: model.newResults.isEmpty
                    ? String(
                        localized:
                            "Sessions that wait for your answer or approval and new automation results show up here.")
                    : String(localized: "No session waits for you."),
                symbol: "exclamationmark.bubble", showsLists: true
            )
            .safeAreaInset(edge: .top, spacing: 0) {
                let results = model.newResults
                if !results.isEmpty {
                    VStack(spacing: 0) {
                        NewResultsView(
                            results: results, onOpen: { model.open($0) }, onContinue: { model.continueRun($0.run) },
                            onRead: { model.markRead($0) })
                        Divider()
                    }
                    .background(palette.elevated, ignoresSafeAreaEdges: [])
                }
            }
        case nil:
            ContentUnavailableView(
                "Nothing selected", systemImage: "sidebar.left",
                description: Text("Pick an entry in the sidebar.")
            )
            .listColumn()
        }
    }

    // MARK: Detail

    // MARK: Counts
}

/// Counts and colours for the sidebar and Today.
extension RootView {
    func taskSections(
        title: String, empty: String, symbol: String = "checklist", addTo list: ListRef? = nil, showsLists: Bool = false
    ) -> some View {
        TaskSectionsView(
            sections: model.sections(), selection: $model.selectedTaskID, listNames: showsLists ? model.listNames : [:],
            statuses: sessionStatuses,
            // Before anything is read, an empty list would claim there are no tasks.
            emptyTitle: model.loading == .starting ? String(localized: "Loading…") : String(localized: "No tasks"),
            emptyText: model.loading == .starting ? String(localized: "Mina is reading its files.") : empty,
            emptySymbol: model.loading == .starting ? "hourglass" : symbol,
            onAdd: list.map { list in { model.quickAdd($0, to: list) } },
            onToggle: { model.toggle($0) }, onDelete: { model.delete($0) },
            onPlace: list.map { list in { model.placeTasks($0, in: list, at: $1) } }
        )
        .scrollContentBackground(.hidden)
        .background(palette.surface)
        .listColumn()
        .navigationTitle(title)
        .toolbar {
            Menu {
                Button("Start in External Terminal") { model.startQuickSession(external: true) }
            } label: {
                Label("Quick Session", systemImage: "terminal")
            } primaryAction: {
                model.startQuickSession()
            }
            .help(
                "Start Claude Code for a quick question (⌥⌘N); its task lands in the Inbox, named after your first prompt"
            )
            Button {
                model.showsCommandPalette = true
            } label: {
                Label("Find", systemImage: "magnifyingglass")
            }
            .keyboardShortcut("k", modifiers: .command)
            .help("Find tasks and lists (⌘K)")
        }
        .id(model.selection)
    }

    /// The state label of each task's newest session (chips in the task lists).
    var sessionStatuses: [ItemID: String] {
        var labels: [ItemID: String] = [:]
        for record in model.sessions.sessions.sorted(by: { $0.started < $1.started })
        where record.state.isActive || record.state == .limited {
            labels[record.taskID] = record.state.label
        }
        return labels
    }

    /// Moves dropped tasks into a list; false when nothing was a task.
    func moveTasks(_ ids: [ItemID], to list: ListRef) -> Bool {
        let tasks = ids.compactMap(model.snapshot.task)
        tasks.forEach { model.move($0, to: list) }
        return !tasks.isEmpty
    }

    func openCount(_ list: ListRef) -> Int {
        model.snapshot.tasks(in: list).filter { !$0.isDone && TaskSectionBuilder.isShownOpen($0, in: list) }.count
    }

    var todayCount: Int {
        let rules = PlanningRules()
        return model.snapshot.allTasks.filter(rules.isInToday).count
    }

    var plannedToday: Effort {
        let rules = PlanningRules()
        return rules.plannedEffort(model.snapshot.allTasks.filter(rules.isInToday))
    }

    var calendarColors: [String: Color] {
        Dictionary(
            model.calendars.map { ($0.id, Color(hex: $0.colorHex) ?? .gray) }, uniquingKeysWith: { first, _ in first })
    }

    var listCounts: [ItemID: Int] {
        Dictionary(
            model.snapshot.lists.map { ($0.id, openCount(.list($0.id))) }, uniquingKeysWith: { first, _ in first })
    }
}

/// The detail column.
extension RootView {
    @ViewBuilder var detail: some View {
        if model.selection == .knowledge {
            knowledgeDetail
        } else if model.selection == .contexts {
            contextDetail
        } else if model.selection == .automations {
            automationDetail
        } else if model.selection == .hosts {
            ContentUnavailableView(
                "How hosts pick up work", systemImage: "desktopcomputer",
                description: Text(
                    """
                    A Mac starts a task by itself only when it was started from the iPhone with “Start on …” \
                    and its context names that Mac and allows running. Everything else you start yourself.
                    """
                )
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.elevated)
        } else if model.selection == .today || model.selection == .week, let meeting = model.selectedMeeting {
            MeetingDetailPane(model: model, event: meeting)
        } else if let task = model.selectedTask {
            let effective = model.snapshot.effectiveContexts(of: task)
            let hostLine = model.hostLine(effective)
            VStack(spacing: 0) {
                TaskActionBar(model: model, task: task)
                if model.sessionArea(of: model.sessions.latest(of: task.id)) != nil {
                    VSplitView {
                        taskDetail(task, effective: effective, hostLine: hostLine)
                        SessionPane(model: model, task: task)
                            .frame(minHeight: 220, idealHeight: 380, maxHeight: .infinity)
                    }
                } else {
                    taskDetail(task, effective: effective, hostLine: hostLine)
                    SessionPane(model: model, task: task)
                }
            }
        } else if model.selection == .today, showsBriefing {
            briefingDetail
        } else {
            ContentUnavailableView(
                "No task selected", systemImage: "square.dashed", description: Text("Select a task to see its details.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.elevated)
        }
    }
}
