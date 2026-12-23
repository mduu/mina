import Foundation
import MinaCore
import MinaStore

/// The briefing on top of *Today* (`specs/ux_design.md` §2.1), worked out by Mina from the tasks, the calendar and the
/// sessions: no agent, so it is there at once and follows every change. An AI note can be added to it.
public struct DayBriefing: Equatable, Sendable {
    public enum Greeting: Sendable { case morning, afternoon, evening }

    /// Why an item is in the briefing; the view words it.
    public enum Reason: Equatable, Sendable {
        /// A session asks something (its question, if it wrote one).
        case needsYou(question: String?)
        case overdue(due: Date)
        /// Due today at a time.
        case dueAt(Date)
        case dueToday
        /// Started, without a due date, and flagged.
        case flagged
        /// Not planned for today: due or starting in the next days.
        case upcoming(Date)
        /// Due this week and big (an estimate of 2 h or more, or several open steps): better not begun on the day.
        case startEarly(due: Date, estimate: Effort?, openSteps: Int)
    }

    public struct Item: Identifiable, Equatable, Sendable {
        public var taskID: ItemID
        public var title: String
        public var kind: TaskKind
        public var reason: Reason
        /// The list it is in (`Inbox` for the Inbox).
        public var list: String
        public var id: String { "\(taskID.rawValue)-\(reason.key)" }
    }

    public struct Meeting: Equatable, Sendable {
        /// `CalendarEvent.id`, to open it.
        public var eventID: String
        public var title: String
        public var start: Date
        public var end: Date
        public var isOnline: Bool
    }

    public var greeting: Greeting
    public var day: Date
    /// Meetings that have not ended yet today.
    public var meetingsLeft: Int
    /// The next or current meeting.
    public var nextMeeting: Meeting?
    /// Open tasks on *Today*.
    public var openCount: Int
    /// Tasks ticked off today.
    public var doneToday: Int

    public var planned: Effort
    /// Free time between today's meetings; nil without a calendar.
    public var freeMinutes: Int?
    /// What to do today, the most pressing first.
    public var focus: [Item]
    public var startEarly: [Item]
    /// Shown only when the day has room for it.
    public var upcoming: [Item]
    /// Open tasks in the Inbox without a date: nothing plans them yet, they wait to be sorted.
    public var inboxToSort = 0

    /// The sessions of `focus` that wait for an answer: what the band above *Today*'s tasks names, since the tasks
    /// below it list the rest of `focus` already.
    public var waiting: [Item] {
        focus.filter {
            if case .needsYou = $0.reason { return true }
            return false
        }
    }

    /// Nothing open on *Today* and no session waiting for an answer.
    public var isAllDone: Bool { openCount == 0 && focus.isEmpty }
    public var isOverbooked: Bool { freeMinutes.map { planned.minutes > $0 } ?? false }
}

extension DayBriefing.Reason {
    fileprivate var key: String {
        switch self {
        case .needsYou: "needs"
        case .overdue: "overdue"
        case .dueAt: "at"
        case .dueToday: "today"
        case .flagged: "flagged"
        case .upcoming: "upcoming"
        case .startEarly: "early"
        }
    }
}

/// Works out the briefing; pure, so the Mac and the iPhone show the same.
public struct DayBriefingBuilder {
    public var snapshot: Snapshot
    public var events: [CalendarEvent]
    public var freeMinutes: Int?
    public var rules: PlanningRules
    /// The most items per part.
    public var limit = 5
    public var includesStartEarly = true
    public var includesUpcoming = true

    public init(snapshot: Snapshot, events: [CalendarEvent], freeMinutes: Int?, rules: PlanningRules = PlanningRules())
    {
        self.snapshot = snapshot
        self.events = events
        self.freeMinutes = freeMinutes
        self.rules = rules
    }

    public func build() -> DayBriefing {
        let tasks = snapshot.allTasks
        let today = tasks.filter(rules.isInToday)
        let focus = focusItems(today)
        let early = includesStartEarly ? startEarlyItems(tasks) : []
        let planned = rules.plannedEffort(today)
        let roomLeft = freeMinutes.map { planned.minutes < $0 } ?? true
        let shown = Set(focus.map(\.taskID) + early.map(\.taskID))
        return DayBriefing(
            greeting: greeting,
            day: rules.now,
            meetingsLeft: meetings.count,
            nextMeeting: meetings.first.map {
                .init(eventID: $0.id, title: $0.title, start: $0.start, end: $0.end, isOnline: $0.url != nil)
            },
            openCount: today.count,
            // A repeating task ticked off today has a new date and `lastDone`, not `done`.
            doneToday: tasks.filter { task in
                [task.done, task.lastDone].contains {
                    $0.map { rules.calendar.isDate($0, inSameDayAs: rules.now) } ?? false
                }
            }.count,
            planned: planned,
            freeMinutes: freeMinutes,
            focus: focus,
            startEarly: early,
            upcoming: includesUpcoming && (roomLeft || today.isEmpty) ? upcomingItems(tasks, excluding: shown) : [],
            inboxToSort: snapshot.tasks(in: .inbox).filter {
                !$0.isDone && $0.meeting == nil && rules.planningDate($0) == nil
            }
            .count
        )
    }

