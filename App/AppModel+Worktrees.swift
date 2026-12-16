import Foundation
import MinaCore
import MinaStore
import OSLog
import Platform

/// A row of the worktrees in the settings; `size` comes later (it walks every file).
struct WorktreeRow: Identifiable, Equatable {
    var entry: WorktreeCleaner.Entry
    var owner: String?
    var health: WorktreeCleaner.Health
    var size: Int64?
    var inUse: Bool

    var id: String { entry.id }
}

extension AppModel {
    private static let worktreeLog = Logger(subsystem: "com.marcduerst.mina", category: "worktrees")

    /// Mina's worktrees, noted with this window's data folder.
    var worktreeManager: WorktreeManager { WorktreeManager(dataRoot: dataRoot?.url) }

    /// The working repository of a task: of its contexts, the first working one, else the first.
    func workingRepository(for task: TaskItem) -> RepositoryRef? {
        let contexts = snapshot.effectiveContexts(of: task).compactMap { snapshot.context($0.id) }
        return contexts.lazy.compactMap(\.workingRepository).first ?? contexts.lazy.flatMap(\.repositories).first
    }

    /// Before a session continues in `directory`: marks its worktree used, or makes it again at the same path if it
    /// was cleaned up (Claude Code finds the conversation by its folder).
    func ensureWorktree(_ directory: URL) async throws {
        let managed = directory.standardizedFileURL.path.hasPrefix(
            worktreeManager.worktrees.standardizedFileURL.path + "/")
        if FileManager.default.fileExists(atPath: directory.path) {
            if managed { WorktreeManager.markUsed(directory) }
            return
        }
        // By the folder's name, not the session's task: a continued automation run has a task of its own.
        guard managed, let owner = WorktreeManager.ownerID(ofFolder: directory.lastPathComponent),
            let source = worktreeSource(of: owner)
        else { throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: directory.path]) }
        _ = try await worktreeManager.prepare(source.repository, taskID: owner, title: source.title, at: directory)
    }

    private func worktreeSource(of owner: ItemID) -> (repository: RepositoryRef, title: String)? {
        if let task = snapshot.task(owner) { return workingRepository(for: task).map { ($0, task.title) } }
        guard let automation = snapshot.automations.first(where: { $0.id == owner }) else { return nil }
        let contexts = snapshot.effectiveContexts(of: automation).compactMap { snapshot.context($0.id) }
        let repository =
            contexts.lazy.compactMap(\.workingRepository).first ?? contexts.lazy.flatMap(\.repositories).first
        return repository.map { ($0, automation.title) }
    }

    /// Whether a session or run works in the worktree, by Mina's own records; `WorktreeCleaner.remove` also asks
    /// the system for processes working in it.
    func isInUse(_ entry: WorktreeCleaner.Entry) -> Bool {
        var ids = startingSessions.union(runningAutomations)
        var directories: [URL] = []
        // Not `.idle` alone: after a crash, sessions are left idle without a process (a running one shows in
        // `terminals`, or to `lsof` in an external terminal).
        for record in sessions.sessions
        where terminals.isRunning(record.id) || (record.state.isActive && record.state != .idle) {
            ids.insert(record.taskID)
            // A continued automation run works in the automation's worktree, under a task of its own.
            directories.append(record.directory)
        }
        for run in snapshot.runs where run.state.isActive {
            ids.insert(run.automation)
            if let task = run.task { ids.insert(task) }
            if let directory = run.directory { directories.append(URL(filePath: directory)) }
        }
        // A linked session counts as open for 12 hours, as in the sessions overview; `lsof` sees one still running.
        let linkedSince = Date().addingTimeInterval(-12 * 3600)
        for status in snapshot.statuses.values where status.external && status.updated > linkedSince {
            if let directory = status.directory { directories.append(URL(filePath: directory)) }
        }
        return ids.contains(entry.ownerID) || directories.contains(where: entry.contains)
    }

    /// Where each worktree's owner stands. One missing from the container counts as done only when every file was
    /// read: an unreadable task file must not cost its worktree.
    private func worktreeOwners(done: ItemID?) -> @Sendable (ItemID) -> WorktreeCleaner.Owner {
        var owners: [ItemID: WorktreeCleaner.Owner] = [:]
        for task in snapshot.allTasks { owners[task.id] = task.isDone ? .done : .open }
        for automation in snapshot.automations { owners[automation.id] = .open }
        if let done { owners[done] = .done }
        let missing: WorktreeCleaner.Owner =
            snapshot.problems.isEmpty && !snapshot.allTasks.isEmpty ? .done : .unknown
        let known = owners
        return { known[$0] ?? missing }
    }

    /// This window's worktrees: those noted with its data folder, and on the normal one (iCloud) also older ones
    /// that never noted any.
    private func worktreeEntries() async -> [WorktreeCleaner.Entry] {
        guard let dataRoot else { return [] }
        let normal = dataRoot.kind == .iCloud && !CommandLine.arguments.contains { $0.hasPrefix("--data-root=") }
        return await WorktreeCleaner(manager: worktreeManager).inventory(dataRoot: dataRoot.url, unmarked: normal)
    }

    /// Removes the worktrees that are due (all, or only `taskID`'s), keeping those in use or with work in them.
    /// `done` is a task just ticked off, which the snapshot may not show yet.
    @discardableResult
    func cleanUpWorktrees(only taskID: ItemID? = nil, done: ItemID? = nil) async -> WorktreeCleaner.Report {
        // Before the container is read every task would look gone.
        guard loading == .ready else { return WorktreeCleaner.Report() }
        let entries = await worktreeEntries().filter { taskID == nil || $0.ownerID == taskID }
        let report = await WorktreeCleaner(manager: worktreeManager).cleanUp(
            entries, owner: worktreeOwners(done: done),
            isInUse: { entry in await MainActor.run { self.isInUse(entry) } })
        if !report.removed.isEmpty || !report.kept.isEmpty || !report.failed.isEmpty {
            Self.worktreeLog.info(
                """
                Worktrees removed: \(report.removed.count), kept with work: \(report.kept.count), \
                failed: \(report.failed.count)
                """)
        }
        return report
    }

    /// At launch and once a day after that.
    func cleanUpWorktreesOncePerDay(now: Date = Date()) {
        guard loading == .ready else { return }
        if let last = worktreesCleanedOn, Calendar.current.isDate(last, inSameDayAs: now) { return }
        worktreesCleanedOn = now
        Task { await cleanUpWorktrees() }
    }

    /// This window's worktrees, for the settings (without their sizes, see `worktreeSize`).
    func worktreeRows() async -> [WorktreeRow] {
        let cleaner = WorktreeCleaner(manager: worktreeManager)
        var rows: [WorktreeRow] = []
        for entry in await worktreeEntries() {
            let owner =
                snapshot.task(entry.ownerID)?.title ?? snapshot.automations.first { $0.id == entry.ownerID }?.title
            rows.append(
                WorktreeRow(
                    entry: entry, owner: owner, health: await cleaner.health(of: entry), inUse: isInUse(entry)))
        }
        return rows
    }

    func worktreeSize(_ entry: WorktreeCleaner.Entry) async -> Int64 {
        await WorktreeCleaner(manager: worktreeManager).size(of: entry)
    }

    /// Removes one worktree by hand; checked again here, as the row may be older than a session started since.
    func removeWorktree(_ entry: WorktreeCleaner.Entry) async {
        do {
            guard !isInUse(entry) else { throw WorktreeCleaner.CleanupError.inUse(entry.folder.path) }
            try await WorktreeCleaner(manager: worktreeManager).remove(entry)
        } catch WorktreeCleaner.CleanupError.inUse {
            errorMessage = String(localized: "The worktree is in use: a session, run or terminal works in it.")
        } catch WorktreeCleaner.CleanupError.wouldLoseWork {
            errorMessage = String(
                localized: "The worktree has work that is nowhere else: commit and push it, or remove it in git.")
        } catch {
            report(error)
        }
    }
}
