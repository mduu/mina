import Foundation
import MinaCore
import Testing

@testable import FeaturePlanning

struct BriefingNoteTriggerTests {
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich") ?? .current
        return calendar
    }

    func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)) ?? Date()
    }

    func meeting(_ id: String, _ day: Int, _ hour: Int, minutes: Int = 60, declined: Bool = false) -> CalendarEvent {
        let start = date(day, hour)
        return CalendarEvent(
            externalID: id, title: id, start: start, end: start.addingTimeInterval(Double(minutes) * 60),
            calendarID: "work", isDeclined: declined)
    }

    /// Monday 21 December 2026, 10:30.
    var now: Date { date(21, 10, 30) }

    var today: [CalendarEvent] { [meeting("standup", 21, 9), meeting("review", 21, 14), meeting("sync", 21, 16)] }

    func changed(_ previous: [CalendarEvent], _ current: [CalendarEvent], at time: Date? = nil) -> Bool {
        BriefingNoteTrigger.meetingsChanged(from: previous, to: current, now: time ?? now, calendar: calendar)
    }

    @Test func theSameMeetingsAreNoChange() {
        #expect(!changed(today, today))
        #expect(!changed(today, today.reversed()))
    }

    @Test func aRemovedMeetingLaterTodayIsAChange() {
        #expect(changed(today, today.filter { $0.externalID != "review" }))
    }

    @Test func anAddedMovedOrDeclinedMeetingIsAChange() {
        #expect(changed(today, today + [meeting("new", 21, 11)]))
        #expect(changed(today, [today[0], meeting("review", 21, 15), today[2]]))
        #expect(changed(today, [today[0], meeting("review", 21, 14, minutes: 90), today[2]]))
        #expect(changed(today, [today[0], meeting("review", 21, 14, declined: true), today[2]]))
        var renamed = today
        renamed[1].title = "Design review"
        #expect(changed(today, renamed))
    }

    @Test func changesOfMeetingsThatAreOverOrOnOtherDaysAreNoChange() {
        // The stand-up at 9:00 is over at 10:30.
        #expect(!changed(today, Array(today.dropFirst())))
        #expect(!changed(today, today + [meeting("tomorrow", 22, 9)]))
        #expect(!changed(today + [meeting("yesterday", 20, 15)], today))
    }

    @Test func aMeetingThatEndsBetweenTwoReadsIsNoChange() {
        // Read at 9:30 with the stand-up running, then again at 10:30 when it is over: the same meetings.
        #expect(!changed(today, today, at: date(21, 10, 30)))
    }

    @Test func rewritesOnlyATodaysNoteWithEverythingOn() {
        func should(_ enabled: Bool = true, _ automation: Bool = true, written: Date?) -> Bool {
            BriefingNoteTrigger.shouldRewrite(
                enabled: enabled, automationEnabled: automation, noteWritten: written, now: now, calendar: calendar)
        }
        #expect(should(written: date(21, 7, 30)))
        #expect(!should(written: nil))
        #expect(!should(written: date(18, 7, 30)))
        #expect(!should(false, written: date(21, 7, 30)))
        #expect(!should(true, false, written: date(21, 7, 30)))
    }
}
