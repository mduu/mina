import AgentAccess
import AutomationEngine
import FeatureAutomations
import FeatureSessions
import Foundation
import MinaCore
import MinaStore
import Platform

/// Automations: a trigger runs a prompt headless, on the Mac its contexts name (specs/projectidea.md §5.4). The helper runs scheduled ones
/// (specs/session_host.md §3); the app runs them while the helper is off, and always for *Run Now*.
extension AppModel {
    var selectedAutomation: Automation? {
        selectedAutomationID.flatMap { id in snapshot.automations.first { $0.id == id } }
    }

    func runs(of automation: ItemID) -> [AutomationRun] { snapshot.runs.filter { $0.automation == automation } }

    // MARK: Review

    /// Results that wait for review: in *Needs you* and counted in the sidebar.
    var newResults: [NewResult] {
        reviews.unread(in: snapshot).map { run in
            NewResult(
                run: run,
                title: snapshot.automations.first { $0.id == run.automation }?.title
                    ?? String(localized: "Automation"))
        }
    }

    func markRead(_ results: [NewResult]) {
        reviews.markRead(results.map(\.run.id), runs: snapshot.runs)
    }

    /// Opening an automation reads its results.
    func markRead(automation: ItemID) {
        reviews.markRead(runs(of: automation).filter { !$0.state.isActive }.map(\.id), runs: snapshot.runs)
    }

    /// Shows the automation of a result, which reads it.
    func open(_ result: NewResult) {
        selection = .automations
        selectedAutomationID = result.run.automation
    }

    /// Today's newest result of the briefing automation, for *Today*.
    var briefingRun: AutomationRun? {
        snapshot.briefingRun(on: Date())
    }

    // MARK: Scheduling

