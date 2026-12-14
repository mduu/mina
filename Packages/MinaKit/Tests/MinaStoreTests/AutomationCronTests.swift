import Foundation
import MinaCore
import Testing

@testable import MinaStore

struct AutomationCronTests {
    @Test func readsTheEarlierFormAndWritesCron() async throws {
        let container = TemporaryContainer()
        try container.write(
            "---\nid: r5j8d2nw\ntitle: Alerts\ntask: a3v7t9pk\ntrigger:\n  schedule:\n    days: [tue, thu]\n"
                + "    every: 2h\n    from: \"08:00\"\n    until: \"15:00\"\nenabled: true\n---\n",
            to: "automations/alerts-r5j8d2nw.md")
        let snapshot = try await container.store.load()
        var automation = try #require(snapshot.automations.first)
        #expect(automation.schedule.crons.map(\.description) == ["0 8-14/2 * * 2,4"])
        automation.schedule = Schedule(spec: ScheduleSpec(times: Array(stride(from: 480, through: 1080, by: 30))))
        try await container.store.update(automation)
        let text = try container.read("automations/alerts-r5j8d2nw.md")
        #expect(text.contains("cron: [0 8-18 * * *, 30 8-17 * * *]"))
        #expect(!text.contains("schedule:"))
        let reloaded = try await container.store.load()
        #expect(reloaded.automations.first?.schedule == automation.schedule)
    }

    @Test func oneCronLineIsAPlainValue() async throws {
        let container = TemporaryContainer()
        try container.write(
            "---\nid: r5j8d2nw\ntitle: Weekdays\ntask: a3v7t9pk\ntrigger:\n  cron: \"0 8 * * 1-5\"\n---\n",
            to: "automations/weekdays-r5j8d2nw.md")
        let snapshot = try await container.store.load()
        #expect(snapshot.automations.first?.schedule.summary == "Weekdays at 08:00")
    }

    /// An automation carries its own prompt (the body) and contexts; it needs no task.
    @Test func promptAndContextsLiveInTheAutomation() async throws {
        let container = TemporaryContainer()
        _ = try await container.store.load()
        let ops = try #require(ItemID("s4c8r2tc"))
        let personal = try #require(ItemID("p2k8w4mz"))
        let added = try await container.store.addAutomation(
            title: "Alerts", prompt: "Check the alerts channel.",
            contexts: ContextChoice(added: [ops], removed: [personal]), schedule: Schedule(at: (8, 0)))
        let file = try #require(
            FileManager.default.contentsOfDirectory(atPath: container.root.appending(path: "automations").path).first)
        let text = try container.read("automations/\(file)")
        #expect(text.contains("contexts: [s4c8r2tc]"))
        #expect(text.contains("contexts-removed: [p2k8w4mz]"))
        #expect(!text.contains("task:"))
        #expect(text.hasSuffix("---\nCheck the alerts channel.\n"))
        let reloaded = try #require(try await container.store.load().automations.first)
        #expect(reloaded == added)
        #expect(!reloaded.runsTask)
    }

    /// Files written before automations had their own prompt still name a task.
    @Test func anOlderAutomationStillRunsItsTask() async throws {
        let container = TemporaryContainer()
        try container.write(
            "---\nid: r5j8d2nw\ntitle: Weekdays\ntask: a3v7t9pk\ntrigger:\n  cron: \"0 8 * * 1-5\"\n---\n",
            to: "automations/weekdays-r5j8d2nw.md")
        let automation = try #require(try await container.store.load().automations.first)
        #expect(automation.runsTask)
        #expect(automation.task == ItemID("a3v7t9pk"))
    }
}
