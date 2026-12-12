import Foundation
import MinaCore
import Testing

@testable import MinaStore

struct RemoteControlTests {
    @Test func inheritsAndRoundTrips() async throws {
        let container = TemporaryContainer()
        try container.write("---\nformat: 1\nremote-control: true\n---\n", to: "mina.md")
        try container.write("---\nid: a3v7t9pk\ntitle: Check\n---\n", to: "inbox/check-a3v7t9pk.md")
        let snapshot = try await container.store.load()
        let id = try #require(ItemID("a3v7t9pk"))
        var task = try #require(snapshot.task(id))
        #expect(snapshot.remoteControl(of: task) == InheritedValue(value: true, origin: .settings))
        task.remoteControl = false
        try await container.store.update(task)
        #expect(try container.read("inbox/check-a3v7t9pk.md").contains("remote-control: false"))
        let reloaded = try await container.store.load()
        let again = try #require(reloaded.task(task.id))
        #expect(reloaded.remoteControl(of: again) == InheritedValue(value: false, origin: .task))
    }
}

struct RemoteSessionTests {
    @Test func statusCarriesTheRemoteSessionAndTheLinkIsChecked() async throws {
        let container = TemporaryContainer()
        try await container.store.prepare()
        try await container.store.load()
        let taskID = try #require(ItemID("a3v7t9pk"))
        var record = SessionRecord(taskID: taskID, directory: URL(filePath: "/tmp"), state: .needsYou)
        record.remoteSessionID = "session_01Abc"
        try await container.store.writeStatus(hostID: "h7pc3m2a", record: record)
        let snapshot = try await container.store.load()
        #expect(snapshot.statuses[taskID]?.remoteSession == "session_01Abc")
        #expect(RemoteSession.url("session_01Abc")?.absoluteString == "https://claude.ai/code/session_01Abc")
        #expect(RemoteSession.url("../etc?x=1") == nil)
        #expect(RemoteSession.url(nil) == nil)
    }
}

struct MissingCreatedTests {
    /// Regression: a task file without `created` got `created: 0001-…` written on its next update.
    @Test func missingCreatedIsNotWritten() async throws {
        let container = TemporaryContainer()
        try container.write("---\nformat: 1\n---\n", to: "mina.md")
        try container.write("---\nid: a3v7t9pk\ntitle: Check\n---\n", to: "inbox/check-a3v7t9pk.md")
        let snapshot = try await container.store.load()
        var task = try #require(snapshot.allTasks.first)
        task.flagged = true
        try await container.store.update(task)
        #expect(!(try container.read("inbox/check-a3v7t9pk.md").contains("created")))
    }
}
