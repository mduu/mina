import FeatureAutomations
import Foundation
import MinaCore
import MinaStore

/// The automation results read on this Mac (app settings, not the container): which runs count as new in the
/// sidebar and in *Needs you*. Results from before Mina first counted them are read.
@MainActor @Observable
final class RunReviews {
    private(set) var reviewed: Set<String>
    let since: Date
    @ObservationIgnored private let defaults: UserDefaults

    private static let reviewedKey = "automations.reviewedRuns"
    private static let sinceKey = "automations.reviewedSince"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        reviewed = Set(defaults.stringArray(forKey: Self.reviewedKey) ?? [])
        if let since = defaults.object(forKey: Self.sinceKey) as? Date {
            self.since = since
        } else {
            since = Date()
            defaults.set(since, forKey: Self.sinceKey)
        }
    }

    func unread(in snapshot: Snapshot) -> [AutomationRun] {
        RunReview.unread(snapshot.runs, automations: snapshot.automations, reviewed: reviewed, since: since)
    }

    /// Marks runs as read; ids of runs that no longer exist are dropped on the way.
    func markRead(_ ids: [String], runs: [AutomationRun]) {
        let next = RunReview.pruned(reviewed.union(ids), runs: runs)
        guard next != reviewed else { return }
        reviewed = next
        defaults.set(Array(next), forKey: Self.reviewedKey)
    }
}
