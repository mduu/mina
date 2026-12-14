import Foundation
import MinaCore
import MinaStore
import Testing

@testable import AgentAccess

/// Sessions started outside Mina link themselves to a task through `mina mcp`.
struct ExternalSessionTests {
    let tests = CommandTableTests()

    var outside: CommandScope {
        CommandScope(taskID: nil, hostID: "h1", agentSessionID: "abc-123", directory: "/tmp/research")
    }

    @Test func taskStartAddsALinkedTaskWithItsContext() async throws {
        defer { try? FileManager.default.removeItem(at: tests.root) }
        let fixture = try await tests.makeTable()
        let started = try await fixture.table.callLinking(
            "task_start",
            arguments: [
                "title": .string("Why the feed is slow"), "context": .string("feed"), "list": .string("Team"),
                "notes": .string("Started from a terminal"),
            ], scope: outside)
        #expect(started.text.contains("## Context: Feed team"))
        let snapshot = await fixture.store.current
        let task = try #require(snapshot.task(started.task))
        #expect(task.body == "Started from a terminal")
        #expect(snapshot.listRef(of: task.id) == fixture.snapshotList(snapshot))
        let status = try #require(snapshot.statuses[task.id])
        #expect(status.external && status.session == "abc-123" && status.directory == "/tmp/research")
    }

    @Test func sessionLinkFindsTheTaskByItsWords() async throws {
        defer { try? FileManager.default.removeItem(at: tests.root) }
        let fixture = try await tests.makeTable()
        let linked = try await fixture.table.callLinking(
            "session_link", arguments: ["task": .string("clean")], scope: outside)
        #expect(linked.task == fixture.task.id)
        await #expect(throws: CommandError.self) {
            try await fixture.table.callLinking(
                "session_link", arguments: ["task": .string("nothing like it")], scope: self.outside)
        }
        // A session Mina started is its task's already.
        await #expect(throws: CommandError.self) {
            try await fixture.table.callLinking(
                "session_link", arguments: ["task": .string("clean")],
                scope: CommandScope(taskID: fixture.task.id, hostID: "h1"))
        }
    }

    @Test func taskAddTakesAContextAndList() async throws {
        defer { try? FileManager.default.removeItem(at: tests.root) }
        let fixture = try await tests.makeTable()
        let text = try await fixture.table.call(
            "task_add",
            arguments: [
                "title": .string("Cap retries at three"), "context": .string("Feed team"),
                "notes": .string("Conclusion: three retries are enough."),
            ], scope: outside)
        #expect(text.hasPrefix("Added: Cap retries at three"))
        let snapshot = await fixture.store.current
        let task = try #require(snapshot.allTasks.first { $0.title == "Cap retries at three" })
        #expect(snapshot.listRef(of: task.id) == .inbox)
        #expect(task.contexts.added.count == 1)
        #expect(task.body.contains("three retries"))
    }
}

extension CommandTableTests.Fixture {
    /// The list of the fixture's task.
    func snapshotList(_ snapshot: Snapshot) -> ListRef? { snapshot.listRef(of: task.id) }
}
