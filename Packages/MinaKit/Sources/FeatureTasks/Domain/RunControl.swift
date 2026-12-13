import MinaCore

/// Starting a task's session from a device that runs no agents (the iPhone, product rule 3): the device only marks
/// the task to run, and the Mac its context names picks it up (rule 4). Shows what happens next.
public enum RunControl: Equatable, Sendable {
    /// Not marked yet; the Mac would start it.
    case ready(host: String)
    /// Marked to run; the Mac has not picked it up yet.
    case waiting(host: String)
    /// A Mac wrote a state for the task (by name, or its id if unknown).
    case started(host: String, state: SessionState)
    /// No Mac can start it; says why.
    case unavailable(RunTarget)

    /// - Parameters:
    ///   - status: the state and host name a Mac wrote for the task, if any.
    public init(task: TaskItem, target: RunTarget, status: (host: String, state: SessionState)?) {
        if let status {
            self = .started(host: status.host, state: status.state)
        } else if case .host(let name) = target {
            self = task.run ? .waiting(host: name) : .ready(host: name)
        } else {
            self = .unavailable(target)
        }
    }

    public var message: String {
        switch self {
        case .ready(let host): "\(host) starts a Claude Code session for this task"
        case .waiting(let host): "Waiting for \(host) to start it. Mina has to be open there."
        case .started(let host, let state): "\(state.label) on \(host)"
        case .unavailable(let target): target.message
        }
    }
}
