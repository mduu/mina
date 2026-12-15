import Foundation
import MinaCore
import Platform
import Testing

@testable import MinaStore

/// A container in a temporary folder, removed when the test ends.
final class TemporaryContainer {
    let root = FileManager.default.temporaryDirectory.appending(
        path: "mina-store-\(UUID().uuidString)", directoryHint: .isDirectory)
    lazy var store = ContainerStore(layout: ContainerLayout(root: root))

    func write(_ text: String, to path: String) throws {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    func read(_ path: String) throws -> String {
        String(decoding: try Data(contentsOf: root.appending(path: path)), as: UTF8.self)
    }

    deinit { try? FileManager.default.removeItem(at: root) }
}

struct ContainerStoreTests {
    @Test func preparesANewContainer() async throws {
        let container = TemporaryContainer()
        try await container.store.prepare()
        let settings = try container.read("mina.md")
        #expect(settings.contains("format: 1"))
        #expect(settings.contains("theme: terracotta"))
        #expect(FileManager.default.fileExists(atPath: container.root.appending(path: "inbox").path))
    }

    @Test func loadsTheSpecExample() async throws {
        let container = TemporaryContainer()
        try container.write(
            """
            ---
            id: q4n2c7xe
            title: Team
            group: w3b6n8qd
            order: a1
            contexts: [k2v8w1rd]
            ---
            Work for the team.
            """, to: "lists/team/_list.md")
        try container.write(
            """
            ---
            id: 7k3m9pqa
            title: Clean up feed tracking
            created: 2026-12-11T09:12:00+01:00
            start: 2026-12-15
            due: 2026-12-18
            remind: [-1d, 2026-12-16T14:00:00+01:00]
            estimate: 2h
            flagged: true
            tags: [cleanup]
            order: a3
            contexts: [k2v8w1rd]
            run: true
            ---
            Remove the old feed tracking events. Check first who still reads them.

            - [x] Review the tickets
            - [ ] Open the pull request
            """, to: "lists/team/clean-up-feed-tracking-7k3m9pqa.md")
        try container.write("---\nid: w3b6n8qd\ntitle: Work\norder: a1\n---\n", to: "groups/work-w3b6n8qd.md")
        let snapshot = try await container.store.load()
        let list = try #require(snapshot.lists.first)
        #expect(list.title == "Team")
        #expect(list.group == ItemID("w3b6n8qd"))
        #expect(snapshot.groups.map(\.title) == ["Work"])
        let task = try #require(snapshot.tasks(in: .list(list.id)).first)
        #expect(task.title == "Clean up feed tracking")
        #expect(task.due == .day(year: 2026, month: 12, day: 18))
        #expect(task.flagged && task.run)
        #expect(task.tags == ["cleanup"])
        #expect(task.steps.map(\.isDone) == [true, false])
        #expect(snapshot.problems.isEmpty)
    }

    @Test func updatingKeepsUnknownKeysAndBody() async throws {
        let container = TemporaryContainer()
        let path = "inbox/thing-7k3m9pqa.md"
        try container.write(
            "---\nid: 7k3m9pqa\ntitle: Thing\ncreated: 2026-12-11T09:12:00+01:00\nremind: [-1d]\ncustom-key: keep me\n---\n"
                + "My notes\n- [ ] one\n",
            to: path)
        try await container.store.load()
        let id = try #require(ItemID("7k3m9pqa"))
        try await container.store.setDone(id, true)
        let text = try container.read(path)
        #expect(text.contains("custom-key: keep me"))
        #expect(text.contains("remind:"))
        #expect(text.contains("created: 2026-12-11T09:12:00+01:00"))
        #expect(text.contains("done: "))
        #expect(text.hasSuffix("---\nMy notes\n- [ ] one\n"))
        let reloaded = try await container.store.load()
        #expect(reloaded.task(id)?.isDone == true)
    }

    @Test func addsTasksInOrderAndReadsThemBack() async throws {
        let container = TemporaryContainer()
        try await container.store.prepare()
        try await container.store.load()
        let first = try await container.store.addTask(title: "First thing", to: .inbox)
        let second = try await container.store.addTask(title: "Zweite Sache: Ölwechsel!", to: .inbox)
        #expect((first.order ?? "") < (second.order ?? ""))
        let snapshot = try await container.store.load()
        #expect(snapshot.tasks(in: .inbox).map(\.title) == ["First thing", "Zweite Sache: Ölwechsel!"])
        let file = try #require(snapshot.taskFiles[second.id])
        #expect(file.lastPathComponent == "zweite-sache-olwechsel-\(second.id.rawValue).md")
    }

    @Test func listsGroupsMoveAndDelete() async throws {
        let container = TemporaryContainer()
        try await container.store.prepare()
        try await container.store.load()
        let group = try await container.store.addGroup(title: "Work")
        let list = try await container.store.addList(title: "Team", group: group.id)
        let task = try await container.store.addTask(title: "Move me", to: .inbox)
        try await container.store.move(task.id, to: .list(list.id))
        var snapshot = try await container.store.load()
        #expect(snapshot.lists(in: group.id).map(\.title) == ["Team"])
        #expect(snapshot.tasks(in: .inbox).isEmpty)
        #expect(snapshot.tasks(in: .list(list.id)).map(\.title) == ["Move me"])
        try await container.store.delete(task.id)
        snapshot = try await container.store.load()
        #expect(snapshot.allTasks.isEmpty)
    }

