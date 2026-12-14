import MinaCore

/// A titled group of tasks in a task list (for example *Overdue* or *This week*).
public struct TaskSection: Identifiable, Sendable {
    public var id: String
    public var title: String?
    public var tasks: [TaskItem]
    /// Collapsed by default (for example *Completed*).
    public var collapsible: Bool

    public init(id: String, title: String? = nil, tasks: [TaskItem], collapsible: Bool = false) {
        self.id = id
        self.title = title
        self.tasks = tasks
        self.collapsible = collapsible
    }
}

extension TaskSection {
    /// Whether a task stays in sight among `sections`: in a section that is not collapsed by default. A task ticked
    /// off moves into *Completed* (collapsed) or out of the view, and its detail should go with it.
    public static func keepsInSight(_ id: ItemID, in sections: [TaskSection]) -> Bool {
        sections.contains { !$0.collapsible && $0.tasks.contains { $0.id == id } }
    }
}
