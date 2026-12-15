import Foundation
import MinaCore
import Testing

@testable import AutomationEngine

struct AutomationPlannerTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich") ?? .current
        return calendar
    }()

    func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)) ?? Date()
    }

    func automation(enabled: Bool = true) throws -> Automation {
        Automation(
            id: try #require(ItemID("r5j8d2nw")), title: "Alerts", task: try #require(ItemID("a3v7t9pk")),
            schedule: Schedule(days: [1, 2, 3, 4, 5], at: (8, 0)), enabled: enabled)
    }

    func run(_ automation: Automation, at started: Date, state: SessionState = .done) -> AutomationRun {
        AutomationRun(
            id: "x", automation: automation.id, task: automation.task, started: started, state: state, host: "h1")
    }

    @Test func dueOnceAfterItsTime() throws {
        let alerts = try automation()
        // Tuesday's 08:00 is almost a day ago at 07:59 on Wednesday: outside the catch-up window.
        #expect(AutomationPlanner.due([alerts], runs: [], now: date(16, 7, 59), calendar: calendar).isEmpty)
        #expect(AutomationPlanner.due([alerts], runs: [], now: date(16, 8, 1), calendar: calendar).count == 1)
        #expect(
            AutomationPlanner.due(
                [alerts], runs: [run(alerts, at: date(15, 8))], now: date(16, 7, 59), calendar: calendar
            ).isEmpty)
        #expect(
            AutomationPlanner.due(
                [alerts], runs: [run(alerts, at: date(15, 8))], now: date(16, 8, 1), calendar: calendar
            ).count == 1)
        #expect(
            AutomationPlanner.due(
                [alerts], runs: [run(alerts, at: date(16, 8, 1))], now: date(16, 9), calendar: calendar
            ).isEmpty)
    }

    @Test func skipsOldMissedRunsDisabledAndRunning() throws {
        let alerts = try automation()
        #expect(
            AutomationPlanner.due([alerts], runs: [run(alerts, at: date(15, 8))], now: date(16, 15), calendar: calendar)
                .isEmpty)
        #expect(
            AutomationPlanner.due([try automation(enabled: false)], runs: [], now: date(16, 8, 1), calendar: calendar)
                .isEmpty)
        let running = run(alerts, at: date(15, 8), state: .running)
        #expect(AutomationPlanner.due([alerts], runs: [running], now: date(16, 8, 1), calendar: calendar).isEmpty)
    }

    @Test func staleRunsOfThisHost() throws {
        let alerts = try automation()
        var alive = run(alerts, at: Date(), state: .running)
        alive.pid = 10
        var dead = alive
        dead.pid = 11
        var other = dead
        other.host = "h2"
        let stale = AutomationPlanner.stale([alive, dead, other], host: "h1", isAlive: { $0 == 10 })
        #expect(stale.map(\.pid) == [11])
    }
}

struct AgentAliveTests {
    /// Regression: a process id reused by another program kept a dead run "running".
    @Test func anotherProgramIsNotTheAgent() {
        #expect(!AutomationPlanner.isAgentAlive(getpid()))
        #expect(!AutomationPlanner.isAgentAlive(999_999))
    }
}

struct RunRetentionTests {
    @Test func expiredRunsAreThisHostsOldOnesButNeverTheLatestOfAnAutomation() {
        let now = Date(timeIntervalSince1970: 10_000_000)
        let day: TimeInterval = 86_400
        let digest = ItemID.random()
        let monthly = ItemID.random()
        func run(
            _ id: String, _ automation: ItemID, daysAgo: Double, host: String = "mine", state: SessionState = .done
        )
            -> AutomationRun
        {
            AutomationRun(
                id: id, automation: automation, started: now.addingTimeInterval(-daysAgo * day), state: state,
                host: host)
        }
        let runs = [
            run("fresh", digest, daysAgo: 2), run("old", digest, daysAgo: 40), run("older", digest, daysAgo: 50),
            run("other-mac", digest, daysAgo: 60, host: "theirs"), run("stuck", digest, daysAgo: 45, state: .running),
            run("only", monthly, daysAgo: 90),
        ]
        let expired = AutomationPlanner.expired(runs, host: "mine", days: 30, now: now).map(\.id)
        #expect(expired == ["old", "older"])
        #expect(AutomationPlanner.expired(runs, host: "mine", days: 0, now: now).isEmpty)
    }
}
