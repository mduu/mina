import Foundation
import MinaCore

/// Fixture data for the previews of this slice.
enum AutomationFixtures {
    static let morning = Automation(
        id: ItemID("r5j8d2nw") ?? .random(), title: "Morning briefing",
        prompt: "Write my briefing for today in at most 12 lines.",
        schedule: Schedule(days: [1, 2, 3, 4, 5], at: (8, 0)), briefing: true)

    static let alerts = Automation(
        title: "Alerts channel", prompt: "Check the alerts channel for new alerts and add a task for each.",
        schedule: Schedule(days: [1, 2, 3, 4, 5], everyMinutes: 30))

    static let doneRun = AutomationRun(
        id: "2026-12-11-0800-r5j8d2nw", automation: morning.id,
        started: Date().addingTimeInterval(-26 * 3600), finished: Date().addingTimeInterval(-26 * 3600 + 95),
        state: .done, session: "6f1c2b9e",
        result:
            "**Today**: 3 tasks due, 1 meeting at 10:00.\n- Review the *feed ranking* PR\n- Answer the payments question"
    )

    static let failedRun = AutomationRun(
        id: "2026-12-10-0800-r5j8d2nw", automation: morning.id,
        started: Date().addingTimeInterval(-50 * 3600), finished: Date().addingTimeInterval(-50 * 3600 + 12),
        state: .failed, result: "The calendar could not be read.")

    static let runningRun = AutomationRun(
        id: "2026-12-12-0800-r5j8d2nw", automation: morning.id, started: Date().addingTimeInterval(-140),
        state: .running, session: "9a7d3e01")

    static let rows = [
        AutomationRow(
            id: morning.id, title: morning.title, schedule: morning.schedule.summary,
            next: morning.schedule.next(after: Date()), lastState: .done, lastRun: doneRun.started, enabled: true),
        AutomationRow(
            id: alerts.id, title: alerts.title, schedule: alerts.schedule.summary, next: nil, lastState: .running,
            lastRun: Date(), enabled: true, isRunning: true),
        AutomationRow(
            id: .random(), title: "Weekly cleanup", schedule: "Fri at 16:00", next: nil, lastState: .failed,
            lastRun: Date().addingTimeInterval(-6 * 86_400), enabled: false),
    ]
}
