import Foundation
import MinaCore
import MinaStore
import Testing

@testable import AgentAccess

/// Meeting notes are not to-dos for agents, sessions without a task read all of Mina, and `task_done`.
struct AgentReadingTests {
    let root = FileManager.default.temporaryDirectory.appending(
        path: "mina-read-\(UUID().uuidString)", directoryHint: .isDirectory)

    struct Fixture {
        let store: ContainerStore
        let table: CommandTable
        let task: TaskItem
        let other: TaskItem
        let pastNote: TaskItem
        let comingEvent: CalendarEvent
    }

    func event(_ id: String, _ title: String, hoursFromNow: Double) -> CalendarEvent {
        let start = Date().addingTimeInterval(hoursFromNow * 3600)
        return CalendarEvent(
            externalID: id, title: title, start: start, end: start.addingTimeInterval(3600), calendarID: "c1")
    }

    func makeFixture() async throws -> Fixture {
        let store = ContainerStore(layout: ContainerLayout(root: root))
        try await store.prepare()
        try await store.load()
        var context = try await store.addContext(name: "Private")
        context.body = "Home things."
        try await store.update(context)
        let list = try await store.addList(title: "Work")
        let task = try await store.addTask(title: "Write report", to: .list(list.id)) {
            $0.due = .moment(Date().addingTimeInterval(-3600))
        }
        let other = try await store.addTask(title: "Buy milk", to: .inbox) {
            $0.contexts = $0.contexts.adding(context.id)
            $0.body = "From the farm shop."
        }
        // A note of a meeting two days ago, never ticked off: what the briefing took for an open to-do.
        let pastNote = try await store.addMeetingNote(
            for: event("e1", "Goals Preparation", hoursFromNow: -48), series: false, in: .inbox)
        let comingEvent = event("e2", "Goals Review", hoursFromNow: 2)
        var comingNote = try await store.addMeetingNote(for: comingEvent, series: false, in: .inbox)
        comingNote.body = "- [ ] Bring numbers\n- [x] Book room"
        try await store.update(comingNote)
        let table = CommandTable(store: store, meetings: { _, _ in [comingEvent] })
        return Fixture(
            store: store, table: table, task: task, other: other, pastNote: pastNote, comingEvent: comingEvent)
    }

