import Foundation
import MinaCore
import Testing

@testable import MinaStore

struct BriefingRunTests {
    @Test func onlyTodaysBriefingShows() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Zurich"))
        let morning = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 7, minute: 30)))
        let briefing = Automation(title: "Briefing", schedule: Schedule(at: (7, 30)), briefing: true)
        let other = Automation(title: "Digest", schedule: Schedule(at: (8, 0)))
        var snapshot = Snapshot()
        snapshot.automations = [other, briefing]
        snapshot.runs = [
            AutomationRun(id: "digest", automation: other.id, started: morning.addingTimeInterval(3600), state: .done),
            AutomationRun(
                id: "failed", automation: briefing.id, started: morning.addingTimeInterval(60), state: .failed),
            AutomationRun(id: "today", automation: briefing.id, started: morning, state: .done),
            AutomationRun(
                id: "yesterday", automation: briefing.id, started: morning.addingTimeInterval(-86_400), state: .done),
        ]
        #expect(snapshot.briefingRun(on: morning.addingTimeInterval(10 * 3600), calendar: calendar)?.id == "today")
        #expect(snapshot.briefingRun(on: morning.addingTimeInterval(86_400), calendar: calendar) == nil)
    }
}
