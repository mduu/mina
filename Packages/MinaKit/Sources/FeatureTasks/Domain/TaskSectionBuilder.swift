import Foundation
import MinaCore
import MinaStore

/// The sections of *Today*, *Scheduled* and a list, shared by the Mac and the iOS app.
public struct TaskSectionBuilder {
    public var snapshot: Snapshot
    public var rules: PlanningRules

    public init(snapshot: Snapshot, rules: PlanningRules = PlanningRules()) {
        self.snapshot = snapshot
        self.rules = rules
    }

    public func today() -> [TaskSection] {
        let today = snapshot.allTasks.filter(rules.isInToday)
        let overdue = today.filter(rules.isOverdue)
        let rest = today.filter { !rules.isOverdue($0) }
        return [
            TaskSection(id: "overdue", title: String(localized: "Overdue"), tasks: sortedByDate(overdue)),
            TaskSection(
                id: "due", title: String(localized: "Due today"), tasks: sortedByDate(rest.filter { $0.due != nil })),
            TaskSection(
                id: "started",
                title: String(localized: "Started", comment: "Section of tasks whose start date has passed"),
                tasks: rest.filter { $0.due == nil }),
        ].filter { !$0.tasks.isEmpty }
    }

    public func scheduled() -> [TaskSection] {
        let tasks = snapshot.allTasks.filter { rules.bucket($0) != nil }
        return PlanningRules.Bucket.allCases.map { bucket in
            TaskSection(
                id: "\(bucket)", title: bucket.title, tasks: sortedByDate(tasks.filter { rules.bucket($0) == bucket }))
        }.filter { !$0.tasks.isEmpty }
    }

    /// A list: open tasks, those that start later and completed ones (both collapsible unless `collapsingLater` is
    /// off, as on the iPhone, which shows later tasks open).
    public func list(_ list: ListRef, collapsingLater: Bool = true) -> [TaskSection] {
        let tasks = snapshot.tasks(in: list)
        let open = tasks.filter { !$0.isDone && Self.isShownOpen($0, in: list) }
        let later = open.filter(rules.startsLater)
        var sections = [TaskSection(id: "open", tasks: open.filter { !rules.startsLater($0) })]
        if !later.isEmpty {
            sections.append(
                TaskSection(
                    id: "later", title: String(localized: "Starts later"), tasks: sortedByDate(later),
                    collapsible: collapsingLater))
        }
        let done = tasks.filter(\.isDone)
        if !done.isEmpty {
            sections.append(
                TaskSection(id: "done", title: String(localized: "Completed"), tasks: done, collapsible: true))
        }
        return sections
    }

    /// Whether an open task shows in its list: the Inbox holds what is not sorted yet, and a meeting note is sorted by
    /// its meeting (it shows there, and in a list it was put in).
    public static func isShownOpen(_ task: TaskItem, in list: ListRef) -> Bool {
        list != .inbox || task.meeting == nil
    }

    func sortedByDate(_ tasks: [TaskItem]) -> [TaskItem] {
        tasks.sorted {
            (rules.planningDate($0) ?? .distantFuture, $0.title) < (rules.planningDate($1) ?? .distantFuture, $1.title)
        }
    }
}
