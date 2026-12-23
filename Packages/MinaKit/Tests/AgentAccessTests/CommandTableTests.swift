import Foundation
import MinaCore
import MinaStore
import Testing

@testable import AgentAccess

struct CommandTableTests {
    let root = FileManager.default.temporaryDirectory.appending(
        path: "mina-cmd-\(UUID().uuidString)", directoryHint: .isDirectory)

    struct Fixture {
        let table: CommandTable
        let store: ContainerStore
        let task: TaskItem
    }

    func makeTable() async throws -> Fixture {
        let store = ContainerStore(layout: ContainerLayout(root: root))
        try await store.prepare()
        try await store.load()
        var context = try await store.addContext(name: "Feed team")
        context.body = "We own the feed.\nMore details."
        context.repositories = [RepositoryRef(github: "example/feed", working: true)]
        let topic = try await store.addTopic(title: "Feed")
        var page = try await store.addPage(title: "Ranking", to: topic.id)
        page.summary = "How ranking works."
        page.body = "Signals: freshness."
        try await store.update(page, in: topic.id)
        context.knowledge = [topic.id]
        try await store.update(context)
        let list = try await store.addList(title: "Team")
        var team = list
        team.contexts = ContextChoice(added: [context.id])
        try await store.update(team)
        let task = try await store.addTask(title: "Clean up", to: .list(list.id))
        return Fixture(table: CommandTable(store: store), store: store, task: task)
    }

    @Test func indexAndReadStayInScope() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try await makeTable()
        let (table, task) = (fixture.table, fixture.task)
        let scope = CommandScope(taskID: task.id, hostID: "h1")
        let index = try await table.call("context_index", arguments: [:], scope: scope)
        #expect(index.contains("Context \"Feed team\""))
        #expect(index.contains("example/feed (working)"))
        #expect(index.contains("Ranking (ranking): How ranking works."))
        let page = try await table.call(
            "context_read", arguments: ["kind": .string("page"), "topic": .string("Feed"), "page": .string("ranking")],
            scope: scope)
        #expect(page.contains("Signals: freshness."))
        await #expect(throws: CommandError.self) {
            _ = try await table.call(
                "context_index", arguments: [:], scope: CommandScope(taskID: nil, hostID: "h1", readsAll: false))
        }
    }

    @Test func taskAddIsIdempotentBySource() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try await makeTable()
        let (table, store, task) = (fixture.table, fixture.store, fixture.task)
        let scope = CommandScope(taskID: task.id, hostID: "h1")
        let arguments: [String: JSONValue] = ["title": .string("Alert 42"), "source_key": .string("teams:alerts/42")]
        let first = try await table.call("task_add", arguments: arguments, scope: scope)
        let second = try await table.call("task_add", arguments: arguments, scope: scope)
        #expect(first.hasPrefix("Added"))
        #expect(second.hasPrefix("Exists already"))
        let reloaded = try await store.load()
        #expect(reloaded.allTasks.filter { $0.source?.key == "teams:alerts/42" }.count == 1)
    }

    /// Regression: two parallel `task_add` calls with the same source key both added a task.
    @Test func parallelTaskAddWithTheSameSourceAddsOnce() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try await makeTable()
        let (table, store, task) = (fixture.table, fixture.store, fixture.task)
        let scope = CommandScope(taskID: task.id, hostID: "h1")
        let arguments: [String: JSONValue] = ["title": .string("Alert 7"), "source_key": .string("teams:alerts/7")]
        async let first = table.call("task_add", arguments: arguments, scope: scope)
        async let second = table.call("task_add", arguments: arguments, scope: scope)
        _ = try await (first, second)
        let reloaded = try await store.load()
        #expect(reloaded.allTasks.filter { $0.source?.key == "teams:alerts/7" }.count == 1)
    }

    @Test func proposalsGoToTheHostsStatusNotTheTask() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try await makeTable()
        let (table, store, task) = (fixture.table, fixture.store, fixture.task)
        let scope = CommandScope(taskID: task.id, hostID: "h1")
        _ = try await table.call(
            "task_note",
            arguments: [
                "text": .string("Two events are still read."), "steps": .array([.string("Ask the checkout team")]),
            ], scope: scope)
        _ = try await table.call("task_estimate", arguments: ["estimate": .string("3h")], scope: scope)
        _ = try await table.call(
            "task_link", arguments: ["url": .string("https://github.com/example/feed/pull/1")], scope: scope)
        let status = try String(
            contentsOf: root.appending(path: "hosts/h1/status/\(task.id.rawValue).md"), encoding: .utf8)
        #expect(status.contains("## Proposed steps\n\n- [ ] Ask the checkout team"))
        #expect(status.contains("## Notes\n\nTwo events are still read."))
        #expect(status.contains("proposed-estimate: 3h"))
        #expect(status.contains("pull-request: https://github.com/example/feed/pull/1"))
        #expect(try await store.load().task(task.id)?.body == "")
    }

    @Test func knowledgeIsOnlyProposed() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try await makeTable()
        let (table, task) = (fixture.table, fixture.task)
        let scope = CommandScope(taskID: task.id, hostID: "h1")
        _ = try await table.call(
            "knowledge_propose",
            arguments: [
                "topic": .string("Feed"), "kind": .string("memory"), "text": .string("Keep the events."),
                "summary": .string("Keep them"),
            ],
            scope: scope)
        let proposals = try FileManager.default.contentsOfDirectory(
            atPath: root.appending(path: "hosts/h1/proposals").path)
        #expect(proposals.count == 1)
    }

    @Test func everyDescriptorIsCallable() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let table = try await makeTable().table
        for descriptor in CommandTable.descriptors {
            do {
                _ = try await table.call(
                    descriptor.name, arguments: [:], scope: CommandScope(taskID: nil, hostID: "h1"))
            } catch let error as CommandError {
                #expect(error != .unknownCommand(descriptor.name))
            }
        }
    }
}
