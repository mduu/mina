import Foundation
import MinaCore
import MinaStore
import Synchronization
import Testing

@testable import AutomationEngine

/// A runner that records what it was asked to run and returns a fixed result.
final class FakeRunner: AutomationRunning, Sendable {
    private let requests = Mutex<[AutomationRunner.Request]>([])

    var recorded: [AutomationRunner.Request] { requests.withLock { $0 } }

    func run(_ request: AutomationRunner.Request, onStart: @Sendable (Int32) async -> Void) async -> RunProgress {
        requests.withLock { $0.append(request) }
        await onStart(4242)
        var progress = RunProgress()
        progress.session = "session-1"
        progress.result = "All quiet."
        return progress
    }
}

/// A worktree that is a fixed folder, or fails.
struct FakeWorktrees: WorktreePreparing {
    var folder = URL(filePath: "/tmp/mina-worktree", directoryHint: .isDirectory)
    var failure: (any Error)?

    func prepare(_ repository: RepositoryRef, taskID: ItemID, title: String) async throws -> URL {
        if let failure { throw failure }
        return folder
    }
}

struct WorktreeFailed: Error {}

struct AutomationJobTests {
    let root = FileManager.default.temporaryDirectory.appending(
        path: "mina-job-\(UUID().uuidString)", directoryHint: .isDirectory)

