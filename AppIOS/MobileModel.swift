import DesignSystem
import Foundation
import MinaCore
import MinaStore
import OSLog
import Observation
import Platform
import UIKit

/// The iOS app's state: the container's index, read and written through `MinaStore` (the one core). The iOS app
/// captures and edits tasks, lists and knowledge and shows the state of runs; it never runs an agent
/// (product rule 3) and writes only what the user writes (rule 2).
@Observable @MainActor
final class MobileModel {
    private(set) var snapshot = Snapshot()
    private(set) var dataRoot: DataRoot?
    /// Until the coordinated read at launch is done: the home says so, and empty lists say they are loading.
    private(set) var isLoading = true
    var errorMessage: String?
    var calendarAccess: CalendarAccess = .notDetermined
    var calendars: [CalendarInfo] = []
    var events: [CalendarEvent] = []
    /// Notifications on this iPhone (a setting of each device, so the Mac and the iPhone need not both remind).
    var notificationsOn = UserDefaults.standard.object(forKey: MobileModel.notificationsKey) as? Bool ?? true
    /// A screen to open, e.g. from a notification.
    var routeRequest: MobileRoute?
    /// With `--demo-calendar` (screenshots) a fake, as on the Mac: no permission prompt over the demo.
    @ObservationIgnored let scheduler: any NotificationScheduling =
        CommandLine.arguments.contains("--demo-calendar")
        ? FakeNotificationScheduler(authorized: true) : UserNotificationScheduler()
    @ObservationIgnored var notificationPlanning: Task<Void, Never>?
    /// The device's calendars, or a demo day with `--demo-calendar` (screenshots).
    @ObservationIgnored let calendarSource: any CalendarSource =
        CommandLine.arguments.contains("--demo-calendar") ? FakeCalendarSource.demo() : EventKitCalendarSource()
    @ObservationIgnored private var store: ContainerStore?
    /// What a waiting write belongs to.
    enum WriteKey: Hashable {
        case task(ItemID)
        case page(topic: ItemID, fileName: String)
    }
    /// Edits waiting to be written (typing pauses). They show in `snapshot` at once, so the next change builds on
    /// them, and stay until their write is done.
    @ObservationIgnored private var waitingTasks: [ItemID: TaskItem] = [:]
    @ObservationIgnored private var waitingPages: [WriteKey: (topic: ItemID, page: KnowledgePage)] = [:]
    @ObservationIgnored private var waitingVersion: [WriteKey: Int] = [:]
    /// Body-only edits wait 0.6 s for the next keystroke (as on the Mac), so typing a note is one write, not one per
    /// key; `flushPendingWrites()` writes them at once when the app goes to the background.
    @ObservationIgnored private var pendingWrites:
        [WriteKey: (task: Task<Void, Never>, write: @Sendable (ContainerStore) async throws -> Void)] = [:]
    /// Tasks and pages deleted here: a last change their editor sends while closing is dropped, not written back.
    @ObservationIgnored private var deleted: Set<WriteKey> = []
    /// Writes run one after the other, so a snapshot from an older write never replaces a newer one.
    @ObservationIgnored private var writeChain: Task<Void, Never>?
    /// Changes made before the store is ready, run once it is.
    @ObservationIgnored private var beforeStart: [@Sendable (ContainerStore) async throws -> Void] = []
    @ObservationIgnored private var startup: Task<Void, Never>?
    @ObservationIgnored private var reloadDebounce: Task<Void, Never>?
    @ObservationIgnored private lazy var cloudWatcher = CloudChangeWatcher { [weak self] in self?.scheduleReload() }
    /// The one model of the app, shared with its intents (Siri, Shortcuts), which may run without a scene.
    static let shared = MobileModel()
    @ObservationIgnored private let logger = Logger(subsystem: "com.marcduerst.mina", category: "mobile")

    var theme: MinaTheme { snapshot.theme.flatMap(MinaTheme.init(rawValue:)) ?? .default }

    /// Starts once (the app's first scene, or an intent run without the app on screen); later calls wait for it.
    func start() async {
        if startup == nil { startup = Task { await startOnce() } }
        await startup?.value
    }

    /// Reads the container again: on launch, when the app comes to the front and on pull to refresh (iCloud cannot
    /// wake the app when a file changes, `specs/architecture.md`).
    func reload() async {
        guard let store else { return }
        await writeChain?.value
        do {
            show(try await store.load())
        } catch {
            report(error)
        }
        await refreshCalendar()
    }

    // MARK: Tasks

    /// Adds a task typed in the capture field: plain-word dates, `!`, `#tags` and `@list` are understood. `startsToday`
    /// gives it today as its start (captured on *Today*, so it shows there). Returns false when nothing is left to add
    /// (only tags, for example), so the field keeps the text.
    @discardableResult
    func quickAdd(_ text: String, to list: ListRef = .inbox, startsToday: Bool = false) -> Bool {
        let entry = QuickEntry.parse(text)
        guard !entry.title.isEmpty else { return false }
        let resolved = entry.resolved(in: quickEntryChoices)
        let list = resolved.list ?? list
        perform { store in
            try await store.addTask(title: resolved.title, to: list) { task in
                task.due = entry.due
                task.flagged = entry.flagged
                task.tags = entry.tags
                if startsToday, task.due == nil { task.start = .day(of: Date()) }
            }
        }
        return true
    }

