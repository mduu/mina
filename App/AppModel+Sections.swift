import FeatureTasks
import Foundation
import MinaCore

/// The task sections of the sidebar entries (lists, Today, Scheduled, Needs you).
extension AppModel {
    /// The sections of the selected sidebar entry.
    func sections(rules: PlanningRules = PlanningRules()) -> [TaskSection] {
        let builder = TaskSectionBuilder(snapshot: snapshot, rules: rules)
        switch selection {
        case .inbox: return builder.list(.inbox)
        case .list(let id): return builder.list(.list(id))
        case .today: return builder.today()
        case .scheduled: return builder.scheduled()
        case .needsYou:
            let ids = Set(sessions.needingYou.map(\.taskID))
            return [TaskSection(id: "needs", tasks: snapshot.allTasks.filter { ids.contains($0.id) })]
        case .week, .knowledge, .contexts, .hosts, .automations, .sessions, nil:
            return []
        }
    }
}

extension AppModel {
    /// Ticks a task off or opens it again. A task that leaves sight takes its detail with it: the detail column stays
    /// empty until something else is selected.
    func toggle(_ task: TaskItem) {
        guard let store else { return }
        Task {
            do {
                try await store.setDone(task.id, !task.isDone)
                snapshot = await store.current
                rescheduleNotifications()
                // A task ticked off takes its worktree with it, unless there is work in it.
                if !task.isDone { await cleanUpWorktrees(only: task.id) }
                if !task.isDone, selectedTaskID == task.id, showsTaskSections,
                    !TaskSection.keepsInSight(task.id, in: sections())
                {
                    selectedTaskID = nil
                }
            } catch {
                report(error)
            }
        }
    }

    /// The selection shows task sections (not the week, knowledge or settings-like views).
    fileprivate var showsTaskSections: Bool {
        switch selection {
        case .inbox, .list, .today, .scheduled, .needsYou: true
        default: false
        }
    }
}
