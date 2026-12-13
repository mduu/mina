import Foundation

/// A local notification Mina schedules (`specs/architecture.md` §15). The identifier is stable, so rescheduling
/// replaces instead of duplicating.
public struct PlannedNotification: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable, CaseIterable {
        case reminder
        case start
        case dueAhead
        case meeting
    }

    public var id: String
    public var kind: Kind
    public var fireDate: Date
    public var title: String
    public var body: String
    /// The task it belongs to, for the actions (Done, Snooze, Open).
    public var taskID: ItemID?

    public init(id: String, kind: Kind, fireDate: Date, title: String, body: String, taskID: ItemID?) {
        self.id = id
        self.kind = kind
        self.fireDate = fireDate
        self.title = title
        self.body = body
        self.taskID = taskID
    }
}

/// Settings of the notifications (`mina.md` and per device).
public struct NotificationSettings: Sendable, Equatable {
    /// Time used for dates without time.
    public var dayTime: (hour: Int, minute: Int)
    /// Heads-up before a due date, in seconds; 0 turns it off.
    public var dueAhead: Int
    public var enabledKinds: Set<PlannedNotification.Kind>

    public init(
        dayTime: (hour: Int, minute: Int) = (9, 0), dueAhead: Int = 86_400,
        enabledKinds: Set<PlannedNotification.Kind> = Set(PlannedNotification.Kind.allCases)
    ) {
        self.dayTime = dayTime
        self.dueAhead = dueAhead
        self.enabledKinds = enabledKinds
    }

    public static func == (lhs: NotificationSettings, rhs: NotificationSettings) -> Bool {
        lhs.dayTime == rhs.dayTime && lhs.dueAhead == rhs.dueAhead && lhs.enabledKinds == rhs.enabledKinds
    }
}

/// Works out which notifications to schedule: the nearest `limit` in the future (the system keeps at most 64).
public enum NotificationPlanner {
    public static func plan(
        tasks: [TaskItem], meetingsWithNotes: [(CalendarEvent, ItemID)] = [],
        settings: NotificationSettings = NotificationSettings(),
        now: Date = Date(), limit: Int = 60, calendar: Calendar = .current
    ) -> [PlannedNotification] {
        var planned: [PlannedNotification] = []
        func atDayTime(_ value: DateValue) -> Date {
            if value.hasTime { return value.date(in: calendar) }
            return calendar.date(
                bySettingHour: settings.dayTime.hour, minute: settings.dayTime.minute, second: 0,
                of: value.date(in: calendar))
                ?? value.date(in: calendar)
        }
        for task in tasks where !task.isDone {
            let id = task.id.rawValue
            if settings.enabledKinds.contains(.reminder) {
                for (index, reminder) in task.reminders.enumerated() {
                    if let date = reminder.fireDate(
                        start: task.start, due: task.due, dayTime: settings.dayTime, calendar: calendar)
                    {
                        planned.append(
                            PlannedNotification(
                                id: "reminder-\(id)-\(index)", kind: .reminder, fireDate: date, title: task.title,
                                body: String(localized: "Reminder", comment: "Notification body"), taskID: task.id))
                    }
                }
            }
            if settings.enabledKinds.contains(.start), let start = task.start, start.hasTime {
                planned.append(
                    PlannedNotification(
                        id: "start-\(id)", kind: .start, fireDate: start.date(in: calendar), title: task.title,
                        body: String(localized: "Time to start", comment: "Notification body"), taskID: task.id))
            }
            if settings.enabledKinds.contains(.dueAhead), settings.dueAhead > 0, let due = task.due {
                let date = atDayTime(due).addingTimeInterval(-TimeInterval(settings.dueAhead))
                let text =
                    settings.dueAhead == 86_400 ? String(localized: "Due tomorrow") : String(localized: "Due soon")
                planned.append(
                    PlannedNotification(
                        id: "due-\(id)", kind: .dueAhead, fireDate: date, title: task.title, body: text, taskID: task.id
                    ))
            }
        }
        if settings.enabledKinds.contains(.meeting) {
            for (event, noteID) in meetingsWithNotes where event.isBusy {
                planned.append(
                    PlannedNotification(
                        id: "meeting-\(event.id)", kind: .meeting, fireDate: event.start.addingTimeInterval(-120),
                        title: event.title, body: String(localized: "Starts in 2 minutes – your note is ready"),
                        taskID: noteID))
            }
        }
        return Array(planned.filter { $0.fireDate > now }.sorted { $0.fireDate < $1.fireDate }.prefix(limit))
    }
}
