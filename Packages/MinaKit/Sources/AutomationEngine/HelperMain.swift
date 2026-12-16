import AgentAccess
import AppKit
import Foundation
import MinaCore
import MinaStore
import OSLog
import Platform
import UserNotifications

/// The background helper (`specs/session_host.md` §3): launchd starts it every minute and on wake. It reads only
/// automations and runs, runs what is due, posts a notification per result, and exits. Nothing stays resident.
public enum HelperMain {
    private static let logger = Logger(subsystem: "com.marcduerst.mina", category: "helper")

    /// Automations and runs, after ending this host's stale runs and deleting its expired ones.
    static func tidiedRuns(in store: ContainerStore, hostID: String) async throws -> Snapshot {
        var light = try await store.loadAutomationsOnly()
        if !AutomationPlanner.stale(light.runs, host: hostID).isEmpty {
            await AutomationPlanner.endStaleRuns(in: store, runs: light.runs, hostID: hostID)
            light = try await store.loadAutomationsOnly()
        }
        await AutomationPlanner.deleteExpiredRuns(
            in: store, runs: light.runs, hostID: hostID, days: light.runRetentionDays)
        return light
    }

    /// Runs one pass and returns the exit code.
    public static func run() async -> Int32 {
        guard let configuration = HelperConfiguration.load() else {
            logger.info("No helper configuration yet; nothing to do")
            return 0
        }
        let root = URL(filePath: configuration.dataRoot, directoryHint: .isDirectory)
        let host = HostIdentity.current(makeID: { ItemID.random().rawValue })
        let store = ContainerStore(layout: ContainerLayout(root: root))
        do {
            let light = try await tidiedRuns(in: store, hostID: host.id)
            let now = Date()
            var state = HelperState.load()
            let fingerprint = HelperState.fingerprint(of: root)
            let due = state.unchecked(
                AutomationPlanner.due(light.automations, runs: light.runs, now: now), now: now, fingerprint: fingerprint
            )
            guard !due.isEmpty else { return 0 }
            // Whether they may run here needs the contexts, so the whole container; then remember the ones that may
            // not, so the next passes stay cheap until their next scheduled time.
            let full = try await store.load()
            let runnable = AutomationEligibility.runnable(due, snapshot: full, hostID: host.id)
            state.remember(
                notRunnable: due.filter { automation in !runnable.contains { $0.id == automation.id } }, now: now,
                fingerprint: fingerprint)
            state.save()
            guard !runnable.isEmpty else { return 0 }
            guard let claude = ClaudeLocator.find() else {
                logger.error("Claude Code was not found; due automations wait")
                return 1
            }
            let mcp = await startMCP(store: store)
            let runner = AutomationRunner()
            let stop = stopOnTerminate(runner)
            defer { stop.cancel() }
            let job = AutomationJob(
                store: store, hostID: host.id, claude: claude, extraArguments: configuration.claudeArguments,
                runner: runner,
                worktrees: ManagedWorktrees(
                    dataRoot: URL(filePath: configuration.dataRoot, directoryHint: .isDirectory)),
                mcp: mcp)
            for automation in runnable {
                guard let run = await job.run(automation) else { continue }
                await notify(automation: automation, run: run, store: store)
                await addInboxTaskAfterRepeatedFailure(of: automation, run: run, store: store)
            }
            await mcp?.host.stop()
            return 0
        } catch {
            logger.error("Helper pass failed: \(error)")
            return 1
        }
    }

    private static func startMCP(store: ContainerStore) async -> (host: MCPServerHost, url: URL)? {
        let host = MCPServerHost(
            table: CommandTable(
                store: store,
                onAsk: { taskID, question in
                    let fallback = String(
                        localized: "Question", comment: "Notification title when an agent asks a question")
                    let title = await store.current.task(taskID)?.title ?? fallback
                    await post(title: title, body: question, taskID: taskID)
                },
                meetings: { start, end in await meetings(from: start, to: end) }))
        guard let url = try? await host.start() else { return nil }
        return (host, url)
    }

    /// The meetings for `plan_read` (the briefing asks for them): this Mac's calendars that count as mine in Mina's
    /// settings, if macOS lets the helper read the calendar; otherwise none.
    private static func meetings(from start: Date, to end: Date) async -> [CalendarEvent] {
        let source = EventKitCalendarSource()
        guard await source.authorizationStatus() == .granted else {
            logger.info("No calendar access for the helper; plan_read has no meetings")
            return []
        }
        let mine = CalendarChoice.mine(
            in: UserDefaults(suiteName: CalendarChoice.defaultsSuite), calendars: await source.calendars())
        return await source.events(from: start, to: end, calendarIDs: mine).sorted { $0.start < $1.start }
    }

    /// launchd stops the helper with SIGTERM (the user switched it off): stop the agent with it.
    private static func stopOnTerminate(_ runner: AutomationRunner) -> any DispatchSourceSignal {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM)
        source.setEventHandler {
            Task {
                await runner.stopAll()
                exit(0)
            }
        }
        source.resume()
        return source
    }

    /// After two failed runs in a row, a task in the Inbox (`specs/projectidea.md` §5.4), also with Mina closed. Its
    /// source key names the failed run, so the app noticing the same run does not add a second one.
    private static func addInboxTaskAfterRepeatedFailure(
        of automation: Automation, run: AutomationRun, store: ContainerStore
    ) async {
        guard run.state == .failed else { return }
        let recent = await store.current.runs.filter { $0.automation == automation.id }.prefix(2)
        guard recent.count == 2, recent.allSatisfy({ $0.state == .failed }) else { return }
        _ = try? await store.addTask(
            title: "Automation “\(automation.title)” failed twice", to: .inbox,
            source: TaskSource(key: AutomationFailure.sourceKey(run: run.id), url: nil))
    }

    private static func notify(automation: Automation, run: AutomationRun, store: ContainerStore) async {
        switch run.state {
        case .done:
            await post(
                title: automation.title, body: String(localized: "The result waits for your review."),
                taskID: automation.task)
        case .limited:
            await post(
                title: String(localized: "Claude limit reached"),
                body: String(localized: "\(automation.title) did not run to the end."), taskID: nil)
        default:
            await post(title: automation.title, body: String(localized: "The run failed."), taskID: automation.task)
        }
    }

    /// Posts as Mina (the helper lives inside Mina.app and has no bundle of its own); skipped while Mina runs, which
    /// notices the finished run file and notifies itself.
    private static func post(title: String, body: String, taskID: ItemID?) async {
        let mina = "com.marcduerst.mina"
        if !NSRunningApplication.runningApplications(withBundleIdentifier: mina).isEmpty { return }
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.categoryIdentifier = "task"
        if let taskID { content.userInfo = ["taskID": taskID.rawValue] }
        do {
            try await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
            logger.info("Posted a notification")
        } catch {
            logger.error("Notification failed: \(error, privacy: .public)")
        }
    }
}
