import AgentAccess
import AppKit
import AutomationEngine
import FeatureActivity
import FeatureHosts
import FeatureSessions
import Foundation
import MinaCore
import MinaStore
import OSLog
import Platform
import UserNotifications

/// Claude Code sessions linked to their tasks (specs/projectidea.md §5.3, specs/session_host.md §2).
extension AppModel {
    /// Starts a session for a task: in a worktree of its working repository, with its context as the opening prompt.
    /// `remoteControl` overrides what the task inherits (the start button's menu).
    /// `finished` reports whether the session started (pickup uses it to try a failed task again only after it changed).
    /// While the worktree is prepared the task is in `startingSessions`: the pane shows it, and a second click does
    /// not start a second session.
    func startSession(
        for task: TaskItem, remoteControl override: Bool? = nil, finished: @escaping (Bool) -> Void = { _ in }
    ) {
        guard !startingSessions.contains(task.id) else { return }
        guard let claude = ClaudeLocator.find() else {
            errorMessage = String(
                localized: "Claude Code was not found. Install it (claude.com/code) and try again.")
            finished(false)
            return
        }
        startingSessions.insert(task.id)
        let finished: (Bool) -> Void = { [weak self] started in
            self?.startingSessions.remove(task.id)
            finished(started)
        }
        let effective = snapshot.effectiveContexts(of: task)
        let contexts = effective.compactMap { snapshot.context($0.id) }
        let repository =
            contexts.lazy.compactMap(\.workingRepository).first ?? contexts.lazy.flatMap(\.repositories).first
        let prompt = SessionPrompt.make(task: task, contexts: contexts, topics: snapshot.topics)
        Task {
            do {
                var directory = FileManager.default.homeDirectoryForCurrentUser
                var worktree: URL?
                if let repository {
                    let folder = try await WorktreeManager().prepare(repository, taskID: task.id, title: task.title)
                    await Self.trust(folder)
                    directory = folder
                    worktree = folder
                }
                let access = await mcpAccess(for: task.id)
                let remote = await remoteControlArguments(for: task, override: override, claude: claude)
                let request = SessionHub.Request(
                    taskID: task.id, directory: directory, worktree: worktree, prompt: prompt, claude: claude,
                    extraArguments: (access?.arguments ?? []) + remote + Self.extraClaudeArguments)
                let begun: (SessionRecord, SessionLaunch)
                do {
                    begun = try sessions.begin(request)
                } catch {
                    access?.end()
                    throw error
                }
                mcpAccesses[begun.0.id] = access
                if !remote.isEmpty { remoteSessions.insert(begun.0.id) }
                launch(begun)
                finished(true)
            } catch {
                errorMessage = String(localized: "The session could not start: \(String(describing: error))")
                finished(false)
            }
        }
    }

    /// Continues a session that ended (Mina quit, stopped): `claude --resume` in the same folder.
    func resumeSession(_ record: SessionRecord) {
        guard let agentID = record.agentSessionID else {
            errorMessage = String(localized: "This session cannot be resumed.")
            return
        }
        resumeAgentSession(
            agentID, taskID: record.taskID, directory: record.directory, worktree: record.worktree,
            failure: String(localized: "The session could not resume"))
    }

    /// `claude --resume <id>` in the folder the conversation lives in (Claude Code keeps sessions per folder), with
    /// a new token for Mina's MCP server (the old one belonged to a server that may have ended).
    func resumeAgentSession(_ agentID: String, taskID: ItemID, directory: URL, worktree: URL?, failure: String) {
        guard let claude = ClaudeLocator.find() else {
            errorMessage = String(localized: "Claude Code was not found.")
            return
        }
        Task {
            let access = await mcpAccess(for: taskID)
            do {
                let request = SessionHub.Request(
                    taskID: taskID, directory: directory, worktree: worktree, prompt: "", claude: claude,
                    extraArguments: (access?.arguments ?? []) + Self.extraClaudeArguments, resume: agentID)
                let begun = try sessions.begin(request)
                mcpAccesses[begun.0.id] = access
                launch(begun)
            } catch {
                access?.end()
                errorMessage = "\(failure): \(error.localizedDescription)"
            }
        }
    }

    /// `MINA_CLAUDE_ARGS` adds arguments to every session (checks: `--model haiku`). Split on spaces.
    static var extraClaudeArguments: [String] {
        (ProcessInfo.processInfo.environment["MINA_CLAUDE_ARGS"] ?? "").split(separator: " ").map(String.init)
    }

    /// `--start-session=<task id>` starts a session at launch (end-to-end checks).
    func applyStartSessionArgument(_ arguments: [String] = CommandLine.arguments) {
        guard
            let id = arguments.first(where: { $0.hasPrefix("--start-session=") }).flatMap({
                ItemID(String($0.dropFirst(16)))
            }),
            let task = snapshot.task(id)
        else { return }
        startSession(for: task)
    }