    /// Ticks a task off or on; waiting notes are written first, so they cannot undo it.
    func toggle(_ task: TaskItem) {
        flush(.task(task.id))
        perform { try await $0.setDone(task.id, !task.isDone) }
    }

    func update(_ task: TaskItem) {
        let key = WriteKey.task(task.id)
        guard !deleted.contains(key) else { return }
        let written = snapshot.task(task.id)
        let merged = EditMerge.task(task, written: written, waiting: waitingTasks[task.id])
        var previous = written
        previous?.body = merged.body
        guard merged != written else { return }
        let write: @Sendable (ContainerStore) async throws -> Void = { try await $0.update(merged) }
        if previous == merged {
            waitingTasks[task.id] = merged
            showWaiting()
            debounce(key, write)
        } else {
            cancelPending(key)
            perform(write)
        }
    }

    func delete(_ task: TaskItem) {
        deleted.insert(.task(task.id))
        cancelPending(.task(task.id))
        perform { try await $0.delete(task.id) }
    }

    func move(_ task: TaskItem, to list: ListRef) {
        flush(.task(task.id))
        perform { try await $0.move(task.id, to: list) }
    }

    // MARK: Lists and groups

    func addList(_ title: String, group: ItemID? = nil) {
        perform { _ = try await $0.addList(title: title, group: group) }
    }
    func addGroup(_ title: String) { perform { _ = try await $0.addGroup(title: title) } }

    /// Deletes a list; its tasks go to the Inbox unless `withTasks`.
    func delete(_ list: TaskList, withTasks: Bool) {
        perform { try await $0.deleteList(list.id, movingTasksTo: withTasks ? nil : .inbox) }
    }

    /// Deletes a group; its lists stay, without group.
    func delete(_ group: ListGroup) { perform { try await $0.deleteGroup(group.id) } }

    func move(_ list: TaskList, toGroup group: ItemID?) {
        var moved = list
        moved.group = group
        let final = moved
        perform { try await $0.update(final) }
    }

    func rename(_ list: TaskList, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != list.title else { return }
        var renamed = list
        renamed.title = title
        let final = renamed
        perform { try await $0.update(final) }
    }

    /// The name of a list, "Inbox" for the built-in one.
    func title(of ref: ListRef) -> String {
        if case .list(let id) = ref { return snapshot.list(id)?.title ?? String(localized: "List") }
        return String(localized: "Inbox")
    }

    /// Whether the data stays on this iPhone: no iCloud container (not signed in, iCloud Drive off) and no folder
    /// chosen for development.
    var isLocalOnly: Bool {
        dataRoot?.kind == .folder && !CommandLine.arguments.contains { $0.hasPrefix("--data-root=") }
    }

    var listChoices: [(ref: ListRef, title: String)] {
        [(.inbox, String(localized: "Inbox"))] + snapshot.lists.map { (.list($0.id), $0.title) }
    }

    /// The choices `@list` in the capture field matches: the shown names, and "Inbox" also in other languages.
    var quickEntryChoices: [(ref: ListRef, title: String)] { listChoices + [(.inbox, "Inbox")] }

    /// The state of each task's latest run on any Mac, for the rows ("Running", "Needs you").
    var statuses: [ItemID: String] {
        snapshot.statuses.mapValues(\.state.label)
    }

    // MARK: Knowledge

    func addPage(_ title: String, to topicID: ItemID) {
        perform { _ = try await $0.addPage(title: title, to: topicID) }
    }
    func update(_ page: KnowledgePage, in topicID: ItemID) {
        let key = WriteKey.page(topic: topicID, fileName: page.fileName)
        guard !deleted.contains(key) else { return }
        let written = snapshot.topic(topicID)?.pages.first { $0.fileName == page.fileName }
        let merged = EditMerge.page(page, written: written, waiting: waitingPages[key]?.page)
        waitingPages[key] = (topicID, merged)
        showWaiting()
        debounce(key) { try await $0.update(merged, in: topicID) }
    }

    func deletePage(_ fileName: String, in topicID: ItemID) {
        let key = WriteKey.page(topic: topicID, fileName: fileName)
        deleted.insert(key)
        cancelPending(key)
        perform { try await $0.deletePage(fileName, in: topicID) }
    }

    // MARK: Writing

    /// Writes every waiting edit now (the app goes to the background) and asks iOS for the time to finish.
    func flushPendingWrites() {
        for key in Array(pendingWrites.keys) { flush(key) }
        guard let chain = writeChain else { return }
        let background = UIApplication.shared.beginBackgroundTask(withName: "Write Mina changes")
        Task {
            await chain.value
            UIApplication.shared.endBackgroundTask(background)
        }
    }

