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
        case .week, .knowledge, .contexts, .hosts, .automations, nil:
            return []
        }
    }
}
