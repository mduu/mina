import AgentAccess
import AutomationEngine
import DesignSystem
import FeatureActivity
import FeatureAutomations
import FeatureKnowledge
import FeatureLists
import FeaturePlanning
import FeatureSessions
import FeatureTasks
import Foundation
import MinaCore
import MinaStore
import OSLog
import Observation
import Platform
import ServiceManagement

/// The app's state: the data root, the store and the current snapshot. Files are the source of truth;
/// changes on disk (iCloud, an editor, an agent) are picked up by the watcher and reloaded.
@MainActor @Observable
final class AppModel {
    var snapshot = Snapshot()
    /// How far the launch got: the sidebar shows progress until the container is read.
    var loading: LoadingState = .starting
    private(set) var dataRoot: DataRoot?
    var errorMessage: String?
    var selection: SidebarItem? = .inbox {
        didSet { if oldValue != selection { selectedTaskID = nil } }
    }
    /// The selected task; selecting one clears the selected meeting (both show in the detail column).
    var selectedTaskID: ItemID? {
        didSet { if selectedTaskID != nil { selectedMeetingID = nil } }
    }
    /// The selected meeting (`CalendarEvent.id`) in *Today* or *Week*.
    var selectedMeetingID: String? {
        didSet { if selectedMeetingID != nil { selectedTaskID = nil } }
    }
    var selectedContextID: ItemID?
    var knowledgeSelection: KnowledgeSelection?
    private(set) var host: HostIdentity?
    var showsCommandPalette = false

    /// The theme from `mina.md`, Terracotta if unset.
    var theme: MinaTheme { snapshot.theme.flatMap(MinaTheme.init(rawValue:)) ?? .default }

    var calendarAccess: CalendarAccess = .notDetermined
    var calendars: [CalendarInfo] = []
    var events: [CalendarEvent] = []
    /// The week the week calendar shows (its first day) and that week's meetings, fetched when it changes.
    var weekStart = WeekPlan().weekStart(of: Date())
    var weekEvents: [CalendarEvent] = []

    @ObservationIgnored let calendarSource: any CalendarSource
    @ObservationIgnored let scheduler: any NotificationScheduling
    @ObservationIgnored let meetingNoteWindow = MeetingNoteWindow()
    @ObservationIgnored var calendarTask: Task<Void, Never>?
    /// Reading the calendar again by hand (*Refresh Calendar*): its button shows progress meanwhile.
    var isRefreshingCalendar = false
    /// Activation, wake and day change: each asks the calendar's servers for changes.
    @ObservationIgnored var calendarTriggers: [Task<Void, Never>] = []
    @ObservationIgnored var lastCalendarSourcesRefresh: Date?
    /// The meetings were read once: later reads compare against them (the note from Claude).
    @ObservationIgnored var calendarRead = false
    /// The note from Claude, written again a little after today's meetings changed.
    @ObservationIgnored var briefingRewriteTask: Task<Void, Never>?
    /// `--select-meeting=<external id>` (screenshots): selected once the calendar is read.
    @ObservationIgnored var pendingMeetingSelection: String?
    @ObservationIgnored var pendingUpdates: [ItemID: Task<Void, Never>] = [:]
    @ObservationIgnored var waitingUpdates: [ItemID: TaskItem] = [:]
    /// Stale automation runs already ended (or tried) in this launch.
    @ObservationIgnored var staleRunsTried: Set<String> = []
    /// The day this Mac last deleted its expired automation runs (once a day is enough).
    @ObservationIgnored var runsPrunedOn: Date?
    @ObservationIgnored var worktreesCleanedOn: Date?
    @ObservationIgnored var adoptedAutomations: Set<ItemID> = []
    /// The note automation is being created (Settings › Briefing).
    @ObservationIgnored var creatingBriefingNote = false
    let reviews = RunReviews()
    /// Each running session's access to Mina's MCP server, ended with the session.
    @ObservationIgnored var mcpAccesses: [UUID: AutomationJob.MCPAccess] = [:]
    /// A missing Claude Code was reported for scheduled runs in this launch.
    @ObservationIgnored var claudeMissingReported = false
    @ObservationIgnored var store: ContainerStore?
    /// Sessions of this data root (`start()` replaces it with the hub of the resolved root).
    private(set) var sessions = SessionHub(
        storage: FileManager.default.temporaryDirectory.appending(path: "mina-sessions-unset"))
    @ObservationIgnored let terminals = TerminalViewStore()
    @ObservationIgnored let usage = ClaudeUsageModel()
    @ObservationIgnored var mcpHost: MCPServerHost?
    @ObservationIgnored var mcpURL: URL?
    @ObservationIgnored var heartbeat: Task<Void, Never>?
    @ObservationIgnored var automationTimer: Task<Void, Never>?
    @ObservationIgnored let automationRunner = AutomationRunner()
    var runningAutomations: Set<ItemID> = []
    var helperStatus: SMAppService.Status = .notRegistered
    var helperServesThisRoot = false
    /// The helper is being registered (until `configureHelper` knows the result).
    var helperRegistering = false
    /// Tasks whose session is being prepared (worktree, MCP token), shown in the session pane.
    var startingSessions: Set<ItemID> = []
    /// Sessions started with Remote Control (shown in the session's header).
    var remoteSessions: Set<UUID> = []
    /// The calendars that count as mine and the group each belongs to: settings of this device, observed so the
    /// Settings window updates when they change (stored in `UserDefaults`).
    var myCalendarIDs: Set<String> = AppModel.loadMyCalendarIDs() {
        didSet { UserDefaults.standard.set(Array(myCalendarIDs), forKey: Self.myCalendarsKey) }
    }
    var calendarGroups: [String: ItemID] = AppModel.loadCalendarGroups() {
        didSet { UserDefaults.standard.set(calendarGroups.mapValues(\.rawValue), forKey: Self.calendarGroupsKey) }
    }
    @ObservationIgnored var started = false
    /// Tasks whose pickup is starting (worktree, MCP) and not yet in the session hub.
    @ObservationIgnored var pendingPickups: Set<ItemID> = []
    /// Pickups that failed, with the task as it was; tried again once the task changes.
    @ObservationIgnored var failedPickups: [ItemID: TaskItem] = [:]
    /// Status writes in flight, awaited before quitting.
    @ObservationIgnored var pendingStatusWrites: [UUID: Task<Void, Never>] = [:]
    /// Sessions whose terminal is shown in its own window.
    var detachedTerminals: Set<UUID> = []
    /// A session whose terminal should open in its own window (`--detach-terminal`, for screenshots).
    var terminalWindowRequest: UUID?
    @ObservationIgnored var claudeCapabilities: ClaudeCapabilities?
    var selectedAutomationID: ItemID?
    @ObservationIgnored private var watcher: DirectoryWatcher?
    @ObservationIgnored var reloadTask: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(subsystem: "com.marcduerst.mina", category: "app")