    /// A container with one task in a context that names `contextHost`, allows running as given, and has a repository
    /// unless `repository` is false.
    func container(contextHost: String = "h1", allowed: Bool = true, repository: Bool = true) async throws
        -> (ContainerStore, Automation)
    {
        func write(_ text: String, _ path: String) throws {
            let url = root.appending(path: path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        try write("---\nformat: 1\n---\n", "mina.md")
        let repo = repository ? "repositories:\n  - path: /tmp/mina-source\n    working: true\n" : ""
        try write(
            "---\nid: s4c8r2tc\nname: Ops\nhost: \(contextHost)\nrun:\n  allowed: \(allowed)\n\(repo)---\n",
            "contexts/ops-s4c8r2tc.md")
        try write("---\nid: a3v7t9pk\ntitle: Check alerts\ncontexts: [s4c8r2tc]\n---\n", "inbox/check-a3v7t9pk.md")
        let store = ContainerStore(layout: ContainerLayout(root: root))
        _ = try await store.load()
        let automation = Automation(
            id: try #require(ItemID("r5j8d2nw")), title: "Alerts", task: try #require(ItemID("a3v7t9pk")),
            schedule: Schedule(at: (8, 0)))
        return (store, automation)
    }

    @Test func eligibilityNeedsThisHostAndRunAllowed() async throws {
        let (store, automation) = try await container()
        let snapshot = await store.current
        #expect(AutomationEligibility.verdict(for: automation, snapshot: snapshot, hostID: "h1") == .allowed)
        #expect(AutomationEligibility.verdict(for: automation, snapshot: snapshot, hostID: "h2") == .otherHost("h1"))
        let (blocked, _) = try await container(allowed: false)
        #expect(
            AutomationEligibility.verdict(for: automation, snapshot: await blocked.current, hostID: "h1")
                == .runNotAllowed)
        var orphan = automation
        orphan.task = ItemID.random()
        #expect(AutomationEligibility.verdict(for: orphan, snapshot: snapshot, hostID: "h1") == .taskMissing)
        #expect(AutomationEligibility.runnable([automation], snapshot: snapshot, hostID: "h2").isEmpty)
    }

    @Test func runsInTheWorktreeAndWritesTheRun() async throws {
        let (store, automation) = try await container()
        let runner = FakeRunner()
        let job = AutomationJob(
            store: store, hostID: "h1", claude: "/usr/bin/true", runner: runner, worktrees: FakeWorktrees())
        let run = try #require(await job.run(automation))
        #expect(run.state == .done)
        #expect(run.directory == "/tmp/mina-worktree")
        #expect(runner.recorded.first?.directory.path == "/tmp/mina-worktree")
        let stored = try await store.load().runs.first { $0.id == run.id }
        #expect(stored?.result == "All quiet.\n")
        #expect(stored?.directory == "/tmp/mina-worktree")
    }

    /// Regression: a run on another host's task, or one its context does not allow, must not start at all.
    @Test func otherHostNeverRuns() async throws {
        let (store, automation) = try await container(contextHost: "h2")
        let runner = FakeRunner()
        let job = AutomationJob(
            store: store, hostID: "h1", claude: "/usr/bin/true", runner: runner, worktrees: FakeWorktrees())
        #expect(await job.run(automation) == nil)
        #expect(runner.recorded.isEmpty)
        #expect(try await store.load().runs.isEmpty)
    }

    /// Regression: a worktree that cannot be prepared fails the run instead of starting the agent in the home folder.
    @Test func worktreeFailureFailsTheRun() async throws {
        let (store, automation) = try await container()
        let runner = FakeRunner()
        let job = AutomationJob(
            store: store, hostID: "h1", claude: "/usr/bin/true", runner: runner,
            worktrees: FakeWorktrees(failure: WorktreeFailed()))
        let run = try #require(await job.run(automation))
        #expect(run.state == .failed)
        #expect(run.result.contains("worktree"))
        #expect(runner.recorded.isEmpty)
    }

    @Test func withoutRepositoryTheRunUsesTheHomeFolder() async throws {
        let (store, automation) = try await container(repository: false)
        let runner = FakeRunner()
        let job = AutomationJob(
            store: store, hostID: "h1", claude: "/usr/bin/true", runner: runner, worktrees: FakeWorktrees())
        let run = try #require(await job.run(automation))
        #expect(run.directory == FileManager.default.homeDirectoryForCurrentUser.path)
    }

    /// Regression: tools and the time limit came from every context of the task, also ones of other hosts.
    @Test func toolsComeOnlyFromContextsThatLetThisHostRun() async throws {
        let (store, automation) = try await container()
        let other =
            "---\nid: o5k2m8wq\nname: Elsewhere\nhost: h2\nrun:\n  allowed: true\n  tools: [Bash]\n  limit-minutes: 99\n---\n"
        try Data(other.utf8).write(to: root.appending(path: "contexts/elsewhere-o5k2m8wq.md"))
        let ops = try String(contentsOf: root.appending(path: "contexts/ops-s4c8r2tc.md"), encoding: .utf8)
            .replacingOccurrences(
                of: "  allowed: true\n", with: "  allowed: true\n  tools: [Read]\n  limit-minutes: 10\n")
        try Data(ops.utf8).write(to: root.appending(path: "contexts/ops-s4c8r2tc.md"))
        try Data("---\nid: a3v7t9pk\ntitle: Check alerts\ncontexts: [s4c8r2tc, o5k2m8wq]\n---\n".utf8)
            .write(to: root.appending(path: "inbox/check-a3v7t9pk.md"))
        _ = try await store.load()
        let runner = FakeRunner()
        let job = AutomationJob(
            store: store, hostID: "h1", claude: "/usr/bin/true", runner: runner, worktrees: FakeWorktrees())
        _ = await job.run(automation)
        let request = try #require(runner.recorded.first)
        #expect(request.limitMinutes == 10)
        let tools = request.arguments.drop { $0 != "--allowedTools" }.dropFirst().first
        #expect(tools == "Read")
        // Regression: the prompt followed `--allowedTools` directly, which took it as a tool, so every run failed.
        #expect(request.arguments.suffix(2).first == "--")
    }

    /// Regression: a run whose file could not be written started anyway, and the next pass started it again.
    @Test func unwritableRunFileDoesNotStartTheRun() async throws {
        let (store, automation) = try await container()
        try FileManager.default.createDirectory(at: root.appending(path: "hosts"), withIntermediateDirectories: true)
        try Data("not a folder".utf8).write(to: root.appending(path: "hosts/h1"))
        let runner = FakeRunner()
        let job = AutomationJob(
            store: store, hostID: "h1", claude: "/usr/bin/true", runner: runner, worktrees: FakeWorktrees())
        #expect(await job.run(automation) == nil)
        #expect(runner.recorded.isEmpty)
    }

    /// An automation with its own prompt and contexts runs without a task: its contexts pick the Mac.
    @Test func anAutomationOfItsOwnRunsOnTheMacItsContextsName() async throws {
        let (store, _) = try await container()
        let automation = Automation(
            id: try #require(ItemID("r5j8d2nw")), title: "Alerts", prompt: "Look for new alerts.",
            contexts: ContextChoice(added: [try #require(ItemID("s4c8r2tc"))]), schedule: Schedule(at: (8, 0)))
        let snapshot = await store.current
        #expect(AutomationEligibility.verdict(for: automation, snapshot: snapshot, hostID: "h2") == .otherHost("h1"))
        var homeless = automation
        homeless.contexts = ContextChoice()
        #expect(AutomationEligibility.verdict(for: homeless, snapshot: snapshot, hostID: "h1") == .otherHost(nil))
        let runner = FakeRunner()
        let job = AutomationJob(
            store: store, hostID: "h1", claude: "/usr/bin/true", runner: runner, worktrees: FakeWorktrees())
        let run = try #require(await job.run(automation))
        #expect(run.task == nil)
        #expect(run.state == .done)
        let prompt = try #require(runner.recorded.first?.arguments.last)
        #expect(prompt.hasPrefix("# Automation: Alerts\n\nLook for new alerts."))
        #expect(prompt.contains("## Context: Ops"))
        #expect(!prompt.contains("ask_user"))
        let stored = try await store.load().runs.first { $0.id == run.id }
        #expect(stored?.task == nil)
    }

    /// Regression: the briefing ended with an account of the run ("Result: I wrote the briefing …"). Now it writes
    /// only a short note: Mina lists the meetings and tasks itself.
    @Test func aBriefingIsToldToWriteOnlyTheNote() {
        let briefing = AutomationJob.note(hasTask: false, briefing: true)
        #expect(briefing.contains("write only the note, at most three sentences"))
        #expect(!briefing.contains("short result for review"))
        #expect(AutomationJob.note(hasTask: false).contains("short result for review"))
    }
}
