import FeatureSessions
import Foundation
import MinaCore
import Platform

/// Sessions beyond the start: in the external terminal, restarted, continued there.
extension AppModel {
    /// Runs a new session in the external terminal. Its hooks still report to Mina; its process is the terminal's.
    func launchExternally(_ started: (SessionRecord, SessionLaunch), reveal: Bool) async throws {
        let spec = started.1
        let terminal = TerminalPreferences.externalTerminal(in: .standard)
        try await ExternalTerminalLauncher().run(
            executable: spec.executable, arguments: spec.arguments, in: spec.directory,
            bundleIdentifier: terminal.bundleIdentifier)
        if reveal { selectedTaskID = started.0.taskID }
    }

    /// Ends a session and starts its task again: with the same conversation (`claude --resume`) or a fresh one from
    /// the task and its contexts.
    func restartSession(_ record: SessionRecord, keepConversation: Bool) {
        if record.state.isActive { stopSession(record) }
        if keepConversation {
            resumeSession(record)
        } else if let task = snapshot.task(record.taskID) {
            startSession(for: task)
        }
    }

    /// Hands the session to the external terminal (`claude --resume` there); it ends in Mina.
    func continueExternally(_ record: SessionRecord) {
        guard let claude = ClaudeLocator.find(), let agentID = record.agentSessionID else {
            errorMessage = String(
                localized: "This session cannot be continued yet: Claude Code has not reported its id.")
            return
        }
        let terminal = TerminalPreferences.externalTerminal(in: .standard)
        stopSession(record)
        Task {
            do {
                try await ensureWorktree(record.directory)
                try await ExternalTerminalLauncher().run(
                    executable: claude, arguments: ["--resume", agentID], in: record.directory,
                    bundleIdentifier: terminal.bundleIdentifier)
            } catch {
                errorMessage = String(
                    localized: "The external terminal could not open: \(String(describing: error))")
            }
        }
    }

    /// Continues a session linked from outside Mina in Mina's terminal (`claude --resume` in its folder).
    func resumeLinkedSession(_ linked: (session: String, directory: URL), taskID: ItemID) {
        resumeAgentSession(
            linked.session, taskID: taskID, directory: linked.directory, worktree: nil,
            failure: String(localized: "The session could not be continued"))
    }

    /// Continues a linked session in the external terminal.
    func openLinkedSession(_ linked: (session: String, directory: URL)) {
        guard let claude = ClaudeLocator.find() else {
            errorMessage = String(localized: "Claude Code was not found.")
            return
        }
        let terminal = TerminalPreferences.externalTerminal(in: .standard)
        Task {
            do {
                try await ensureWorktree(linked.directory)
                try await ExternalTerminalLauncher().run(
                    executable: claude, arguments: ["--resume", linked.session], in: linked.directory,
                    bundleIdentifier: terminal.bundleIdentifier)
            } catch {
                errorMessage = String(
                    localized: "The external terminal could not open: \(String(describing: error))")
            }
        }
    }

    /// A quick session: a task in the Inbox and a session without an opening prompt. The task takes its title from
    /// the first prompt (`nameQuickSession`); it can be moved to a list like any task.
    func startQuickSession(external: Bool = false) {
        perform { store in
            let task = try await store.addTask(title: QuickSession.placeholderTitle, to: .inbox)
            await MainActor.run {
                self.selection = .inbox
                self.startSession(for: task, external: external)
            }
        }
    }

    /// Names a quick session's task after its first prompt, once.
    func nameQuickSession(_ record: SessionRecord) {
        guard let prompt = record.firstPrompt, var task = snapshot.task(record.taskID),
            task.title == QuickSession.placeholderTitle, let title = QuickSession.title(fromPrompt: prompt)
        else { return }
        task.title = title
        update(task)
    }
}
