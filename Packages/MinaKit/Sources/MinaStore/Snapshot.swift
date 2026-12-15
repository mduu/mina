import Foundation
import MinaCore

/// The in-memory index of the container: what the UI, the CLI and the MCP server read (`specs/architecture.md` §4).
public struct Snapshot: Sendable, Equatable {
    public var groups: [ListGroup]
    public var lists: [TaskList]
    /// Tasks per list, in their order.
    public var tasks: [ListRef: [TaskItem]]
    /// Where each task's file is.
    public var taskFiles: [ItemID: URL]
    /// Files that could not be read, with the reason (shown, never silently dropped).
    public var problems: [URL: String]
    /// The theme from `mina.md` (`terracotta`, `amber`, `gold`); nil if not set.
    public var theme: String?
    /// The personal contexts from `mina.md`: the top of the inheritance.
    public var personalContexts: [ItemID] = []
    /// `remote-control` in `mina.md`: whether sessions start with Remote Control unless a group, list or task says
    /// otherwise.
    public var remoteControl: Bool?
    public var contexts: [ContextItem] = []
    public var topics: [KnowledgeTopic] = []
    /// The newest state of each task on any host.
    public var statuses: [ItemID: HostStatus] = [:]
    public var hosts: [HostInfo] = []
    public var automations: [Automation] = []
    /// Knowledge proposed by agents on every host, oldest first.
    public var proposals: [KnowledgeProposal] = []
    /// Automation runs of every host, newest first.
    public var runs: [AutomationRun] = []
    /// `run-retention-days` in `mina.md`: how long a host keeps the files of its automation runs (`0`: keep them).
    public var runRetentionDays = Snapshot.defaultRunRetentionDays
    public static let defaultRunRetentionDays = 30

    public init(
        groups: [ListGroup] = [], lists: [TaskList] = [], tasks: [ListRef: [TaskItem]] = [:],
        taskFiles: [ItemID: URL] = [:],
        problems: [URL: String] = [:]
    ) {
        self.groups = groups
        self.lists = lists
        self.tasks = tasks
        self.taskFiles = taskFiles
        self.problems = problems
    }

    public func tasks(in list: ListRef) -> [TaskItem] { tasks[list] ?? [] }

    public func list(_ id: ItemID) -> TaskList? { lists.first { $0.id == id } }

    /// The list a task is in.
    public func listRef(of taskID: ItemID) -> ListRef? {
        tasks.first { $0.value.contains { $0.id == taskID } }?.key
    }

    public func task(_ id: ItemID) -> TaskItem? {
        tasks.values.lazy.flatMap { $0 }.first { $0.id == id }
    }

    /// Lists of a group (nil: lists without a group), in order.
    public func lists(in group: ItemID?) -> [TaskList] {
        lists.filter { $0.group == group }
    }

    public var allTasks: [TaskItem] { tasks.values.flatMap { $0 } }

    public func context(_ id: ItemID) -> ContextItem? { contexts.first { $0.id == id } }

    public var contextsByID: [ItemID: ContextItem] {
        Dictionary(contexts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func topic(_ id: ItemID) -> KnowledgeTopic? { topics.first { $0.id == id } }

    public func group(_ id: ItemID) -> ListGroup? { groups.first { $0.id == id } }

    /// The contexts in effect for a list (settings → group → list).
    public func effectiveContexts(of list: ListRef) -> [ContextResolver.Effective] {
        guard case .list(let id) = list, let list = self.list(id) else {
            return ContextResolver.resolve(personal: personalContexts, group: nil, list: nil, task: nil)
        }
        let group = list.group.flatMap(self.group).map { ContextChoice(added: $0.contexts) }
        return ContextResolver.resolve(personal: personalContexts, group: group, list: list.contexts, task: nil)
    }

    /// The contexts in effect for a task (settings → group → list → task).
    public func effectiveContexts(of task: TaskItem) -> [ContextResolver.Effective] {
        let listRef = listRef(of: task.id) ?? .inbox
        var group: ContextChoice?
        var listChoice: ContextChoice?
        if case .list(let id) = listRef, let list = self.list(id) {
            group = list.group.flatMap(self.group).map { ContextChoice(added: $0.contexts) }
            listChoice = list.contexts
        }
        return ContextResolver.resolve(personal: personalContexts, group: group, list: listChoice, task: task.contexts)
    }

    /// The contexts in effect for an automation: the personal ones and its own. One that still runs a task uses the
    /// task's.
    public func effectiveContexts(of automation: Automation) -> [ContextResolver.Effective] {
        if automation.runsTask, let task = automation.task.flatMap(task) { return effectiveContexts(of: task) }
        return ContextResolver.resolve(
            personal: personalContexts, group: nil, list: nil, task: automation.contexts)
    }

    /// Whether a task's sessions start with Remote Control, and from which level (task → list → group → settings).
    public func remoteControl(of task: TaskItem) -> InheritedValue<Bool> {
        var list: TaskList?
        if case .list(let id) = listRef(of: task.id) ?? .inbox { list = self.list(id) }
        let group = list?.group.flatMap(self.group)
        return .resolve(
            task: task.remoteControl, list: list?.remoteControl, group: group?.remoteControl, settings: remoteControl,
            standard: false)
    }

    /// The same for a list's own setting: what it inherits from its group and the settings.
    public func remoteControl(inheritedBy list: TaskList) -> InheritedValue<Bool> {
        let group = list.group.flatMap(self.group)
        return .resolve(task: nil, list: nil, group: group?.remoteControl, settings: remoteControl, standard: false)
    }
}

extension Array where Element == TaskItem {
    /// Sorted for a list: open tasks by order, then done tasks, newest first.
    func sortedForList() -> [TaskItem] {
        sorted { lhs, rhs in
            switch (lhs.done, rhs.done) {
            case (nil, nil):
                return (lhs.order ?? "~", lhs.created) < (rhs.order ?? "~", rhs.created)
            case (nil, _?): return true
            case (_?, nil): return false
            case (let left?, let right?): return left > right
            }
        }
    }
}

extension Snapshot {
    /// The note linked to this meeting occurrence: its own note, or the open note of its series.
    public func meetingNote(for event: CalendarEvent) -> TaskItem? {
        let notes = allTasks.filter { $0.meeting != nil }
        return notes.first { $0.meeting?.matches(event) == true }
            ?? notes.first { !$0.isDone && $0.meeting?.series == true && $0.meeting?.event == event.externalID }
    }
}

extension Snapshot {
    /// The newest successful run of the briefing automation, shown on *Today*: only one started on `day`, since an
    /// older briefing describes a day that is over.
    public func briefingRun(on day: Date, calendar: Calendar = .current) -> AutomationRun? {
        guard let briefing = automations.first(where: \.briefing) else { return nil }
        return runs.first {
            $0.automation == briefing.id && $0.state == .done && calendar.isDate($0.started, inSameDayAs: day)
        }
    }
}
