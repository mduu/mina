import FeatureContext
import FeatureTasks
import MinaCore
import MinaStore

/// The contexts of a task on the iPhone: which are in effect, which Mac they name and whether it may run the task.
/// The iPhone only writes the task's own context choice; Macs decide and run (product rules 3 and 4).
extension MobileModel {
    func hostLine(of task: TaskItem) -> (host: String?, conflict: [String]) {
        snapshot.hostLine(snapshot.effectiveContexts(of: task), hostNames: hostNames)
    }

    func runTarget(of task: TaskItem) -> RunTarget {
        RunTarget(
            effective: snapshot.effectiveContexts(of: task), contexts: snapshot.contextsByID, hostNames: hostNames)
    }

    func setContexts(_ choice: ContextChoice, of task: TaskItem) {
        var updated = task
        updated.contexts = choice
        update(updated)
    }

    private var hostNames: [String: String] {
        Dictionary(snapshot.hosts.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    }
}
