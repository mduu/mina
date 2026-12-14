import Foundation
import MinaCore
import Testing

@testable import FeatureAutomations

struct RunReviewTests {
    @Test func newResultsAreFinishedUnreviewedAndNoBriefing() {
        let since = Date(timeIntervalSince1970: 1_000_000)
        let alerts = Automation(title: "Alerts", schedule: Schedule(at: (8, 0)))
        let briefing = Automation(title: "Briefing", schedule: Schedule(at: (7, 0)), briefing: true)
        func run(_ id: String, _ automation: Automation, after: TimeInterval, state: SessionState = .done)
            -> AutomationRun
        {
            AutomationRun(id: id, automation: automation.id, started: since.addingTimeInterval(after), state: state)
        }
        let runs = [
            run("old", alerts, after: -60), run("new", alerts, after: 60), run("newer", alerts, after: 120),
            run("running", alerts, after: 180, state: .running), run("failed", alerts, after: 90, state: .failed),
            run("briefing", briefing, after: 60), run("seen", alerts, after: 30),
            AutomationRun(id: "gone", automation: .random(), started: since.addingTimeInterval(60), state: .done),
        ]
        let unread = RunReview.unread(runs, automations: [alerts, briefing], reviewed: ["seen"], since: since)
        #expect(unread.map(\.id) == ["newer", "failed", "new"])
        #expect(RunReview.pruned(["seen", "deleted"], runs: runs) == ["seen"])
    }
}