    @Test func togglesOnlyTheStepLine() async throws {
        let container = TemporaryContainer()
        let path = "inbox/steps-7k3m9pqa.md"
        try container.write("---\nid: 7k3m9pqa\ntitle: Steps\n---\nIntro\n- [ ] a\n  - [ ] nested\n- [x] b\n", to: path)
        try await container.store.load()
        let id = try #require(ItemID("7k3m9pqa"))
        try await container.store.setStep(id, line: 1, done: true)
        #expect(try container.read(path).hasSuffix("---\nIntro\n- [x] a\n  - [ ] nested\n- [x] b\n"))
    }

    @Test func reportsBrokenFilesInsteadOfDroppingThemSilently() async throws {
        let container = TemporaryContainer()
        try container.write("---\ntitle: no id\n---\n", to: "inbox/broken.md")
        try container.write("---\nid: 7k3m9pqa\n: : bad yaml [\n---\n", to: "inbox/bad.md")
        let snapshot = try await container.store.load()
        #expect(snapshot.problems.count == 2)
        #expect(snapshot.allTasks.isEmpty)
    }

    @Test func writesHostFile() async throws {
        let container = TemporaryContainer()
        try await container.store.writeHost(id: "h7pc3m2a", name: "Test Mac", agents: ["claude-code 2.1"])
        let text = try container.read("hosts/h7pc3m2a/host.md")
        #expect(text.contains("name: Test Mac"))
        #expect(text.contains("last-seen: "))
    }
}

struct PlanningCodecTests {
    @Test func roundTripsRemindersEstimateAndRepeat() async throws {
        let container = TemporaryContainer()
        let path = "inbox/report-7k3m9pqa.md"
        try container.write(
            "---\nid: 7k3m9pqa\ntitle: Report\ndue: 2026-12-16\nremind: [-1d, start-30m]\nestimate: 2h\n"
                + "repeat:\n  every: 1w\n  on: [mon, thu]\n  from: due\nkeep: yes\n---\n- [x] step\n",
            to: path)
        let snapshot = try await container.store.load()
        let id = try #require(ItemID("7k3m9pqa"))
        let task = try #require(snapshot.task(id))
        #expect(task.reminders == [.fromDue(-86_400), .fromStart(-1800)])
        #expect(task.estimate == Effort(minutes: 120))
        #expect(task.repeatRule == RepeatRule(unit: .week, on: [1, 4], from: .due))
        try await container.store.setDone(id, true)
        let text = try container.read(path)
        #expect(text.contains("keep: yes"))
        #expect(text.contains("last-done: "))
        #expect(!text.contains("\ndone: "))
        #expect(text.contains("due: 2026-12-17"))
        #expect(text.hasSuffix("---\n- [ ] step\n"))
        #expect(text.contains("remind: [-1d, start-30m]"), "\(text)")
    }
}

struct MeetingNoteTests {
    let event = CalendarEvent(
        externalID: "7B1C-ABC", title: "Weekly sync", start: Date(timeIntervalSince1970: 1_797_000_000),
        end: Date(timeIntervalSince1970: 1_797_001_800), calendarID: "work")

    @Test func createsAndReadsANote() async throws {
        let container = TemporaryContainer()
        try await container.store.prepare()
        try await container.store.load()
        let note = try await container.store.addMeetingNote(for: event, series: true, in: .inbox)
        let snapshot = try await container.store.load()
        let read = try #require(snapshot.task(note.id))
        #expect(read.meeting == MeetingLink(event: "7B1C-ABC", at: event.start, title: "Weekly sync", series: true))
        #expect(read.due == .moment(event.start))
        #expect(read.meeting?.matches(event) == true)
    }

    /// Regression: an all-day meeting's note was due at midnight, so it showed as overdue all day.
    @Test func allDayMeetingNoteIsDueThatDay() async throws {
        let container = TemporaryContainer()
        try await container.store.prepare()
        try await container.store.load()
        var allDay = event
        allDay.isAllDay = true
        let note = try await container.store.addMeetingNote(for: allDay, series: true, in: .inbox)
        #expect(note.due == .day(of: allDay.start))
        let next = allDay.start.addingTimeInterval(7 * 86_400)
        try await container.store.completeMeetingNote(note.id, nextOccurrence: next)
        let snapshot = try await container.store.load()
        #expect(snapshot.task(note.id)?.due == .day(of: next))
    }