    private var greeting: DayBriefing.Greeting {
        switch rules.calendar.component(.hour, from: rules.now) {
        case ..<11: .morning
        case ..<17: .afternoon
        default: .evening
        }
    }

    /// Today's meetings that have not ended, in order.
    private var meetings: [CalendarEvent] {
        events.filter { $0.isBusy && $0.end > rules.now && rules.calendar.isDate($0.start, inSameDayAs: rules.now) }
            .sorted { $0.start < $1.start }
    }

    private func focusItems(_ today: [TaskItem]) -> [DayBriefing.Item] {
        let waiting = snapshot.statuses.values.filter { $0.state == .needsYou }
        let needs: [DayBriefing.Item] = waiting.sorted { $0.updated > $1.updated }.compactMap { status in
            snapshot.allTasks.first { $0.id == status.taskID && !$0.isDone }
                .map { item($0, .needsYou(question: status.question)) }
        }
        let asked = Set(needs.map(\.taskID))
        struct Ranked {
            var rank: Int
            var date: Date
            var item: DayBriefing.Item
        }
        let rest: [Ranked] = today.filter { !asked.contains($0.id) }
            .compactMap { task in
                let due = task.due?.date(in: rules.calendar)
                if rules.isOverdue(task), let due {
                    return Ranked(rank: 0, date: due, item: item(task, .overdue(due: due)))
                }
                // Started with a due date on a later day: not due today, only flagged ones are named.
                if let value = task.due, let due, rules.calendar.isDate(due, inSameDayAs: rules.now) {
                    if value.hasTime { return Ranked(rank: 1, date: due, item: item(task, .dueAt(due))) }
                    return Ranked(rank: task.flagged ? 2 : 3, date: due, item: item(task, .dueToday))
                }
                if task.flagged { return Ranked(rank: 4, date: rules.now, item: item(task, .flagged)) }
                return nil
            }
        let ordered = rest.sorted { ($0.rank, $0.date) < ($1.rank, $1.date) }.map(\.item)
        return Array((needs + ordered).prefix(limit))
    }

    private func startEarlyItems(_ tasks: [TaskItem]) -> [DayBriefing.Item] {
        let horizon = day(after: 7)
        return
            tasks
            .filter { !$0.isDone && $0.meeting == nil && !rules.isInToday($0) }
            .compactMap { task -> (Date, DayBriefing.Item)? in
                guard let due = task.due?.date(in: rules.calendar), due < horizon else { return nil }
                let open = task.steps.filter { !$0.isDone }.count
                guard (task.estimate?.minutes ?? 0) >= 120 || open >= 3 else { return nil }
                return (due, item(task, .startEarly(due: due, estimate: task.estimate, openSteps: open)))
            }
            .sorted { $0.0 < $1.0 }.prefix(3).map(\.1)
    }

    private func upcomingItems(_ tasks: [TaskItem], excluding shown: Set<ItemID>) -> [DayBriefing.Item] {
        let horizon = day(after: 3)
        return
            tasks
            .filter { !$0.isDone && $0.meeting == nil && !rules.isInToday($0) && !shown.contains($0.id) }
            .compactMap { task -> (Date, DayBriefing.Item)? in
                guard let date = rules.planningDate(task), date < horizon else { return nil }
                return (date, item(task, .upcoming(date)))
            }
            .sorted { $0.0 < $1.0 }.prefix(3).map(\.1)
    }

    /// The start of the day `days` after today.
    private func day(after days: Int) -> Date {
        let start = rules.calendar.startOfDay(for: rules.now)
        return rules.calendar.date(byAdding: .day, value: days + 1, to: start) ?? start
    }

    private func item(_ task: TaskItem, _ reason: DayBriefing.Reason) -> DayBriefing.Item {
        DayBriefing.Item(
            taskID: task.id, title: task.title,
            kind: TaskKind(
                task, pullRequest: snapshot.statuses[task.id]?.pullRequest,
                hasSession: snapshot.statuses[task.id] != nil),
            reason: reason, list: listTitle(of: task.id))
    }

    private func listTitle(of id: ItemID) -> String {
        switch snapshot.listRef(of: id) {
        case .list(let list): snapshot.list(list)?.title ?? ""
        case .inbox: String(localized: "Inbox")
        case nil: ""
        }
    }
}
