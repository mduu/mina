import Foundation
import MinaCore

/// A task with a start time, placed as a block in the week calendar (its estimate long, else half an hour).
public struct TimedTask: Identifiable, Hashable, Sendable {
    public var task: TaskItem
    public var start: Date
    public var end: Date
    public var id: ItemID { task.id }
}

/// One day of the week calendar (`specs/ux_design.md` §2.1).
public struct WeekDayPlan: Identifiable, Hashable, Sendable {
    /// The start of the day.
    public var date: Date
    public var allDayEvents: [CalendarEvent] = []
    public var events: [CalendarEvent] = []
    public var timedTasks: [TimedTask] = []
    /// Open tasks planned for the day without a time; on today also the overdue ones.
    public var chips: [TaskItem] = []
    /// Chips whose due date has passed (started tasks on today are not overdue).
    public var overdue: Set<ItemID> = []
    public var plannedMinutes = 0
    /// Working time not taken by meetings; nil without calendar access.
    public var freeMinutes: Int?
    public var isToday = false

    public var id: Date { date }
    public var isOverbooked: Bool { freeMinutes.map { plannedMinutes > $0 } ?? false }
}

/// Builds the seven days of a week from meetings and tasks (pure, unit-tested).
public struct WeekPlan: Sendable {
    public var now: Date
    public var calendar: Calendar
    public var capacity: DayCapacity

    public init(now: Date = Date(), calendar: Calendar = .current, capacity: DayCapacity = DayCapacity()) {
        self.now = now
        self.calendar = calendar
        self.capacity = capacity
    }

    /// The first day of the week holding `date` (the locale's first weekday).
    public func weekStart(of date: Date) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    /// The days from `weekStart`. `events` nil means no calendar access: no meetings, no free time.
    public func days(from weekStart: Date, events: [CalendarEvent]?, tasks: [TaskItem]) -> [WeekDayPlan] {
        let rules = PlanningRules(now: now, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        let weekEnd = calendar.date(byAdding: .day, value: 7, to: weekStart) ?? weekStart
        // In the week of today, open tasks from earlier days are overdue: they show on today only.
        let holdsToday = weekStart <= today && today < weekEnd
        return (0..<7).compactMap { offset -> WeekDayPlan? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: weekStart),
                let next = calendar.date(byAdding: .day, value: 1, to: day)
            else { return nil }
            var plan = WeekDayPlan(date: day, isToday: day == today)
            let dayEvents = (events ?? []).filter { $0.start < next && $0.end > day && !$0.isDeclined }
            plan.allDayEvents = dayEvents.filter(\.isAllDay)
            plan.events = dayEvents.filter { !$0.isAllDay }
            for task in tasks where !task.isDone {
                guard let value = planningValue(task) else { continue }
                let date = value.date(in: calendar)
                let overdueToday = plan.isToday && date < today
                let onDay = date >= day && date < next && !(holdsToday && date < today)
                guard onDay || overdueToday else { continue }
                plan.plannedMinutes += task.estimate?.minutes ?? 0
                if value.hasTime, !overdueToday {
                    let minutes = max(task.estimate?.minutes ?? 30, 15)
                    plan.timedTasks.append(
                        TimedTask(task: task, start: date, end: date.addingTimeInterval(Double(minutes) * 60)))
                } else {
                    plan.chips.append(task)
                    if rules.isOverdue(task) { plan.overdue.insert(task.id) }
                }
            }
            plan.chips.sort {
                (rules.planningDate($0) ?? .distantFuture, $0.title) < (
                    rules.planningDate($1) ?? .distantFuture, $1.title
                )
            }
            plan.timedTasks.sort { $0.start < $1.start }
            if let events, day >= today {
                plan.freeMinutes = capacity.freeMinutes(
                    on: day, events: events.filter { $0.start < next && $0.end > day }, now: now, calendar: calendar
                )
            }
            return plan
        }
    }

    /// The earlier of start and due, keeping whether it has a time.
    private func planningValue(_ task: TaskItem) -> DateValue? {
        [task.start, task.due].compactMap { $0 }.min { $0.date(in: calendar) < $1.date(in: calendar) }
    }

    /// The date a task gets when dropped on `day`: at `minute` of the day when dropped on the time grid, else the
    /// day, keeping the time of day its planning date already had.
    public func start(for task: TaskItem, droppedOn day: Date, minute: Int? = nil) -> DateValue {
        if let minute, let date = calendar.date(byAdding: .minute, value: minute, to: calendar.startOfDay(for: day)) {
            return .moment(date)
        }
        if let value = planningValue(task), value.hasTime {
            let time = calendar.dateComponents([.hour, .minute], from: value.date(in: calendar))
            if let date = calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: day) {
                return .moment(date)
            }
        }
        return .day(of: day, in: calendar)
    }

    /// A task moved to `day` (and `minute` on the grid): the date that places it lands there and the other one moves
    /// by as many days, so start and due keep their distance. A task without dates gets a start.
    public func moved(_ task: TaskItem, droppedOn day: Date, minute: Int? = nil) -> TaskItem {
        var task = task
        let target = start(for: task, droppedOn: day, minute: minute)
        guard let planning = planningValue(task) else {
            task.start = target
            return task
        }
        let days =
            calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: planning.date(in: calendar)), to: calendar.startOfDay(for: day)
            ).day ?? 0
        func shift(_ value: DateValue?) -> DateValue? {
            guard let value else { return nil }
            if value == planning { return target }
            let date =
                calendar.date(byAdding: .day, value: days, to: value.date(in: calendar)) ?? value.date(in: calendar)
            return value.hasTime ? .moment(date) : .day(of: date, in: calendar)
        }
        task.start = shift(task.start)
        task.due = shift(task.due)
        return task
    }
}

/// Side-by-side lanes for overlapping blocks of one day (pure): each interval gets its lane and the number of
/// lanes in its group of overlapping intervals.
public enum TimeLanes {
    public static func assign(_ intervals: [(start: Date, end: Date)]) -> [(lane: Int, lanes: Int)] {
        let order = intervals.indices.sorted { intervals[$0].start < intervals[$1].start }
        var result = Array(repeating: (lane: 0, lanes: 1), count: intervals.count)
        var group: [Int] = []
        var laneEnds: [Date] = []
        var groupEnd = Date.distantPast
        func close() {
            for index in group { result[index].lanes = laneEnds.count }
            group = []
            laneEnds = []
        }
        for index in order {
            let item = intervals[index]
            if item.start >= groupEnd { close() }
            if let free = laneEnds.firstIndex(where: { $0 <= item.start }) {
                laneEnds[free] = item.end
                result[index].lane = free
            } else {
                laneEnds.append(item.end)
                result[index].lane = laneEnds.count - 1
            }
            group.append(index)
            groupEnd = max(groupEnd, item.end)
        }
        close()
        return result
    }
}
