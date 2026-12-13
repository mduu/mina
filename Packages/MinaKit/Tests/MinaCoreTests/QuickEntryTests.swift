import Foundation
import Testing

@testable import MinaCore

struct QuickEntryTests {
    let calendar = Calendar(identifier: .gregorian)
    var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 10)) ?? Date() }

    @Test func plainTitleStaysAsIs() {
        #expect(
            QuickEntry.parse("Buy coffee beans", now: now, calendar: calendar) == QuickEntry(title: "Buy coffee beans"))
    }

    @Test func tomorrowBecomesDueDay() {
        let entry = QuickEntry.parse("Call the bank tomorrow", now: now, calendar: calendar)
        #expect(entry.title == "Call the bank")
        #expect(entry.due == .day(year: 2026, month: 12, day: 17))
    }

    /// Regression: the shift to `now` used the exact time difference, so late in the day "tomorrow" became today.
    @Test func tomorrowLateInTheEveningIsTheNextDay() {
        let late = calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 23, minute: 30)) ?? now
        let early = calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 0, minute: 30)) ?? now
        for time in [late, early] {
            #expect(
                QuickEntry.parse("Call tomorrow", now: time, calendar: calendar).due
                    == .day(year: 2026, month: 12, day: 17))
        }
    }

    @Test func timeMakesAMoment() {
        let entry = QuickEntry.parse("Review tomorrow at 9:00", now: now, calendar: calendar)
        #expect(entry.title == "Review")
        #expect(entry.due?.hasTime == true)
    }

    @Test func germanDates() {
        let call = QuickEntry.parse("Bank anrufen morgen um 14 Uhr", now: now, calendar: calendar)
        #expect(call.title == "Bank anrufen")
        #expect(call.due?.hasTime == true)
        let taxes = QuickEntry.parse("Steuern übermorgen", now: now, calendar: calendar)
        #expect(taxes.title == "Steuern")
        #expect(taxes.due == .day(year: 2026, month: 12, day: 18))
        #expect(QuickEntry.parse("Zahnarzt am Montag", now: now, calendar: calendar).title == "Zahnarzt")
    }

    /// Regression: "by …" and "bis …" came as a span starting now, so the task was due today.
    @Test func deadlineIsTheEndOfTheSpan() {
        for text in ["Report due by tomorrow", "Bericht bis morgen"] {
            let entry = QuickEntry.parse(text, now: now, calendar: calendar)
            #expect(entry.due == .day(year: 2026, month: 12, day: 17), "\(text)")
            #expect(!entry.title.hasSuffix(" by") && !entry.title.hasSuffix(" bis"), "\(text)")
        }
    }

    @Test func flagsAndTags() {
        let entry = QuickEntry.parse("Pay invoice #admin ! #home", now: now, calendar: calendar)
        #expect(entry.title == "Pay invoice")
        #expect(entry.flagged)
        #expect(entry.tags == ["admin", "home"])
    }

    @Test func atWordPicksTheList() {
        let entry = QuickEntry.parse("Buy paint @house #diy", now: now, calendar: calendar)
        #expect(entry.list == "house")
        let household = ItemID.random()
        let choices: [(ref: ListRef, title: String)] = [(.inbox, "Inbox"), (.list(household), "Household Chores")]
        #expect(entry.list(in: choices) == .list(household))
        #expect(entry.resolved(in: choices) == ("Buy paint", .list(household)))
        // Regression: an @word that names no list (a mention) was dropped from the title.
        let mention = QuickEntry.parse("Reply to @anna about it", now: now, calendar: calendar)
        #expect(mention.resolved(in: choices) == ("Reply to @anna about it", nil))
        #expect(
            QuickEntry.parse("Read @householdc", now: now, calendar: calendar).list(in: choices) == .list(household))
        #expect(QuickEntry.parse("Read @garden", now: now, calendar: calendar).list(in: choices) == nil)
    }
}
