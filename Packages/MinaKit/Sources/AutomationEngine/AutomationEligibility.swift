import Foundation
import MinaCore
import MinaStore

/// Whether this host may run an automation (product rule 4): its task's contexts resolve to this host, and a context
/// that names this host allows running. Without that, no host runs it, so two Macs never run the same automation and
/// a file written into the container cannot start an agent on a Mac that was not assigned the work.
public enum AutomationEligibility {
    public enum Verdict: Equatable, Sendable {
        case allowed
        case taskMissing
        /// The task's contexts name another host, none, or several (`host` is nil then).
        case otherHost(String?)
        /// The context naming this host does not allow running.
        case runNotAllowed

        /// Why it cannot run here, for the app's error message.
        public var reason: String? {
            switch self {
            case .allowed: nil
            case .taskMissing: String(localized: "The task of this automation was not found.")
            case .otherHost(nil): String(localized: "The task's contexts name no host (or several), so no Mac runs it.")
            case .otherHost(_?): String(localized: "The task's contexts name another Mac; only that Mac runs it.")
            case .runNotAllowed: String(localized: "The task's context for this Mac does not allow running.")
            }
        }
    }

    public static func verdict(for automation: Automation, snapshot: Snapshot, hostID: String) -> Verdict {
        guard let task = snapshot.task(automation.task) else { return .taskMissing }
        return verdict(forTask: task, snapshot: snapshot, hostID: hostID)
    }

    /// The same check for a task alone (pickup of tasks marked to run uses it too).
    public static func verdict(forTask task: TaskItem, snapshot: Snapshot, hostID: String) -> Verdict {
        let run = ContextResolver.runHost(of: snapshot.effectiveContexts(of: task), contexts: snapshot.contextsByID)
        guard let run, run.host == hostID else { return .otherHost(run?.host) }
        return run.allowed ? .allowed : .runNotAllowed
    }

    /// The automations this host may run.
    public static func runnable(_ automations: [Automation], snapshot: Snapshot, hostID: String) -> [Automation] {
        automations.filter { verdict(for: $0, snapshot: snapshot, hostID: hostID) == .allowed }
    }
}
