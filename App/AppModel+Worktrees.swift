import Foundation
import MinaCore
import OSLog
import Platform

/// A row of the worktrees in the settings.
struct WorktreeRow: Identifiable, Equatable {
    var entry: WorktreeCleaner.Entry
    var owner: String?
    var health: WorktreeCleaner.Health
    var size: Int64
    var inUse: Bool

    var id: String { entry.id }
}

extension AppModel {
    private static let worktreeLog = Logger(subsystem: "com.marcduerst.mina", category: "worktrees")

    /// What may not be removed now: tasks and automations with a session or run, and the folders they work in.
    private var worktreesInUse: (ids: Set<ItemID>, directories: [URL]) {
        var ids = startingSessions.union(runningAutomations)
        for record in sessions.sessions where record.state.isActive || terminals.isRunning(record.id) {
            ids.insert(record.taskID)
        }
        var directories: [URL] = []
        for run in snapshot.runs where run.state.isActive {
            ids.insert(run.automation)
            if let task = run.task { ids.insert(task) }
            if let directory = run.directory { directories.append(URL(filePath: directory)) }
        }
        for status in snapshot.statuses.values where status.external {
            if let directory = status.directory { directories.append(URL(filePath: directory)) }
        }
        return (ids, directories)
    }

    /// Open tasks and every automation: other owners are done or gone, and their worktrees due.
    private var worktreeOwnersOpen: Set<ItemID> {
        Set(snapshot.allTasks.filter { !$0.isDone }.map(\.id)).union(snapshot.automations.map(\.id))
    }

    /// Removes the worktrees that are due (all, or only `taskID`'s), keeping those in use or with work in them.
    @discardableResult
    func cleanUpWorktrees(only taskID: ItemID? = nil) async -> WorktreeCleaner.Report {
        // Before the container is read every task would look gone.
        guard loading == .ready else { return WorktreeCleaner.Report() }
        let inUse = worktreesInUse
        let report = await WorktreeCleaner().cleanUp(
            open: worktreeOwnersOpen, inUse: inUse.ids, openDirectories: inUse.directories, only: taskID)
        if !report.removed.isEmpty || !report.kept.isEmpty {
            Self.worktreeLog.info(
                "Worktrees removed: \(report.removed.count), kept with work: \(report.kept.count)")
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

    /// Mina's worktrees on this Mac, for the settings.
    func worktreeRows() async -> [WorktreeRow] {
        let cleaner = WorktreeCleaner()
        let inUse = worktreesInUse
        var rows: [WorktreeRow] = []
        for entry in await cleaner.inventory() {
            let owner =
                snapshot.task(entry.ownerID)?.title ?? snapshot.automations.first { $0.id == entry.ownerID }?.title
            let busy =
                inUse.ids.contains(entry.ownerID)
                || inUse.directories.contains { $0.path.hasPrefix(entry.folder.path) }
            rows.append(
                WorktreeRow(
                    entry: entry, owner: owner, health: await cleaner.health(of: entry),
                    size: await cleaner.size(of: entry), inUse: busy))
        }
        return rows
    }

    func removeWorktree(_ entry: WorktreeCleaner.Entry) async {
        do {
            try await WorktreeCleaner().remove(entry)
        } catch {
            report(error)
        }
    }
}
