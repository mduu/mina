import Foundation
import MinaCore
import Testing

@testable import FeatureTasks

struct DueFormatTests {
    let calendar = Calendar(identifier: .gregorian)
    var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 10)) ?? Date() }

    @Test func relativeDays() {
        #expect(DueFormat.text(.day(year: 2026, month: 12, day: 12), now: now, calendar: calendar) == "Today")
        #expect(DueFormat.text(.day(year: 2026, month: 12, day: 13), now: now, calendar: calendar) == "Tomorrow")
        #expect(DueFormat.text(.day(year: 2026, month: 12, day: 11), now: now, calendar: calendar) == "Yesterday")
    }

    @Test func overdue() {
        #expect(DueFormat.isOverdue(.day(year: 2026, month: 12, day: 11), now: now, calendar: calendar))
        #expect(!DueFormat.isOverdue(.day(year: 2026, month: 12, day: 12), now: now, calendar: calendar))
    }
}

struct DatePickTests {
    @Test func aDayPickedInTheCalendarKeepsTheTimeOfDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Zurich"))
        let time = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 14, minute: 30)))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22)))
        let picked = DatePick.day(day, at: time, calendar: calendar)
        #expect(
            calendar.dateComponents([.day, .hour, .minute], from: picked)
                == DateComponents(day: 22, hour: 14, minute: 30))
    }
}
