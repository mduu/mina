import Foundation
import MinaCore
import MinaStore

/// Reloading from disk and writing typed notes: reloads wait for file events to settle, notes are written after a
/// short pause and flushed when Mina quits.
extension AppModel {
    /// Reloads after changes on disk, but not for files only this Mac writes (its sessions' status, its runs, its
    /// host file): the store has them already, and a working session writes its status often.
    func filesChanged(_ paths: [String]) {
        guard let root = dataRoot?.url, let host else { return scheduleReload() }
        if !paths.isEmpty, paths.allSatisfy({ OwnWrites.isOwn($0, root: root, hostID: host.id) }) { return }
        scheduleReload()
    }

    /// Reloads once file events settle (a run writing every second would otherwise reload the container each time).
    func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await self?.reload()
        }
    }

    func reload() async {
        guard let store else { return }
        do {
            let previous = snapshot.runs
            try await store.load()
            // The store's current state, not the loaded one: a write that finished meanwhile is newer.
            snapshot = await store.current
            rescheduleNotifications()
            pickUpTasks()
            noticeHelperRuns(previous: previous)
        } catch {
            report(error)
        }
    }

    /// Writes a task. Text edits (notes typed key by key) are written after a short pause, not on every key.
    func update(_ task: TaskItem) {
        // A change made while typed notes still wait keeps them (the editor builds it on the written task).
        let written = snapshot.task(task.id)
        let merged = EditMerge.task(task, written: written, waiting: waitingUpdates[task.id])
        let onlyBodyChanged: Bool = {
            guard var previous = written else { return false }
            previous.body = merged.body
            return previous == merged
        }()
        pendingUpdates[task.id]?.cancel()
        guard onlyBodyChanged else {
            waitingUpdates[task.id] = nil
            perform { try await $0.update(merged) }
            return
        }
        waitingUpdates[task.id] = merged
        pendingUpdates[task.id] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let self else { return }
            waitingUpdates[task.id] = nil
            perform { try await $0.update(merged) }
        }
    }

    /// Writes typed notes that still wait for their pause at once (quitting must not drop them) and waits for it.
    func flushPendingUpdates() async {
        guard let store else { return }
        let waiting = Array(waitingUpdates.values)
        pendingUpdates.values.forEach { $0.cancel() }
        pendingUpdates = [:]
        waitingUpdates = [:]
        for task in waiting { try? await store.update(task) }
    }
}