    func launch(_ started: (SessionRecord, SessionLaunch)) {
        let (record, spec) = started
        terminals.start(
            id: record.id, executable: spec.executable, arguments: spec.arguments, environment: spec.environment,
            directory: spec.directory,
            onExit: { [weak self] code in
                self?.sessions.ended(record.id, exitCode: code)
                // The session's MCP token and its config file end with it.
                self?.mcpAccesses.removeValue(forKey: record.id)?.end()
            })
        selectedTaskID = record.taskID
        if CommandLine.arguments.contains("--detach-terminal") { terminalWindowRequest = record.id }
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

    func stopSession(_ record: SessionRecord) {
        terminals.terminate(record.id)
        sessions.stopped(record.id)
    }

    func stopAllSessions() {
        for record in sessions.active { stopSession(record) }
    }

    /// Automation runs in progress on this Mac (by the app or the helper), with their automation, for the menu bar.
    var activeAutomationRuns: [(automation: Automation, run: AutomationRun)] {
        snapshot.runs.filter { $0.state == .running && $0.host == host?.id }.compactMap { run in
            snapshot.automations.first { $0.id == run.automation }.map { ($0, run) }
        }
    }

    /// Stops every session and every automation run on this Mac.
    func stopAllWork() {
        stopAllSessions()
        for (automation, _) in activeAutomationRuns { stopAutomation(automation) }
        for automation in runningAppAutomations { stopAutomation(automation) }
    }

    /// Automation runs this app started and has not finished yet.
    var runningAppAutomations: [Automation] {
        snapshot.automations.filter { runningAutomations.contains($0.id) }
    }

    /// Stops every session and app-started automation run and waits (a few seconds at most) until their status and
    /// run files are written, so the container does not show them as running after Mina quit.
    func shutDown() async {
        stopAllSessions()
        for automation in runningAppAutomations { stopAutomation(automation) }
        let deadline = Date().addingTimeInterval(5)
        while !runningAutomations.isEmpty, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
        // Until none is left: stopping a session queues its last status write only after this point.
        while let write = pendingStatusWrites.values.first, Date() < deadline { await write.value }
        await flushPendingUpdates()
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
                try await ExternalTerminalLauncher().run(
                    executable: claude, arguments: ["--resume", agentID], in: record.directory,
                    bundleIdentifier: terminal.bundleIdentifier)
            } catch {
                errorMessage = String(
                    localized: "The external terminal could not open: \(String(describing: error))")
            }
        }
    }

    /// Reacts to a session's new state: the host's status file and, when it needs the user or ends, a notification.
    func sessionChanged(_ record: SessionRecord, previous: SessionState?) {
        guard let store, let host else { return }
        let title = snapshot.task(record.taskID)?.title
        let id = UUID()
        pendingStatusWrites[id] = Task { [weak self] in
            try? await store.writeStatus(hostID: host.id, record: record, title: title)
            self?.pendingStatusWrites[id] = nil
        }
        guard previous != record.state, previous != nil else { return }
        switch record.state {
        case .needsYou:
            notify(
                title: title ?? String(localized: "Session"),
                body: record.question ?? String(localized: "Claude finished and waits for your reply"),
                taskID: record.taskID)
        case .failed:
            notify(
                title: title ?? String(localized: "Session"), body: String(localized: "The session failed"),
                taskID: record.taskID)
        case .limited:
            notify(
                title: String(localized: "Claude limit reached"),
                body: record.question ?? String(localized: "Agent work pauses until the reset."),
                taskID: nil)
        default: break
        }
        if record.state == .limited { Task { await usage.refresh() } }
    }

    func notify(title: String, body: String, taskID: ItemID?) {
        guard !NSApp.isActive else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        // Not the reminders' "task" category: its Done and Snooze would act on the task, not answer the session.
        content.categoryIdentifier = "session"
        if let taskID { content.userInfo = ["taskID": taskID.rawValue] }
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "session-\(UUID())", content: content, trigger: nil))
    }

    // MARK: Agent proposals

    func acceptProposedSteps(_ status: HostStatus) {
        perform { try await $0.acceptProposedSteps(hostID: status.hostID, taskID: status.taskID) }
    }

    func acceptProposedEstimate(_ status: HostStatus) {
        perform { try await $0.acceptProposedEstimate(hostID: status.hostID, taskID: status.taskID) }
    }

    func dismissAgentNotes(_ status: HostStatus) {
        perform { try await $0.dismissStatusSection("Notes", hostID: status.hostID, taskID: status.taskID) }
    }

    // MARK: Agent access

    /// Starts the one MCP server of the app (specs/architecture.md §6): loopback HTTP, a token per session.
    func startAgentAccess(store: ContainerStore) async {
        let table = CommandTable(
            store: store,
            onAsk: { [weak self] taskID, question in
                await MainActor.run { self?.agentAsked(taskID: taskID, question: question) }
            },
            meetings: { [weak self] start, end in
                await MainActor.run { self?.events.filter { $0.start >= start && $0.start < end } ?? [] }
            })
        let host = MCPServerHost(table: table)
        do {
            mcpURL = try await host.start()
            mcpHost = host
        } catch {
            errorMessage = String(localized: "Mina's MCP server did not start: \(String(describing: error))")
        }
    }

    /// Access to Mina's MCP server for a session: a token scoped to the task, in a config file; both end with it.
    private func mcpAccess(for taskID: ItemID) async -> AutomationJob.MCPAccess? {
        guard let host else { return nil }
        let mcp = mcpHost.flatMap { server in mcpURL.map { (host: server, url: $0) } }
        return await AutomationJob.mcpAccess(mcp: mcp, scope: CommandScope(taskID: taskID, hostID: host.id))
    }

    private func agentAsked(taskID: ItemID, question: String) {
        notify(title: snapshot.task(taskID)?.title ?? String(localized: "Question"), body: question, taskID: taskID)
        scheduleReload()  // the question was written by the MCP command, not through `perform`
    }

    // MARK: Hosts

    /// Writes this host's file every few minutes (not every second: each write costs iCloud traffic).
    func startHeartbeat() {
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                guard let self, let store = self.store, let host = self.host else { return }
                try? await store.writeHost(id: host.id, name: host.name)
            }
        }
    }

    /// Starts sessions for tasks this Mac should pick up (product rule 4). Called after every change of the index.
    func pickUpTasks() {
        guard let host, store != nil else { return }
        for task in snapshot.allTasks where task.run && !task.isDone && !pendingPickups.contains(task.id) {
            guard PickupRules.mayRetry(task, failedAs: failedPickups[task.id]) else { continue }
            // The same host and run.allowed check as automations use.
            let allowed = AutomationEligibility.verdict(forTask: task, snapshot: snapshot, hostID: host.id) == .allowed
            let claimed = snapshot.statuses[task.id] != nil || sessions.latest(of: task.id) != nil
            if allowed,
                PickupRules.shouldPickUp(task: task, hostID: host.id, host: host.id, runAllowed: true, claimed: claimed)
            {
                pendingPickups.insert(task.id)
                startSession(for: task) { [weak self] started in
                    self?.pendingPickups.remove(task.id)
                    self?.failedPickups[task.id] = started ? nil : task
                }
            }
        }
    }

    /// Rows for the Hosts view.
    var hostRows: [HostRowData] {
        snapshot.hosts.map { info in
            let running = snapshot.statuses.values.filter { $0.hostID == info.id && $0.state.isActive }
            let work = running.compactMap { status in
                snapshot.task(status.taskID).map { "\($0.title) · \(status.state.label)" }
            }
            return HostRowData(
                id: info.id, name: info.name, isOnline: info.isOnline() || info.id == host?.id,
                isThisMac: info.id == host?.id,
                lastSeen: info.lastSeen, agents: info.agents, work: work.sorted())
        }
    }

    /// Marks a Mina worktree as trusted in Claude Code's configuration, off the main actor.
    nonisolated static func trust(_ folder: URL) async {
        await Task.detached(priority: .utility) {
            do { try ClaudeTrust().trust(folder) } catch {
                Logger(subsystem: "com.marcduerst.mina", category: "trust").error("Trust failed: \(error)")
            }
        }.value
    }

    // MARK: Remote Control

    /// What the task inherits for Remote Control, without its own setting (for "Inherit (…)").
    func inheritedRemoteControl(of task: TaskItem) -> InheritedValue<Bool> {
        var inheriting = task
        inheriting.remoteControl = nil
        return snapshot.remoteControl(of: inheriting)
    }

    /// `--remote-control <task title>` when the task (or the start menu) asks for it and this Claude Code offers it.
    private func remoteControlArguments(for task: TaskItem, override: Bool?, claude: String) async -> [String] {
        guard override ?? snapshot.remoteControl(of: task).value else { return [] }
        if claudeCapabilities == nil { claudeCapabilities = await ClaudeCapabilities.detect(claude: claude) }
        guard claudeCapabilities?.remoteControl == true else {
            errorMessage = String(
                localized: "This Claude Code has no Remote Control; the session started without it.")
            return []
        }
        return ["--remote-control", String(task.title.prefix(60))]
    }

    func setRemoteControl(_ on: Bool?) {
        perform { try await $0.setRemoteControl(on) }
    }

    /// What the terminal area of a task's detail shows for its newest session.
    enum SessionArea {
        /// The terminal is open in its own window.
        case window
        case terminal
        /// The session has no process but can be resumed (Mina quit, or the Claude limit).
        case resume
    }

    /// The terminal area for a session; nil when there is none to show (the details then get the height).
    func sessionArea(of record: SessionRecord?) -> SessionArea? {
        guard let record else { return nil }
        if detachedTerminals.contains(record.id) { return .window }
        if terminals.sessions.contains(record.id) { return .terminal }
        if record.state == .idle || record.state == .limited, record.agentSessionID != nil { return .resume }
        return nil
    }
}
