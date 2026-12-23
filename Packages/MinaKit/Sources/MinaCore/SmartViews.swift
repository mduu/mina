import Foundation

/// The rules of the planning views (`specs/projectidea.md` §5.9): what *Today* and *Scheduled* show.
public struct PlanningRules: Sendable {
    public var now: Date
    public var calendar: Calendar

    public init(now: Date = Date(), calendar: Calendar = .current) {
        self.now = now
        self.calendar = calendar
    }

    /// Sections of *Scheduled*.
    public enum Bucket: Int, CaseIterable, Sendable, Comparable {
        case overdue, thisWeek, nextWeek, later

        public var title: String {
            switch self {
            case .overdue: String(localized: "Overdue")
            case .thisWeek: String(localized: "This week")
            case .nextWeek: String(localized: "Next week")
            case .later: String(localized: "Later", comment: "Section of Scheduled: after next week")
            }
        }

        public static func < (lhs: Bucket, rhs: Bucket) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    private var endOfToday: Date {
        calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
    }

    /// An open task that is something to do: not done and not a meeting note (a note belongs to its meeting). The one
    /// rule for the planning views and for what agents are told is open.
    public func isToDo(_ task: TaskItem) -> Bool {
        !task.isDone && task.meeting == nil
    }

    /// Open tasks that started, are due today or are overdue.
    /// Meeting notes are not in it: they are reached through their meeting, not done on their own.
    public func isInToday(_ task: TaskItem) -> Bool {
        guard isToDo(task) else { return false }
        if let start = task.start, start.date(in: calendar) < endOfToday { return true }
        if let due = task.due, due.date(in: calendar) < endOfToday { return true }
        return false
    }

    /// Whether the due date has passed.
    public func isOverdue(_ task: TaskItem) -> Bool {
        guard !task.isDone, !isPastMeetingNote(task), let due = task.due else { return false }
        return due.hasTime ? due.date(in: calendar) < now : due.date(in: calendar) < calendar.startOfDay(for: now)
    }

    /// The note of a meeting that has begun (an all-day one: its day is over). It stays in its list, where ticking it
    /// off keeps it as minutes, but it is nothing to do any more: never overdue. (No meeting note is in *Today* or
    /// *Scheduled*: they are reached through their meeting.)
    public func isPastMeetingNote(_ task: TaskItem) -> Bool {
        guard let link = task.meeting else { return false }
        if task.due?.hasTime == false { return link.at < calendar.startOfDay(for: now) }
        return link.at <= now
    }

    /// A task whose start lies in the future: not in *Today*, hidden in its list's default view.
    public func startsLater(_ task: TaskItem) -> Bool {
        guard !task.isDone, let start = task.start else { return false }
        return start.date(in: calendar) >= endOfToday
    }

    /// The section of *Scheduled* for an open task with a start or due date; nil for tasks without dates.
    public func bucket(_ task: TaskItem) -> Bucket? {
        guard isToDo(task), let date = planningDate(task) else { return nil }
        if isOverdue(task) { return .overdue }
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now) else { return .later }
        if date < thisWeek.end { return .thisWeek }
        guard let nextWeekStart = calendar.date(byAdding: .weekOfYear, value: 1, to: thisWeek.start),
            let nextWeek = calendar.dateInterval(of: .weekOfYear, for: nextWeekStart)
        else { return .later }
        return date < nextWeek.end ? .nextWeek : .later
    }

    /// The date a task is planned by: the earlier of start and due.
    public func planningDate(_ task: TaskItem) -> Date? {
        [task.start, task.due].compactMap { $0?.date(in: calendar) }.min()
    }

    /// Sum of the estimates of `tasks`.
    public func plannedEffort(_ tasks: [TaskItem]) -> Effort {
        Effort(minutes: tasks.compactMap(\.estimate?.minutes).reduce(0, +))
    }
}