    init(arguments: [String] = CommandLine.arguments) {
        if arguments.contains("--demo-calendar") {
            calendarSource = FakeCalendarSource.demo()
            scheduler = FakeNotificationScheduler(authorized: true)
        } else {
            calendarSource = EventKitCalendarSource()
            scheduler = UserNotificationScheduler()
        }
    }

    /// Resolves the data root, prepares and loads the container, writes this host's file and starts watching.
    func start() async {
        // The window's `.task` runs again for a new or reopened window; the app starts once.
        guard !started else { return }
        started = true
        let launched = ContinuousClock.now
        await showLastState()
        let root = await Task.detached { DataRoot.resolve() }.value
        logger.info("Data root found after \(ContinuousClock.now - launched, privacy: .public)")
        dataRoot = root
        root.remember()
        let store = ContainerStore(layout: ContainerLayout(root: root.url))
        self.store = store
        do {
            try await store.prepare()
            snapshot = try await store.load()
            loading = .ready
            logger.info("Container read after \(ContinuousClock.now - launched, privacy: .public)")
            let host = HostIdentity.current { ItemID.random().rawValue }
            self.host = host
            try await store.writeHost(id: host.id, name: host.name)
        } catch {
            loading = .ready
            report(error)
        }
        sessions = SessionHub(storage: Self.sessionStorage(for: root.url))
        sessions.onChange = { [weak self] record, previous in self?.sessionChanged(record, previous: previous) }
        await startAgentAccess(store: store)
        sessions.readLogs()
        usage.probe = { try await ClaudeUsageProbe().probe() }
        applySelectArgument()
        // Not awaited: asking for notification permission waits for the user and must not hold up the start.
        Task { await startPlanning() }
        applyStartSessionArgument()
        startHeartbeat()
        pickUpTasks()
        configureHelper()
        watcher = DirectoryWatcher(url: root.url) { [weak self] paths in
            Task { @MainActor in self?.filesChanged(paths) }
        }
    }

    /// Shows the container as it is on this Mac at once, without waiting for the iCloud lookup or for downloads (a
    /// coordinated read waits while iCloud syncs); the coordinated read that follows brings it up to date.
    private func showLastState() async {
        guard !CommandLine.arguments.contains(where: { $0.hasPrefix("--data-root=") }), let root = DataRoot.lastICloud()
        else { return }
        let local = ContainerStore(layout: ContainerLayout(root: root.url), fileSystem: LocalSnapshotFileSystem())
        guard let last = try? await local.load(), loading == .starting else { return }
        snapshot = last
        loading = .updating
    }

