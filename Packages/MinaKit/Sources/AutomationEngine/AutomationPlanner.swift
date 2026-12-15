import Foundation
import MinaCore
import MinaStore
import Platform

/// Decides which automations are due (pure, so the app and the helper agree and tests can pin the clock).
public enum AutomationPlanner {
    /// A run missed by more than this (Mac off over the weekend) is skipped, not caught up.
    public static let catchUpWindow: TimeInterval = 6 * 3600

    /// Automations whose latest scheduled time has passed without a run since, within the catch-up window,
    /// and that are not running right now.
    public static func due(_ automations: [Automation], runs: [AutomationRun], now: Date, calendar: Calendar = .current)
        -> [Automation]
    {
        automations.filter { automation in
            guard automation.enabled, let scheduled = automation.schedule.previous(before: now, calendar: calendar),
                now.timeIntervalSince(scheduled) < catchUpWindow
            else { return false }
            let own = runs.filter { $0.automation == automation.id }
            if own.contains(where: { $0.state == .running }) { return false }
            let last = own.map(\.started).max() ?? .distantPast
            return last < scheduled
        }
    }

    /// The next time any enabled automation is due, for the app's single timer.
    public static func nextDue(_ automations: [Automation], after now: Date, calendar: Calendar = .current) -> Date? {
        automations.filter(\.enabled).compactMap { $0.schedule.next(after: now, calendar: calendar) }.min()
    }

    /// Runs left in *running* although their process is gone (the Mac slept through a crash or a restart).
    public static func stale(
        _ runs: [AutomationRun], host: String, isAlive: (Int32) -> Bool = isAgentAlive
    ) -> [AutomationRun] {
        runs.filter { run in
            guard run.host == host, run.state == .running else { return false }
            guard let pid = run.pid else { return Date().timeIntervalSince(run.started) > 3600 }
            return !isAlive(pid)
        }
    }
}

extension AutomationPlanner {
    /// Whether the process of a run still lives and is the agent: a process id reused by another program after a
    /// crash must not keep the run "running".
    public static func isAgentAlive(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0 && ProcessNames.name(of: pid)?.contains("claude") == true
    }

    /// Ends this host's runs left in *running* although their process is gone (Mina or the helper stopped mid-run),
    /// so the automation is not blocked forever. Used by the helper on every pass and by the app at launch.
    public static func endStaleRuns(in store: ContainerStore, runs: [AutomationRun], hostID: String) async {
        for run in stale(runs, host: hostID) {
            var ended = run
            ended.state = .failed
            ended.finished = Date()
            ended.result =
                run.result.isEmpty ? "The run ended without a result (Mina stopped during the run)." : run.result
            try? await store.writeRun(ended, hostID: hostID)
        }
    }
}

extension AutomationPlanner {
    /// This host's runs older than the retention (`run-retention-days`, `0`: keep all). The newest run of each
    /// automation stays, whatever its age, so its last result can still be read and continued.
    public static func expired(
        _ runs: [AutomationRun], host: String, days: Int, now: Date = Date()
    ) -> [AutomationRun] {
        guard days > 0 else { return [] }
        let limit = now.addingTimeInterval(-Double(days) * 86_400)
        let newest = Dictionary(runs.map { ($0.automation, $0) }) { $0.started >= $1.started ? $0 : $1 }
        return runs.filter { run in
            run.host == host && run.state != .running && run.started < limit && newest[run.automation]?.id != run.id
        }
    }

    /// Deletes this host's expired runs (the app at launch, the helper on its passes).
    public static func deleteExpiredRuns(in store: ContainerStore, runs: [AutomationRun], hostID: String, days: Int)
        async
    {
        let expired = expired(runs, host: hostID, days: days)
        guard !expired.isEmpty else { return }
        try? await store.deleteRuns(expired.map(\.id), hostID: hostID)
    }
}

/// The Inbox task Mina adds after two failed runs of an automation in a row.
public enum AutomationFailure {
    /// The task's source key: one task per failed run, whichever of app and helper notices it first.
    public static func sourceKey(run: String) -> String { "mina:automation-failed:\(run)" }
}
