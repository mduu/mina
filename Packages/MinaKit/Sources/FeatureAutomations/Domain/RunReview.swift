import Foundation
import MinaCore

/// Which automation results are new: they wait for review (`specs/projectidea.md` §5.4) until their automation is
/// opened or they are marked as read. The briefing has its own band on *Today* and is left out.
public enum RunReview {
    /// Finished runs started since `since`, not reviewed, of an automation that still exists and is no briefing;
    /// newest first.
    public static func unread(
        _ runs: [AutomationRun], automations: [Automation], reviewed: Set<String>, since: Date
    ) -> [AutomationRun] {
        let counted = Set(automations.filter { !$0.briefing }.map(\.id))
        return
            runs
            .filter { !$0.state.isActive && $0.started >= since && !reviewed.contains($0.id) }
            .filter { counted.contains($0.automation) }
            .sorted { $0.started > $1.started }
    }

    /// The reviewed ids worth keeping: those of runs that still exist.
    public static func pruned(_ reviewed: Set<String>, runs: [AutomationRun]) -> Set<String> {
        reviewed.intersection(runs.map(\.id))
    }
}