    @Test func seriesNoteKeepsMinutesAndCarriesOpenPoints() async throws {
        let container = TemporaryContainer()
        try await container.store.prepare()
        try await container.store.load()
        var note = try await container.store.addMeetingNote(for: event, series: true, in: .inbox)
        note.body = "Agenda\n- [x] Release plan\n- [ ] Hiring\n"
        try await container.store.update(note)
        let next = event.start.addingTimeInterval(7 * 86_400)
        try await container.store.completeMeetingNote(note.id, nextOccurrence: next)
        let snapshot = try await container.store.load()
        let tasks = snapshot.tasks(in: .inbox)
        #expect(tasks.count == 2)
        let series = try #require(snapshot.task(note.id))
        #expect(series.body == "Agenda\n- [ ] Hiring\n")
        #expect(series.meeting?.at == next)
        #expect(!series.isDone)
        let minutes = try #require(tasks.first { $0.id != note.id })
        #expect(minutes.isDone)
        #expect(minutes.meeting?.series == false)
        #expect(minutes.body.contains("- [x] Release plan"))
    }
}

struct RunRetentionStoreTests {
    @Test func unreadableSettingsKeepEveryRunAndAreNotOverwritten() async throws {
        let container = TemporaryContainer()
        try container.write("---\ntheme: [unclosed\n---\n", to: "mina.md")
        let snapshot = try await container.store.load()
        #expect(snapshot.runRetentionDays == 0)
        #expect(try await container.store.loadAutomationsOnly().runRetentionDays == 0)
        await #expect(throws: ContainerStore.StoreError.unreadableSettings) {
            try await container.store.setRunRetention(days: 7)
        }
        #expect(try container.read("mina.md").contains("[unclosed"))
    }

    @Test func aRetentionThatIsNoNumberKeepsEveryRun() async throws {
        let container = TemporaryContainer()
        try container.write("---\nformat: 1\nrun-retention-days: 90d\n---\n", to: "mina.md")
        #expect(try await container.store.load().runRetentionDays == 0)
    }

    @Test func theRetentionIsReadAndWritten() async throws {
        let container = TemporaryContainer()
        try container.write("---\nformat: 1\nrun-retention-days: 7\n---\n", to: "mina.md")
        #expect(try await container.store.load().runRetentionDays == 7)
        try await container.store.setRunRetention(days: 90)
        #expect(try container.read("mina.md").contains("run-retention-days: 90"))
        #expect(try container.read("mina.md").contains("format: 1"))
    }

    @Test func deletingRunsRemovesOnlyThisHostsFiles() async throws {
        let container = TemporaryContainer()
        let run = "---\nautomation: r5j8d2nw\nstarted: 2026-11-01T07:30:00+01:00\nstate: done\n---\nOld\n"
        try container.write(run, to: "hosts/mine/runs/2026-11-01-0730-r5j8d2nw.md")
        try container.write(run, to: "hosts/theirs/runs/2026-11-01-0730-r5j8d2nw.md")
        _ = try await container.store.load()
        try await container.store.deleteRuns(["2026-11-01-0730-r5j8d2nw"], hostID: "mine")
        let fm = FileManager.default
        #expect(
            !fm.fileExists(atPath: container.root.appending(path: "hosts/mine/runs/2026-11-01-0730-r5j8d2nw.md").path))
        #expect(
            fm.fileExists(atPath: container.root.appending(path: "hosts/theirs/runs/2026-11-01-0730-r5j8d2nw.md").path))
        #expect(await container.store.current.runs.map(\.host) == ["theirs"])
    }
}

struct OwnWritesTests {
    @Test func onlyThisMacsStatusRunsAndHostFileNeedNoReload() {
        let root = URL(filePath: "/tmp/mina-own-writes", directoryHint: .isDirectory)
        #expect(OwnWrites.isOwn("/tmp/mina-own-writes/hosts/me/status/7k3m9pqa.md", root: root, hostID: "me"))
        #expect(
            OwnWrites.isOwn("/tmp/mina-own-writes/hosts/me/runs/2026-12-15-0730-r5j8d2nw.md", root: root, hostID: "me"))
        #expect(OwnWrites.isOwn("/tmp/mina-own-writes/hosts/me/host.md", root: root, hostID: "me"))
        #expect(!OwnWrites.isOwn("/tmp/mina-own-writes/hosts/me/proposals/k4p7m2xa.md", root: root, hostID: "me"))
        #expect(!OwnWrites.isOwn("/tmp/mina-own-writes/hosts/other/status/7k3m9pqa.md", root: root, hostID: "me"))
        #expect(!OwnWrites.isOwn("/tmp/mina-own-writes/lists/checkout/a.md", root: root, hostID: "me"))
    }

    @Test func aStatusOnlyFresherByLessThanAMinuteIsNotWrittenAgain() throws {
        var old = MarkdownDocument()
        old.set("state", "running")
        old.set("updated", plain: "2026-12-15T09:00:00+01:00")
        var fresh = old
        fresh.set("updated", plain: "2026-12-15T09:00:30+01:00")
        #expect(ContainerStore.onlyFreshened(fresh, from: old, within: 60))
        fresh.set("updated", plain: "2026-12-15T09:01:30+01:00")
        #expect(!ContainerStore.onlyFreshened(fresh, from: old, within: 60))
        var changed = old
        changed.set("state", "needs-you")
        changed.set("updated", plain: "2026-12-15T09:00:10+01:00")
        #expect(!ContainerStore.onlyFreshened(changed, from: old, within: 60))
    }
}
