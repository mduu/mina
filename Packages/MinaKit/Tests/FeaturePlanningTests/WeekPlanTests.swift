import Foundation
import MinaCore
import Testing

@testable import FeaturePlanning

struct WeekPlanTests {
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich") ?? .current
        calendar.firstWeekday = 2
        return calendar
    }

    func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)) ?? Date()
    }

    /// Wednesday 16 December 2026, 10:00; the week runs Monday 14 to Sunday 20.
    var plan: WeekPlan { WeekPlan(now: date(16, 10), calendar: calendar) }

    @Test func weekStartsOnTheLocalesFirstWeekday() {
        #expect(plan.weekStart(of: date(16, 10)) == date(14))
        #expect(plan.days(from: date(14), events: [], tasks: []).map(\.date).last == date(20))
    }

    @Test func placesTasksAsBlocksOrChipsAndOverdueOnToday() {
        let timed = TaskItem(title: "Review", start: .moment(date(17, 9)), estimate: Effort(minutes: 90))
        let chip = TaskItem(title: "Call", due: .day(year: 2026, month: 12, day: 18), estimate: Effort(minutes: 30))
        let overdue = TaskItem(title: "Late", due: .day(year: 2026, month: 12, day: 10))
        let done = TaskItem(title: "Done", due: .day(year: 2026, month: 12, day: 18), done: date(15))
        let days = plan.days(from: date(14), events: nil, tasks: [timed, chip, overdue, done])
        #expect(days[3].timedTasks.map(\.task.title) == ["Review"])
        #expect(days[3].timedTasks.first?.end == date(17, 10, 30))
        #expect(days[4].chips.map(\.title) == ["Call"])
        #expect(days[4].plannedMinutes == 30)
        #expect(days[2].isToday && days[2].chips.map(\.title) == ["Late"])
        // Regression: an overdue task from earlier this week showed on its day and on today.
        let monday = TaskItem(title: "Monday", due: .day(year: 2026, month: 12, day: 14))
        let week = plan.days(from: date(14), events: nil, tasks: [monday])
        #expect(week[0].chips.isEmpty && week[2].chips.map(\.title) == ["Monday"])
        #expect(week[2].overdue == [monday.id])
        // Regression: a task started earlier but due later showed as overdue on today.
        let started = TaskItem(
            title: "Started", start: .day(year: 2026, month: 12, day: 14), due: .day(year: 2026, month: 12, day: 18))
        let today = plan.days(from: date(14), events: nil, tasks: [started])[2]
        #expect(today.chips.map(\.title) == ["Started"] && today.overdue.isEmpty)
        #expect(days.allSatisfy { $0.freeMinutes == nil })
    }

    @Test func splitsMeetingsAndCountsFreeTime() {
        let meeting = CalendarEvent(
            externalID: "a", title: "Sync", start: date(17, 9), end: date(17, 11), calendarID: "work")
        let holiday = CalendarEvent(
            externalID: "b", title: "Holiday", start: date(18), end: date(19), isAllDay: true, calendarID: "work")
        let days = plan.days(from: date(14), events: [meeting, holiday], tasks: [])
        #expect(days[3].events == [meeting])
        #expect(days[3].freeMinutes == 7 * 60)
        #expect(days[4].allDayEvents == [holiday])
        #expect(days[0].freeMinutes == nil)
    }

    @Test func droppingKeepsTheTimeOrUsesTheGrid() {
        let timed = TaskItem(title: "Review", start: .moment(date(17, 9, 30)))
        #expect(plan.start(for: timed, droppedOn: date(19)) == .moment(date(19, 9, 30)))
        #expect(plan.start(for: TaskItem(title: "Call"), droppedOn: date(19)) == .day(year: 2026, month: 12, day: 19))
        #expect(plan.start(for: timed, droppedOn: date(19), minute: 14 * 60 + 15) == .moment(date(19, 14, 15)))
    }

    @Test func movingKeepsTheDistanceBetweenStartAndDue() {
        let task = TaskItem(
            title: "Prepare", start: .day(year: 2026, month: 12, day: 14), due: .moment(date(16, 17)))
        let moved = plan.moved(task, droppedOn: date(18))
        #expect(moved.start == .day(year: 2026, month: 12, day: 18))
        #expect(moved.due == .moment(date(20, 17)))
        let dueOnly = plan.moved(TaskItem(title: "Pay", due: .day(year: 2026, month: 12, day: 15)), droppedOn: date(17))
        #expect(dueOnly.due == .day(year: 2026, month: 12, day: 17) && dueOnly.start == nil)
        #expect(plan.moved(TaskItem(title: "Idea"), droppedOn: date(17)).start == .day(year: 2026, month: 12, day: 17))
    }

    @Test func overlappingBlocksShareLanes() {
        let lanes = TimeLanes.assign([
            (date(17, 9), date(17, 10)), (date(17, 9, 30), date(17, 11)), (date(17, 10), date(17, 10, 30)),
            (date(17, 12), date(17, 13)),
        ])
        #expect(lanes.map(\.lane) == [0, 1, 0, 0])
        #expect(lanes.map(\.lanes) == [2, 2, 2, 1])
    }
}

struct SideColumnsTests {
    @Test func keepTheirWidthWhileItFitsElseGiveWayDownToTheMinimum() {
        #expect(SideColumns.widths([280, 280], available: 1000, main: 300, minimum: 200) == [280, 280])
        #expect(SideColumns.widths([280, 240], available: 790, main: 300, minimum: 200) == [260, 230])
        #expect(SideColumns.widths([280, 280], available: 500, main: 300, minimum: 200) == [200, 200])
    }
}