    /// `--select=inbox|today|scheduled|needs-you|<list id>` picks the sidebar entry at launch (screenshots).
    private func applySelectArgument(_ arguments: [String] = CommandLine.arguments) {
        guard let value = arguments.first(where: { $0.hasPrefix("--select=") })?.dropFirst("--select=".count) else {
            return
        }
        let named: [Substring: SidebarItem] = [
            "inbox": .inbox, "today": .today, "scheduled": .scheduled, "week": .week, "needs-you": .needsYou,
            "sessions": .sessions,
            "knowledge": .knowledge,
            "contexts": .contexts, "hosts": .hosts, "automations": .automations,
        ]
        if value == "proposals" {
            selection = .knowledge
            knowledgeSelection = .proposals
        } else if let item = named[value] {
            selection = item
        } else if let id = ItemID(String(value)) {
            selection = .list(id)
        }
        if let context = arguments.first(where: { $0.hasPrefix("--select-context=") })
            .flatMap({ ItemID(String($0.dropFirst("--select-context=".count))) })
        {
            selectedContextID = context
        }
        if let automation = arguments.first(where: { $0.hasPrefix("--select-automation=") })
            .flatMap({ ItemID(String($0.dropFirst("--select-automation=".count))) })
        {
            selectedAutomationID = automation
        }
        if let task = arguments.first(where: { $0.hasPrefix("--select-task=") }).flatMap({
            ItemID(String($0.dropFirst("--select-task=".count)))
        }) {
            selectedTaskID = task
        }
        pendingMeetingSelection = arguments.first { $0.hasPrefix("--select-meeting=") }
            .map { String($0.dropFirst("--select-meeting=".count)) }
    }

    /// Session registry and hook logs per data root, so sessions of one container never write into another.
    static func sessionStorage(for root: URL) -> URL {
        let key = String(
            root.standardizedFileURL.path.utf8.reduce(UInt64(5381)) { ($0 &* 33) &+ UInt64($1) }, radix: 36)
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Mina/sessions/\(key)", directoryHint: .isDirectory)
    }

    // MARK: Actions

    func addTask(_ title: String, to list: ListRef) {
        perform { try await $0.addTask(title: title, to: list) }
    }

    /// Adds a task typed in quick capture: plain-word dates, `!`, `#tags` and `@list` (wins over `list`) are understood.
    func quickAdd(_ text: String, to list: ListRef = .inbox) {
        let entry = QuickEntry.parse(text)
        let resolved = entry.resolved(in: quickEntryChoices)
        let list = resolved.list ?? list
        perform { store in
            try await store.addTask(title: resolved.title, to: list) { task in
                task.due = entry.due
                task.flagged = entry.flagged
                task.tags = entry.tags
            }
        }
    }

    func move(_ task: TaskItem, to list: ListRef) {
        perform { try await $0.move(task.id, to: list) }
    }

    func setTheme(_ theme: MinaTheme) {
        perform { try await $0.setTheme(theme.rawValue) }
    }

    /// Shows a task: selects its list and the task.
    func reveal(_ taskID: ItemID) {
        guard let list = snapshot.listRef(of: taskID) else { return }
        switch list {
        case .inbox: selection = .inbox
        case .list(let id): selection = .list(id)
        }
        selectedTaskID = taskID
    }

    var selectedTask: TaskItem? { selectedTaskID.flatMap(snapshot.task) }

    /// Lists for pickers: the inbox first, then every list.
    var listChoices: [(ref: ListRef, title: String)] {
        [(.inbox, String(localized: "Inbox"))] + snapshot.lists.map { (.list($0.id), $0.title) }
    }

    /// The choices `@list` in quick capture matches: the shown names, and "Inbox" also in other languages.
    var quickEntryChoices: [(ref: ListRef, title: String)] { listChoices + [(.inbox, "Inbox")] }

    /// The list name of every task (smart views show where a task lives).
    var listNames: [ItemID: String] {
        var names: [ItemID: String] = [:]
        for (ref, tasks) in snapshot.tasks {
            let name: String
            switch ref {
            case .inbox: name = String(localized: "Inbox")
            case .list(let id): name = snapshot.list(id)?.title ?? ""
            }
            for task in tasks { names[task.id] = name }
        }
        return names
    }

    func delete(_ task: TaskItem) {
        perform { try await $0.delete(task.id) }
    }

    func addList(_ title: String, group: ItemID? = nil) {
        perform { store in
            let list = try await store.addList(title: title, group: group)
            await MainActor.run { self.selection = .list(list.id) }
        }
    }

    func addGroup(_ title: String) {
        perform { try await $0.addGroup(title: title) }
    }

    func dismissError() {
        errorMessage = nil
    }

    func perform(_ action: @escaping @Sendable (ContainerStore) async throws -> Void) {
        guard let store else { return }
        Task {
            do {
                try await action(store)
                snapshot = await store.current
                rescheduleNotifications()
            } catch {
                report(error)
            }
        }
    }

    func report(_ error: Error) {
        logger.error("Store error: \(String(describing: error), privacy: .private)")
        errorMessage = error.localizedDescription
    }
}
