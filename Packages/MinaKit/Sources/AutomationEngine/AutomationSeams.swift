import Foundation
import MinaCore
import OSLog
import Platform

/// Runs `claude -p` for a job (`AutomationRunner`; a fake in tests).
public protocol AutomationRunning: Sendable {
    func run(_ request: AutomationRunner.Request, onStart: @Sendable (Int32) async -> Void) async -> RunProgress
}

extension AutomationRunner: AutomationRunning {}

/// Prepares the worktree a run works in and trusts it in Claude Code (a fake in tests).
public protocol WorktreePreparing: Sendable {
    func prepare(_ repository: RepositoryRef, taskID: ItemID, title: String) async throws -> URL
}

/// The real worktree: Mina's managed worktree of the repository, marked as trusted.
public struct ManagedWorktrees: WorktreePreparing {
    /// The data folder the runs' tasks live in, noted in each worktree for its cleanup.
    public var dataRoot: URL?

    public init(dataRoot: URL? = nil) {
        self.dataRoot = dataRoot
    }

    public func prepare(_ repository: RepositoryRef, taskID: ItemID, title: String) async throws -> URL {
        let folder = try await WorktreeManager(dataRoot: dataRoot).prepare(repository, taskID: taskID, title: title)
        do {
            try ClaudeTrust().trust(folder)
        } catch {
            Logger(subsystem: "com.marcduerst.mina", category: "automations").error("Trust failed: \(error)")
        }
        return folder
    }
}
