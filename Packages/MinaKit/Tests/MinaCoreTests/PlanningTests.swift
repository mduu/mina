import Foundation
import Testing

@testable import MinaCore

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Zurich") ?? .current
    calendar.firstWeekday = 2
    return calendar
}()

private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? Date()
}

struct EffortTests {
    @Test(arguments: [("30m", 30), ("2h", 120), ("1h30m", 90), ("1d", 480), ("1w", 2400)])
    func parses(_ text: String, _ minutes: Int) {
        #expect(Effort(text)?.minutes == minutes)
    }

    @Test func formatsAndRejects() {
        #expect(Effort(minutes: 90).text == "1h30m")
        #expect(Effort(minutes: 480).text == "1d")
        #expect(Effort("soon") == nil)
        #expect(Effort("2") == nil)
    }
}

struct ReminderTests {
    @Test func parsesAllForms() {
        #expect(Reminder("-1d") == .fromDue(-86_400))
        #expect(Reminder("start-30m") == .fromStart(-1800))
        #expect(Reminder("2026-12-16T14:00:00+01:00").map { if case .at = $0 { true } else { false } } == true)
        #expect(Reminder("later") == nil)
        #expect(Reminder.fromDue(-7200).text == "-2h")
    }

    @Test func fireDateUsesDayTimeForDates() {
        let due = DateValue.day(year: 2026, month: 12, day: 18)
        let fire = Reminder.fromDue(-86_400).fireDate(start: nil, due: due, dayTime: (9, 0), calendar: calendar)
        #expect(fire == date(2026, 12, 17, 9))
    }
}

struct RecurrenceTests {
    @Test func weeklyFromDueMovesDueAndStartAndUnticksSteps() {
        let task = TaskItem(
            title: "Weekly report", start: .day(year: 2026, month: 12, day: 14),
            due: .day(year: 2026, month: 12, day: 16),
            repeatRule: RepeatRule(unit: .week), body: "- [x] a\n- [ ] b")
        let next = task.completing(at: date(2026, 12, 16, 17), calendar: calendar)
        #expect(next.done == nil)
        #expect(next.due == .day(year: 2026, month: 12, day: 23))
        #expect(next.start == .day(year: 2026, month: 12, day: 21))
        #expect(next.steps.map(\.isDone) == [false, false])
        #expect(next.lastDone == date(2026, 12, 16, 17))
    }

    @Test func weekdaysPickTheNextListedDay() {
        let rule = RepeatRule(unit: .week, on: [1, 4])  // Monday and Thursday
        #expect(rule.next(after: date(2026, 12, 14), calendar: calendar) == date(2026, 12, 17))  // Mon → Thu
        #expect(rule.next(after: date(2026, 12, 17), calendar: calendar) == date(2026, 12, 21))  // Thu → next Mon
    }

    @Test func fromDoneCountsFromCompletion() {
        let task = TaskItem(
            title: "Water plants", due: .day(year: 2026, month: 12, day: 1),
            repeatRule: RepeatRule(count: 2, unit: .week, from: .done))
        let next = task.completing(at: date(2026, 12, 10, 8), calendar: calendar)
        #expect(next.due == .day(year: 2026, month: 12, day: 24))
    }

    @Test func monthlyOnDaysAndUntil() {
        let rule = RepeatRule(unit: .month, on: [1, 15])
        #expect(rule.next(after: date(2026, 12, 3), calendar: calendar) == date(2026, 12, 15))
        #expect(rule.next(after: date(2026, 12, 20), calendar: calendar) == date(2027, 1, 1))
        let ending = TaskItem(
            title: "Ends", due: .day(year: 2026, month: 12, day: 20),
            repeatRule: RepeatRule(unit: .week, until: .day(year: 2026, month: 12, day: 24)))
        #expect(ending.completing(at: date(2026, 12, 20), calendar: calendar).isDone)
    }

    @Test func nonRecurringIsDone() {
        #expect(TaskItem(title: "Once").completing(at: date(2026, 12, 1), calendar: calendar).isDone)
    }
}

struct PlanningRulesTests {
    let rules = PlanningRules(now: date(2026, 12, 16, 10), calendar: calendar)  // a Wednesday

    @Test func today() {
        #expect(rules.isInToday(TaskItem(title: "due today", due: .day(year: 2026, month: 12, day: 16))))
        #expect(rules.isInToday(TaskItem(title: "overdue", due: .day(year: 2026, month: 12, day: 10))))
        #expect(rules.isInToday(TaskItem(title: "started", start: .day(year: 2026, month: 12, day: 15))))
        #expect(!rules.isInToday(TaskItem(title: "later", due: .day(year: 2026, month: 12, day: 17))))
        #expect(!rules.isInToday(TaskItem(title: "done", due: .day(year: 2026, month: 12, day: 16), done: Date())))
        #expect(!rules.isInToday(TaskItem(title: "no date")))
    }