    /// Writes one waiting edit now instead of after the pause.
    private func flush(_ key: WriteKey) {
        guard let pending = pendingWrites.removeValue(forKey: key) else { return }
        pending.task.cancel()
        write(key, pending.write)
    }

    private func debounce(_ key: WriteKey, _ write: @escaping @Sendable (ContainerStore) async throws -> Void) {
        pendingWrites[key]?.task.cancel()
        waitingVersion[key, default: 0] += 1
        let task = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let self else { return }
            pendingWrites[key] = nil
            self.write(key, write)
        }
        pendingWrites[key] = (task, write)
    }

    /// Writes a waiting edit and forgets it once written, unless a newer edit replaced it meanwhile.
    private func write(_ key: WriteKey, _ action: @escaping @Sendable (ContainerStore) async throws -> Void) {
        let version = waitingVersion[key]
        perform(action) { [weak self] in
            guard let self, waitingVersion[key] == version else { return }
            forgetWaiting(key)
        }
    }

    private func cancelPending(_ key: WriteKey) {
        pendingWrites.removeValue(forKey: key)?.task.cancel()
        forgetWaiting(key)
    }

    private func forgetWaiting(_ key: WriteKey) {
        switch key {
        case .task(let id): waitingTasks[id] = nil
        case .page: waitingPages[key] = nil
        }
        waitingVersion[key] = nil
    }

    /// Runs a change through the store, after the changes before it; before the store is ready it is kept for later.
    func perform(
        _ action: @escaping @Sendable (ContainerStore) async throws -> Void, then done: (@MainActor () -> Void)? = nil
    ) {
        guard let store else {
            beforeStart.append(action)
            return
        }
        let previous = writeChain
        writeChain = Task {
            await previous?.value
            do {
                try await action(store)
                show(await store.current)
            } catch {
                report(error)
            }
            done?()
        }
    }

    /// Shows a snapshot with the edits that still wait on top.
    private func show(_ next: Snapshot) {
        snapshot = next
        showWaiting()
        rescheduleNotifications()
    }

    private func showWaiting() {
        for task in waitingTasks.values {
            guard let list = snapshot.listRef(of: task.id),
                let index = snapshot.tasks[list]?.firstIndex(where: { $0.id == task.id })
            else { continue }
            snapshot.tasks[list]?[index] = task
        }
        for (topicID, page) in waitingPages.values {
            guard let topic = snapshot.topics.firstIndex(where: { $0.id == topicID }),
                let index = snapshot.topics[topic].pages.firstIndex(where: { $0.fileName == page.fileName })
            else { continue }
            snapshot.topics[topic].pages[index] = page
        }
    }

    private func report(_ error: Error) {
        logger.error("Store error: \(error, privacy: .private)")
        errorMessage = error.localizedDescription
    }
}

/// Launch and following iCloud.
extension MobileModel {
    private func startOnce() async {
        let started = ContinuousClock.now
        await showLastState()
        let root = await Task.detached { DataRoot.resolve() }.value
        dataRoot = root
        root.remember()
        let store = ContainerStore(layout: ContainerLayout(root: root.url))
        do {
            try await store.prepare()
            show(try await store.load())
        } catch {
            report(error)
        }
        isLoading = false
        logger.info("Container read in \(ContinuousClock.now - started, privacy: .public)")
        self.store = store
        let queued = beforeStart
        beforeStart = []
        queued.forEach { perform($0) }
        if root.kind == .iCloud { cloudWatcher.start() }
        routeNotificationActions()
        await refreshCalendar()
        await startNotifications()
    }

    /// Shows what is on this iPhone at once, without waiting for the iCloud lookup or downloads; the coordinated read
    /// that follows brings it up to date.
    private func showLastState() async {
        guard !CommandLine.arguments.contains(where: { $0.hasPrefix("--data-root=") }), let root = DataRoot.lastICloud()
        else { return }
        let local = ContainerStore(layout: ContainerLayout(root: root.url), fileSystem: LocalSnapshotFileSystem())
        if let last = try? await local.load(), snapshot.lists.isEmpty, snapshot.allTasks.isEmpty {
            snapshot = last
        }
    }

    /// The app came to the front or went away: iCloud changes are followed only while it is in front.
    func setActive(_ active: Bool) {
        guard store != nil, dataRoot?.kind == .iCloud else { return }
        if active { cloudWatcher.start() } else { cloudWatcher.stop() }
    }

    /// Reloads once iCloud's changes settle (a download reports progress several times).
    private func scheduleReload() {
        reloadDebounce?.cancel()
        reloadDebounce = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await self?.reload()
        }
    }

    /// Waits until every change made so far is written (an intent answers only once its task is in the file).
    func waitForWrites() async {
        await writeChain?.value
    }
}