    /// Regression: `plan_read` for the week listed the notes of past meetings as overdue tasks.
    @Test func planShowsMeetingNotesWithTheirMeetingOnly() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try await makeFixture()
        let scope = CommandScope(taskID: fixture.task.id, hostID: "h1")
        for range in ["today", "week"] {
            let plan = try await fixture.table.call("plan_read", arguments: ["range": .string(range)], scope: scope)
            #expect(plan.contains("Write report"))
            #expect(!plan.contains("Goals Preparation"), "range \(range)")
            #expect(plan.contains("Goals Review — note “Goals Review”"))
            #expect(plan.contains("1 open checklist item"))
            #expect(plan.contains("is not a to-do"))
        }
    }

    @Test func planOfAPastDayListsWhatWasDone() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try await makeFixture()
        try await fixture.store.setDone(fixture.other.id, true)
        let today = DateValue.day(of: Date()).text()
        let plan = try await fixture.table.call(
            "plan_read", arguments: ["from": .string(today), "days": .string("1")],
            scope: CommandScope(taskID: nil, hostID: "h1"))
        #expect(plan.contains("Done in this period:\n- Buy milk"))
        await #expect(throws: CommandError.self) {
            _ = try await fixture.table.call(
                "plan_read", arguments: ["from": .string(today), "days": .string("40")],
                scope: CommandScope(taskID: nil, hostID: "h1"))
        }
    }

    /// Regression: `task_find` gave a meeting note like any open task.
    @Test func taskFindMarksMeetingNotes() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try await makeFixture()
        let found = try await fixture.table.call(
            "task_find", arguments: ["query": .string("goals")], scope: CommandScope(taskID: nil, hostID: "h1"))
        let past = try #require(found.split(separator: "\n").first { $0.contains("Goals Preparation") })
        #expect(past.contains("meeting note of “Goals Preparation”"))
        #expect(past.contains("past: nothing to do"))
        let coming = try #require(found.split(separator: "\n").first { $0.contains("Goals Review") })
        #expect(!coming.contains("past"))
    }

    @Test func aSessionOfATaskReadsOnlyItsTask() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try await makeFixture()
        let scope = CommandScope(taskID: fixture.task.id, hostID: "h1")
        #expect(!scope.readsAll)
        let own = try await fixture.table.call("task_read", arguments: [:], scope: scope)
        #expect(own.hasPrefix("# Write report"))
        #expect(own.contains("overdue"))
        await #expect(throws: CommandError.self) {
            _ = try await fixture.table.call("task_read", arguments: ["task": .string("milk")], scope: scope)
        }
        for name in ["task_list", "automation_list"] {
            await #expect(throws: CommandError.self) {
                _ = try await fixture.table.call(name, arguments: [:], scope: scope)
            }
        }
        await #expect(throws: CommandError.self) {
            _ = try await fixture.table.call(
                "context_read", arguments: ["kind": .string("context"), "name": .string("Private")], scope: scope)
        }
        let overview = try await fixture.table.call("mina_overview", arguments: [:], scope: scope)
        #expect(overview.contains("- Work — 1 open"))
        #expect(!overview.contains("Automations:"))
    }

    @Test func aSessionWithoutATaskReadsAllOfMina() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try await makeFixture()
        // Started outside Mina, then linked to a task: it keeps reading all.
        let scope = CommandScope(taskID: nil, hostID: "h1", agentSessionID: "s1", directory: "/tmp")
        let linked = CommandScope(
            taskID: fixture.task.id, hostID: "h1", agentSessionID: "s1", directory: "/tmp", readsAll: scope.readsAll)
        for scope in [scope, linked] {
            let other = try await fixture.table.call("task_read", arguments: ["task": .string("milk")], scope: scope)
            #expect(other.contains("Contexts: Private"))
            #expect(other.contains("From the farm shop."))
            let notes = try await fixture.table.call(
                "context_read", arguments: ["kind": .string("context"), "name": .string("Private")], scope: scope)
            #expect(notes == "Home things.")
        }
        let open = try await fixture.table.call("task_list", arguments: [:], scope: scope)
        #expect(open.contains("Buy milk") && open.contains("Write report"))
        #expect(!open.contains("Goals"))
        let notes = try await fixture.table.call("task_list", arguments: ["state": .string("notes")], scope: scope)
        #expect(notes.contains("Goals Preparation") && !notes.contains("Buy milk"))
        let byText = try await fixture.table.call(
            "task_list", arguments: ["query": .string("farm"), "context": .string("Private")], scope: scope)
        #expect(byText.contains("Buy milk") && !byText.contains("Write report"))
        let index = try await fixture.table.call("context_index", arguments: [:], scope: scope)
        #expect(index.contains("All contexts of Mina:") && index.contains("Context \"Private\""))
    }

    @Test func taskDoneTicksOffAndReopens() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try await makeFixture()
        let own = CommandScope(taskID: fixture.task.id, hostID: "h1")
        await #expect(throws: CommandError.self) {
            _ = try await fixture.table.call("task_done", arguments: ["task": .string("milk")], scope: own)
        }
        let done = try await fixture.table.call("task_done", arguments: [:], scope: own)
        #expect(done.hasPrefix("Done: “Write report”"))
        #expect(await fixture.store.current.task(fixture.task.id)?.isDone == true)

        let all = CommandScope(taskID: nil, hostID: "h1")
        _ = try await fixture.table.call(
            "task_done", arguments: ["task": .string(fixture.other.id.rawValue)], scope: all)
        #expect(await fixture.store.current.task(fixture.other.id)?.isDone == true)
        let reopened = try await fixture.table.call(
            "task_done", arguments: ["task": .string(fixture.other.id.rawValue), "reopen": .bool(true)], scope: all)
        #expect(reopened.hasPrefix("Reopened"))
        #expect(await fixture.store.current.task(fixture.other.id)?.isDone == false)

        let minutes = try await fixture.table.call(
            "task_done", arguments: ["task": .string(fixture.pastNote.id.rawValue)], scope: all)
        #expect(minutes.contains("minutes of its meeting"))
    }

    @Test func taskDoneLeavesTheNoteOfARecurringMeetingToTheUser() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = try await makeFixture()
        let series = try await fixture.store.addMeetingNote(
            for: event("e3", "Weekly", hoursFromNow: -1), series: true, in: .inbox)
        await #expect(throws: CommandError.self) {
            _ = try await fixture.table.call(
                "task_done", arguments: ["task": .string(series.id.rawValue)],
                scope: CommandScope(taskID: nil, hostID: "h1"))
        }
        #expect(await fixture.store.current.task(series.id)?.isDone == false)
    }
}