    /// Regression: notes of past meetings sat in Today as overdue tasks to tick off.
    @Test func pastMeetingNotesAreNothingToDo() {
        func note(_ day: Int, _ hour: Int?) -> TaskItem {
            let at = date(2026, 12, day, hour ?? 0)
            return TaskItem(
                title: "Sync", due: hour == nil ? .day(of: at, in: calendar) : .moment(at),
                meeting: MeetingLink(event: "e", at: at, title: "Sync"))
        }
        for past in [note(15, 9), note(16, 9), note(15, nil)] {
            #expect(!rules.isInToday(past))
            #expect(!rules.isOverdue(past))
            #expect(rules.bucket(past) == nil)
        }
        // Coming meeting notes are reached through their meeting, not done on their own.
        #expect(!rules.isInToday(note(16, 14)))
        #expect(!rules.isInToday(note(16, nil)))
        #expect(rules.bucket(note(18, 9)) == nil)
    }

    @Test func startsLaterHidesFutureStarts() {
        #expect(rules.startsLater(TaskItem(title: "x", start: .day(year: 2026, month: 12, day: 17))))
        #expect(!rules.startsLater(TaskItem(title: "x", start: .day(year: 2026, month: 12, day: 16))))
    }

    @Test func buckets() {
        func bucket(_ day: Int, _ month: Int = 12, _ year: Int = 2026) -> PlanningRules.Bucket? {
            rules.bucket(TaskItem(title: "x", due: .day(year: year, month: month, day: day)))
        }
        #expect(bucket(10) == .overdue)
        #expect(bucket(20) == .thisWeek)
        #expect(bucket(23) == .nextWeek)
        #expect(bucket(5, 1, 2027) == .later)
        #expect(rules.bucket(TaskItem(title: "none")) == nil)
    }

    @Test func plannedEffort() {
        let tasks = [
            TaskItem(title: "a", estimate: Effort(minutes: 90)), TaskItem(title: "b"),
            TaskItem(title: "c", estimate: Effort("2h")),
        ]
        #expect(rules.plannedEffort(tasks).text == "3h30m")
    }
}

struct CapacityAndNotificationTests {
    @Test func freeMinutesSubtractMeetingsOnce() {
        let day = date(2026, 12, 16)
        let events = [
            CalendarEvent(
                externalID: "a", title: "A", start: date(2026, 12, 16, 9), end: date(2026, 12, 16, 10), calendarID: "c"),
            CalendarEvent(
                externalID: "b", title: "B", start: date(2026, 12, 16, 9, 30), end: date(2026, 12, 16, 11),
                calendarID: "c"),
            CalendarEvent(
                externalID: "d", title: "Declined", start: date(2026, 12, 16, 13), end: date(2026, 12, 16, 14),
                calendarID: "c", isDeclined: true),
            CalendarEvent(
                externalID: "e", title: "Holiday", start: day, end: date(2026, 12, 17), isAllDay: true, calendarID: "c"),
        ]
        #expect(DayCapacity().freeMinutes(on: day, events: events, calendar: calendar) == 9 * 60 - 120)
        #expect(
            DayCapacity().freeMinutes(on: day, events: events, now: date(2026, 12, 16, 15), calendar: calendar) == 120)
    }

    @Test func plansRemindersStartsAndDueHeadsUpInOrder() {
        let now = date(2026, 12, 16, 8)
        let tasks = [
            TaskItem(title: "Report", due: .day(year: 2026, month: 12, day: 18), reminders: [.fromDue(-3600)]),
            TaskItem(title: "Call", start: .moment(date(2026, 12, 16, 14))),
            TaskItem(title: "Done", due: .day(year: 2026, month: 12, day: 17), done: now),
            TaskItem(title: "Past", reminders: [.at(.moment(date(2026, 12, 15, 9)))]),
        ]
        let planned = NotificationPlanner.plan(tasks: tasks, now: now, calendar: calendar)
        #expect(planned.map(\.kind) == [.start, .dueAhead, .reminder])
        #expect(planned.map(\.fireDate) == [date(2026, 12, 16, 14), date(2026, 12, 17, 9), date(2026, 12, 18, 8)])
        #expect(Set(planned.map(\.id)).count == planned.count)
    }

    @Test func respectsDisabledKindsAndLimit() {
        let now = date(2026, 12, 16, 8)
        let tasks = (1...100).map {
            TaskItem(title: "T\($0)", start: .moment(date(2026, 12, 17, 8).addingTimeInterval(Double($0) * 60)))
        }
        var settings = NotificationSettings()
        #expect(
            NotificationPlanner.plan(tasks: tasks, settings: settings, now: now, limit: 60, calendar: calendar).count
                == 60)
        settings.enabledKinds = [.reminder]
        #expect(NotificationPlanner.plan(tasks: tasks, settings: settings, now: now, calendar: calendar).isEmpty)
    }
}
