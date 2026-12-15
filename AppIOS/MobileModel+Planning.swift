import FeaturePlanning
import Foundation
import MinaCore
import MinaStore
import Platform

/// Today on iOS: the meetings of this device's calendars, their notes and the AI briefing.
extension MobileModel {
    /// Reads the meetings of the calendars that count as mine (until the user picks, every one that is not a
    /// subscription) for three weeks, as the Mac does: a meeting that recurs in them gets a series note.
    func refreshCalendar() async {
        calendarAccess = await calendarSource.authorizationStatus()
        guard calendarAccess == .granted else { return }
        calendars = await calendarSource.calendars()
        let mine = CalendarChoice.mine(in: .standard, calendars: calendars)
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: 21, to: start) ?? start
        events = await calendarSource.events(from: start, to: end, calendarIDs: mine).sorted { $0.start < $1.start }
        rescheduleNotifications()
    }

    func requestCalendarAccess() async {
        calendarAccess = await calendarSource.requestAccess()
        await refreshCalendar()
    }

    /// The meeting on now (the latest that started), else the next one today; all-day and declined events don't count.
    var currentOrNextMeeting: CalendarEvent? {
        let now = Date()
        let timed = todayEvents.filter { !$0.isAllDay && !$0.isDeclined && $0.end > now }
        return timed.last { $0.start <= now } ?? timed.first
    }

    var todayEvents: [CalendarEvent] { events.filter { Calendar.current.isDateInToday($0.start) } }

    /// Free minutes between today's meetings, nil without calendar access.
    var freeMinutesToday: Int? {
        calendarAccess == .granted ? DayCapacity().freeMinutes(on: Date(), events: todayEvents, now: Date()) : nil
    }

    var plannedToday: Effort {
        let rules = PlanningRules()
        return rules.plannedEffort(snapshot.allTasks.filter(rules.isInToday))
    }

    /// The note linked to this occurrence: its own note, or the open note of its series.
    func meetingNote(for event: CalendarEvent) -> TaskItem? {
        snapshot.meetingNote(for: event)
    }

    var notedEventIDs: Set<String> { Set(todayEvents.filter { meetingNote(for: $0) != nil }.map(\.id)) }

    /// Opens the note of a meeting, creating it first (in a list called "Meetings", else the Inbox).
    func openMeetingNote(for event: CalendarEvent, open: @escaping @MainActor @Sendable (ItemID) -> Void) {
        if let note = meetingNote(for: event) { return open(note.id) }
        let target: ListRef =
            snapshot.lists.first { $0.title.localizedCaseInsensitiveContains("meeting") }.map { .list($0.id) } ?? .inbox
        let recurring = events.filter { $0.externalID == event.externalID }.count > 1
        perform { store in
            let note = try await store.addMeetingNote(for: event, series: recurring, in: target)
            await MainActor.run { open(note.id) }
        }
    }

    /// Today's newest result of the briefing automation.
    var briefingRun: AutomationRun? {
        snapshot.briefingRun(on: Date())
    }

    /// The briefing Mina works out itself, the same as on the Mac.
    var dayBriefing: DayBriefing {
        DayBriefingBuilder(
            snapshot: snapshot, events: calendarAccess == .granted ? todayEvents : [], freeMinutes: freeMinutesToday
        ).build()
    }

    /// Today's AI note, if the note automation wrote one.
    var briefingNote: DayBriefingView.Note? {
        guard let run = briefingRun else { return nil }
        let text = run.result.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : DayBriefingView.Note(text: text, written: run.finished ?? run.started)
    }
}