    /// While the helper is on, it runs scheduled automations (also with Mina closed); otherwise the app arms one timer
    /// for the next due run (no polling) and catches up a run missed while the Mac slept or Mina was closed.
    func scheduleAutomations(now: Date = Date()) {
        automationTimer?.cancel()
        guard let host, let store else { return }
        adoptTaskAutomations()
        // Runs left in "running" by a crash would block their automation for good (the helper ends them too, but it
        // may be off). Each is tried once per launch, so a write that keeps failing cannot loop.
        // A run of this app whose agent just ended is not stale: its job is about to write the result.
        let stale = AutomationPlanner.stale(snapshot.runs, host: host.id)
            .filter { !staleRunsTried.contains($0.id) && !runningAutomations.contains($0.automation) }
        if !stale.isEmpty {
            staleRunsTried.formUnion(stale.map(\.id))
            let runs = stale
            Task {
                await AutomationPlanner.endStaleRuns(in: store, runs: runs, hostID: host.id)
                snapshot = await store.current
                scheduleAutomations()
            }
            return
        }
        pruneRunsOncePerDay(now: now, store: store, hostID: host.id)
        guard !helperIsOn else { return }
        let mine = AutomationEligibility.runnable(snapshot.automations, snapshot: snapshot, hostID: host.id)
        let running = Set(snapshot.runs.filter { $0.state == .running }.map(\.automation)).union(runningAutomations)
        for automation in AutomationPlanner.due(mine, runs: snapshot.runs, now: now)
        where !running.contains(automation.id) {
            runAutomation(automation, byHand: false)
        }
        guard let date = AutomationPlanner.nextDue(mine, after: now) else { return }
        automationTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(1, date.timeIntervalSinceNow)))
            guard !Task.isCancelled, let self else { return }
            scheduleAutomations(now: Date())
        }
    }

    // MARK: Running

    /// Whether a run of the automation is in progress, here or in the helper.
    func isRunning(_ automation: ItemID) -> Bool {
        runningAutomations.contains(automation)
            || snapshot.runs.contains { $0.automation == automation && $0.state == .running }
    }

    /// `byHand`: Run Now. Scheduled runs (on every reload) report a missing Claude Code once per launch, not each time.
    func runAutomation(_ automation: Automation, byHand: Bool = true) {
        guard !isRunning(automation.id), let store, let host else { return }
        if let reason = AutomationEligibility.verdict(for: automation, snapshot: snapshot, hostID: host.id).reason {
            if byHand {
                errorMessage = String(localized: "“\(automation.title)” does not run on this Mac. \(reason)")
            }
            return
        }
        guard let claude = ClaudeLocator.find() else {
            if byHand || !claudeMissingReported {
                errorMessage = String(localized: "Claude Code was not found, so automations cannot run.")
                claudeMissingReported = true
            }
            return
        }
        runningAutomations.insert(automation.id)
        let mcp = mcpHost.flatMap { host in mcpURL.map { (host: host, url: $0) } }
        let job = AutomationJob(
            store: store, hostID: host.id, claude: claude, extraArguments: Self.extraClaudeArguments,
            runner: automationRunner, mcp: mcp)
        Task {
            let run = await job.run(automation) { _ in
                let current = await store.current
                await MainActor.run { self.snapshot = current }
            }
            runningAutomations.remove(automation.id)
            if let run { automationFinished(automation, run: run) }
        }
    }

    /// Stops a run, also one the helper started (by its agent's process id, after checking it is still `claude`).
    func stopAutomation(_ automation: Automation) {
        let runner = automationRunner
        if runningAutomations.contains(automation.id) {
            Task { await runner.stop(automation.id) }
        } else if let run = snapshot.runs.first(where: {
            $0.automation == automation.id && $0.state == .running && $0.host == host?.id
        }),
            let pid = run.pid, ProcessNames.name(of: pid)?.contains("claude") == true
        {
            kill(pid, SIGTERM)
        }
    }

    /// Continues a run as an interactive session in the app (`claude --resume`), in the folder the run worked in
    /// (Claude Code keeps sessions per folder) and with Mina's MCP server.
    func continueRun(_ run: AutomationRun) {
        guard let session = run.session else {
            errorMessage = String(localized: "This run has no Claude Code session to continue.")
            return
        }
        let directory =
            run.directory.map { URL(filePath: $0, directoryHint: .isDirectory) }
            ?? FileManager.default.homeDirectoryForCurrentUser
        let failure = String(localized: "The run could not be continued")
        if let task = run.task {
            resumeAgentSession(session, taskID: task, directory: directory, worktree: nil, failure: failure)
            reveal(task)
            return
        }
        // A session belongs to a task: following up on a run is work of its own, so it gets one in the Inbox.
        let title = snapshot.automations.first { $0.id == run.automation }?.title ?? String(localized: "Automation")
        perform { store in
            let task = try await store.addTask(title: String(localized: "Follow up on “\(title)”"), to: .inbox)
            await MainActor.run {
                self.resumeAgentSession(
                    session, taskID: task.id, directory: directory, worktree: nil, failure: failure)
                self.reveal(task.id)
            }
        }
    }

    /// Runs the helper finished since the last reload: notify as for the app's own runs (the helper's own notification
    /// may not be allowed), and arm the timer again after automations changed on disk.
    func noticeHelperRuns(previous: [AutomationRun]) {
        let before = Dictionary(previous.map { ($0.id, $0.state) }, uniquingKeysWith: { first, _ in first })
        for run in snapshot.runs where run.host == host?.id && run.state != .running && before[run.id] == .running {
            guard !runningAutomations.contains(run.automation),
                let automation = snapshot.automations.first(where: { $0.id == run.automation })
            else { continue }
            automationFinished(automation, run: run)
        }
        scheduleAutomations()
    }

    private func automationFinished(_ automation: Automation, run: AutomationRun) {
        switch run.state {
        case .done:
            notify(
                title: automation.title, body: String(localized: "The result waits for your review."),
                taskID: automation.task)
        case .limited:
            notify(
                title: String(localized: "Claude limit reached"),
                body: String(localized: "\(automation.title) did not run to the end."), taskID: nil)
        default:
            notify(title: automation.title, body: String(localized: "The run failed."), taskID: automation.task)
            // Once per streak: on the second failure in a row, not again on the third. Added as typed, not through
            // quick capture (a title with "!" or a date word would change the task).
            let recent = runs(of: automation.id).prefix(3).map { $0.state == .failed }
            if recent.prefix(2) == [true, true], recent.count < 3 || !recent[2] {
                // The same source key as the helper uses, so only one of them adds the task.
                let title = "Automation “\(automation.title)” failed twice"
                let source = TaskSource(key: AutomationFailure.sourceKey(run: run.id), url: nil)
                perform { _ = try await $0.addTask(title: title, to: .inbox, source: source) }
            }
        }
    }

    // MARK: Editing

    /// A new automation; for a selected task, with its title, notes and contexts as the start of the prompt. The
    /// automation does not link the task: it keeps its own copy.
    func addAutomation(for task: TaskItem? = nil) {
        let prompt = task.map(Self.prompt(of:)) ?? ""
        let contexts = task.map(ownContexts(of:)) ?? ContextChoice()
        perform { store in
            let automation = try await store.addAutomation(
                title: task?.title ?? String(localized: "New automation"), prompt: prompt, contexts: contexts,
                schedule: Schedule(days: [1, 2, 3, 4, 5], at: (8, 0)))
            await MainActor.run {
                self.selection = .automations
                self.selectedAutomationID = automation.id
                self.scheduleAutomations()
            }
        }
    }

    /// Automations written before they had their own prompt run a task: the app moves the task's prompt and contexts
    /// into the automation and ticks the task off (it served only the automation; the Logbook keeps it). Once per
    /// automation and launch, so a write that keeps failing cannot loop.
    func adoptTaskAutomations() {
        let pending = snapshot.automations.filter { $0.runsTask && !adoptedAutomations.contains($0.id) }
        guard !pending.isEmpty else { return }
        adoptedAutomations.formUnion(pending.map(\.id))
        var adopted: [Automation] = []
        var finished: [ItemID] = []
        for automation in pending {
            guard let id = automation.task, let task = snapshot.task(id) else { continue }
            var updated = automation
            updated.prompt = Self.prompt(of: task)
            updated.contexts = ownContexts(of: task)
            updated.task = nil
            adopted.append(updated)
            let othersRunIt = snapshot.automations.contains { $0.id != automation.id && $0.task == id }
            if !task.isDone, !othersRunIt { finished.append(id) }
        }
        guard !adopted.isEmpty else { return }
        let automations = adopted
        let tasks = finished
        perform { store in
            for automation in automations { try await store.update(automation) }
            for id in tasks { try await store.setDone(id, true) }
        }
    }

    /// A task's title and notes as an automation's prompt.
    static func prompt(of task: TaskItem) -> String {
        let notes = task.body.trimmingCharacters(in: .whitespacesAndNewlines)
        return notes.isEmpty ? task.title : task.title + "\n\n" + notes
    }

    /// A task's contexts as an automation's: those from its group, list and itself, and the personal ones it leaves
    /// out.
    func ownContexts(of task: TaskItem) -> ContextChoice {
        let effective = snapshot.effectiveContexts(of: task)
        return ContextChoice(
            added: effective.filter { $0.origin != .personal }.map(\.id),
            removed: snapshot.personalContexts.filter { id in !effective.contains { $0.id == id } })
    }

    func update(_ automation: Automation) {
        perform { store in
            try await store.update(automation)
            await MainActor.run { self.scheduleAutomations() }
        }
    }

    func deleteAutomation(_ automation: Automation) {
        selectedAutomationID = nil
        perform { try await $0.deleteAutomation(automation.id) }
    }

    /// Sets how long each Mac keeps its automation runs, and applies it now.
    func setRunRetention(_ days: Int) {
        runsPrunedOn = nil
        perform { try await $0.setRunRetention(days: days) }
        scheduleAutomations()
    }

    /// Deletes this Mac's runs older than `run-retention-days`, at most once a day.
    private func pruneRunsOncePerDay(now: Date, store: ContainerStore, hostID: String) {
        if let last = runsPrunedOn, Calendar.current.isDate(last, inSameDayAs: now) { return }
        runsPrunedOn = now
        let runs = snapshot.runs
        let days = snapshot.runRetentionDays
        Task {
            await AutomationPlanner.deleteExpiredRuns(in: store, runs: runs, hostID: hostID, days: days)
            snapshot = await store.current
        }
    }

    /// The daily briefing template (specs/projectidea.md §5.9): a weekday automation with the prompt.
    func createBriefing() {
        perform { store in
            let automation = try await store.addAutomation(
                title: "Daily briefing",
                prompt: """
                    Write my briefing for today in at most 12 lines: use plan_read (today, and on Mondays the week). \
                    What matters most, what should start now to be ready in time, which meetings have no note yet, \
                    and whether the planned work fits the free time. Plain Markdown, no greeting.

                    """,
                schedule: Schedule(days: [1, 2, 3, 4, 5], at: (7, 45)), briefing: true)
            await MainActor.run {
                self.selection = .automations
                self.selectedAutomationID = automation.id
                self.scheduleAutomations()
            }
        }
    }

    /// Rows of the automations list.
    var automationRows: [AutomationRow] {
        let unread = Dictionary(grouping: reviews.unread(in: snapshot), by: \.automation).mapValues(\.count)
        return snapshot.automations.map { automation in
            let last = runs(of: automation.id).first
            return AutomationRow(
                id: automation.id, title: automation.title, schedule: automation.schedule.summary,
                next: automation.enabled ? automation.schedule.next(after: Date()) : nil, lastState: last?.state,
                lastRun: last?.started,
                enabled: automation.enabled, isRunning: isRunning(automation.id), unread: unread[automation.id] ?? 0)
        }
    }
}

extension Automation {
    /// The automation with other contexts.
    func with(contexts: ContextChoice) -> Automation {
        var copy = self
        copy.contexts = contexts
        return copy
    }
}
