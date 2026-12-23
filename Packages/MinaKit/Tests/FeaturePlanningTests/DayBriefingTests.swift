import Foundation
import MinaCore
import MinaStore
import Testing

@testable import FeaturePlanning

struct DayBriefingTests {
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich") ?? .current
        return calendar
    }

    func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)) ?? Date()
    }

    func day(_ day: Int) -> DateValue { .day(year: 2026, month: 12, day: day) }

    /// Tuesday 15 December 2026, 8:00.
    var rules: PlanningRules { PlanningRules(now: date(15, 8), calendar: calendar) }

    func snapshot(_ tasks: [TaskItem]) -> Snapshot {
        Snapshot(tasks: [.inbox: tasks])
    }

    @Test func focusPutsQuestionsFirstThenOverdueThenTimedThenTheRest() {
        let asking = TaskItem(title: "Cap retries", due: day(16))
        let overdue = TaskItem(title: "Explain timeouts", due: day(14))
        let timed = TaskItem(title: "Answer the review", due: .moment(date(15, 13)))
        let plain = TaskItem(title: "Water the plants", due: day(15))
        let flagged = TaskItem(title: "Collect documents", start: day(12), flagged: true)
        let started = TaskItem(title: "Read the book", start: day(12))
        var snapshot = snapshot([plain, timed, overdue, asking, flagged, started])
        snapshot.statuses[asking.id] = HostStatus(
            taskID: asking.id, hostID: "mac", state: .needsYou, updated: date(15, 7), question: "Alert whom?")
        let briefing = DayBriefingBuilder(snapshot: snapshot, events: [], freeMinutes: nil, rules: rules).build()
        #expect(briefing.focus.map(\.title) == [asking, overdue, timed, plain, flagged].map(\.title))
        #expect(briefing.focus.first?.reason == .needsYou(question: "Alert whom?"))
        #expect(briefing.openCount == 5)
        #expect(briefing.greeting == .morning)
    }

    /// Regression: the band above *Today* named the tasks due today, which the list below it shows too.
    @Test func theBandNamesOnlyWaitingSessionsBesideTheTasks() {
        let asking = TaskItem(title: "Cap retries", due: day(16))
        let plain = TaskItem(title: "Water the plants", due: day(15))
        var snapshot = snapshot([plain, asking])
        snapshot.statuses[asking.id] = HostStatus(
            taskID: asking.id, hostID: "mac", state: .needsYou, updated: date(15, 7), question: "Alert whom?")
        let briefing = DayBriefingBuilder(snapshot: snapshot, events: [], freeMinutes: nil, rules: rules).build()
        #expect(briefing.focus.map(\.title) == ["Cap retries", "Water the plants"])
        #expect(briefing.waiting.map(\.title) == ["Cap retries"])
    }

    @Test func bigTasksDueThisWeekAreToStartEarlyAndTheNextDaysComeUpWhenTheDayHasRoom() {
        let big = TaskItem(title: "Write the proposal", due: day(18), estimate: Effort(minutes: 240))
        let steps = TaskItem(title: "Move", due: day(20), body: "- [ ] Pack\n- [ ] Clean\n- [ ] Hand over\n")
        let later = TaskItem(title: "Plan the trip", due: day(30), estimate: Effort(minutes: 300))
        let tomorrow = TaskItem(title: "Call Alex", due: day(16))
        let small = TaskItem(title: "Buy milk", start: day(17))
        let today = TaskItem(title: "Today", due: day(15), estimate: Effort(minutes: 60))
        let snapshot = snapshot([big, steps, later, tomorrow, small, today])
        let roomy = DayBriefingBuilder(snapshot: snapshot, events: [], freeMinutes: 300, rules: rules).build()
        #expect(roomy.startEarly.map(\.title) == ["Write the proposal", "Move"])
        #expect(roomy.upcoming.map(\.title) == ["Call Alex", "Buy milk"])
        #expect(roomy.upcoming.first?.kind == .call)
        let full = DayBriefingBuilder(snapshot: snapshot, events: [], freeMinutes: 30, rules: rules).build()
        #expect(full.isOverbooked)
        #expect(full.upcoming.isEmpty)
    }

    @Test func aStartedTaskDueLaterIsNotDueToday() {
        let later = TaskItem(title: "Prepare the talk", start: day(12), due: .moment(date(18, 14)))
        let flagged = TaskItem(title: "Flagged", start: day(12), due: day(19), flagged: true)
        let briefing = DayBriefingBuilder(
            snapshot: snapshot([later, flagged]), events: [], freeMinutes: nil, rules: rules
        )
        .build()
        #expect(briefing.focus.map(\.title) == ["Flagged"])
        #expect(briefing.focus.first?.reason == .flagged)
    }

    @Test func undatedInboxTasksWaitToBeSorted() {
        let idea = TaskItem(title: "An idea")
        let dated = TaskItem(title: "Dated", due: day(20))
        let note = TaskItem(title: "Notes", meeting: MeetingLink(event: "e", at: date(16, 9), title: "Sync"))
        var snapshot = snapshot([idea, dated, note, TaskItem(title: "Done", done: date(15, 7))])
        snapshot.tasks[.list(.random())] = [TaskItem(title: "In a list")]
        let briefing = DayBriefingBuilder(snapshot: snapshot, events: [], freeMinutes: nil, rules: rules).build()
        #expect(briefing.inboxToSort == 1)
    }

    @Test func allDoneCountsWhatWasTickedOffToday() {
        let done = TaskItem(title: "Done", due: day(15), done: date(15, 7))
        let yesterday = TaskItem(title: "Old", due: day(14), done: date(14, 18))
        let repeating = TaskItem(title: "Plants", due: day(18), lastDone: date(15, 7, 30))
        let briefing = DayBriefingBuilder(
            snapshot: snapshot([done, yesterday, repeating]), events: [], freeMinutes: nil, rules: rules
        )
        .build()
        #expect(briefing.isAllDone)
        #expect(briefing.doneToday == 2)
    }

    @Test func theNextMeetingIsTheFirstNotEnded() {
        let past = CalendarEvent(
            externalID: "a", title: "Stand-up", start: date(15, 7), end: date(15, 7, 30), calendarID: "c")
        let next = CalendarEvent(
            externalID: "b", title: "Sync", start: date(15, 10), end: date(15, 11), calendarID: "c")
        let declined = CalendarEvent(
            externalID: "c", title: "Lunch", start: date(15, 9), end: date(15, 10), calendarID: "c", isDeclined: true)
        let briefing = DayBriefingBuilder(
            snapshot: snapshot([]), events: [past, next, declined], freeMinutes: 400, rules: rules
        )
        .build()
        #expect(briefing.nextMeeting?.title == "Sync")
        #expect(briefing.isAllDone)
        #expect(briefing.meetingsLeft == 1)
    }

    @Test func kindsComeFromThePullRequestTheTitleAndTheSteps() {
        #expect(TaskKind(TaskItem(title: "Look at https://github.com/a/b/pull/3")) == .review)
        #expect(TaskKind(TaskItem(title: "Answer Alex")) == .mail)
        #expect(TaskKind(TaskItem(title: "Alex anrufen")) == .call)
        #expect(TaskKind(TaskItem(title: "Pack", body: "- [ ] Shoes\n- [ ] Socks\n")) == .steps)
        #expect(TaskKind(TaskItem(title: "Fix it"), hasSession: true) == .session)
        #expect(TaskKind(TaskItem(title: "Think")) == .plain)
    }
}
