import Foundation
import MinaCore

/// Briefings for the previews.
enum BriefingFixtures {
    static let now = Date()
    static func item(_ title: String, _ kind: TaskKind, _ reason: DayBriefing.Reason, list: String = "Checkout")
        -> DayBriefing.Item
    {
        DayBriefing.Item(taskID: .random(), title: title, kind: kind, reason: reason, list: list)
    }

    static let busy = DayBriefing(
        greeting: .morning, day: now, meetingsLeft: 3,
        nextMeeting: .init(
            eventID: "e", title: "Weekly sync", start: now.addingTimeInterval(3600), end: now.addingTimeInterval(7200),
            isOnline: true),
        openCount: 5, doneToday: 1, planned: Effort(minutes: 390), freeMinutes: 240,
        focus: [
            item("Cap refund retries at three", .review, .needsYou(question: "Alert on-call or the channel?")),
            item("Explain the provider timeouts", .write, .overdue(due: now.addingTimeInterval(-86_400))),
            item("Answer the architecture review", .mail, .dueAt(now.addingTimeInterval(5 * 3600))),
            item("Water the plants", .repeating, .dueToday, list: "Household"),
        ],
        startEarly: [
            item(
                "Write the onboarding guide", .write,
                .startEarly(due: now.addingTimeInterval(3 * 86_400), estimate: Effort(minutes: 240), openSteps: 0))
        ],
        upcoming: [], inboxToSort: 2)

    static let allDone = DayBriefing(
        greeting: .afternoon, day: now, meetingsLeft: 0, nextMeeting: nil, openCount: 0, doneToday: 4,
        planned: Effort(minutes: 0), freeMinutes: 180, focus: [], startEarly: [],
        upcoming: [item("Call the plumber", .call, .upcoming(now.addingTimeInterval(86_400)), list: "Household")])
}
