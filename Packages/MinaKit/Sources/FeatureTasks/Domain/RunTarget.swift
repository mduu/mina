import Foundation
import MinaCore

/// Where a task marked to run would start (product rule 4).
public enum RunTarget: Equatable, Sendable {
    /// This Mac (by name) starts it.
    case host(String)
    /// The contexts name this Mac, but none of them allows running.
    case notAllowed(String)
    /// No context names a host, or contexts on one level name different ones.
    case noHost

    /// Resolves the target from a task's effective contexts; `hostNames` maps host ids to names.
    public init(
        effective: [ContextResolver.Effective], contexts: [ItemID: ContextItem], hostNames: [String: String]
    ) {
        guard let run = ContextResolver.runHost(of: effective, contexts: contexts) else {
            self = .noHost
            return
        }
        let name = hostNames[run.host] ?? run.host
        self = run.allowed ? .host(name) : .notAllowed(name)
    }

    public var isReady: Bool {
        if case .host = self { true } else { false }
    }

    public var message: String {
        switch self {
        case .host(let name): String(localized: "\(name) starts it by itself")
        case .notAllowed(let name):
            String(localized: "\(name) doesn't run it: turn on “Allow tasks to run on this host” in its context")
        case .noHost: String(localized: "No Mac runs it: add a context that names a host")
        }
    }
}
