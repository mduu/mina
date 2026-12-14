import Foundation
import MinaCore
import Testing

@testable import FeatureSessions

@MainActor
struct SessionHubTests {
    @Test func launchCarriesHooksPromptAndIdsAndLogsMoveTheState() throws {
        let storage = FileManager.default.temporaryDirectory.appending(
            path: "mina-hub-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: storage) }
        let hub = SessionHub(storage: storage)
        let task = try #require(ItemID("7k3m9pqa"))
        var changes: [SessionState] = []
        hub.onChange = { record, _ in changes.append(record.state) }
        let (record, launch) = try hub.begin(
            SessionHub.Request(taskID: task, directory: storage, prompt: "# Task: Thing", claude: "/usr/bin/claude"))
        #expect(launch.arguments.first == "--settings")
        #expect(launch.arguments.suffix(2) == ["--", "# Task: Thing"])
        #expect(launch.environment["MINA_TASK_ID"] == "7k3m9pqa")
        let settings = try String(contentsOfFile: launch.arguments[1], encoding: .utf8)
        #expect(settings.contains(hub.log(for: record.id).path))

        let lines = [
            #"{"date": 1, "event": {"hook_event_name": "SessionStart", "session_id": "abc"}}"#,
            #"{"date": 2, "event": {"hook_event_name": "UserPromptSubmit", "session_id": "abc"}}"#,
            #"{"hook_event_name": "Notification", "session_id": "abc", "message": "Claude needs your permission"}"#,
        ]
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: hub.log(for: record.id))
        hub.readLogs()
        let updated = try #require(hub.latest(of: task))
        #expect(updated.state == .needsYou)
        #expect(updated.question == "Claude needs your permission")
        #expect(updated.agentSessionID == "abc")
        #expect(hub.needingYou.count == 1)
        #expect(changes.first == .claimed)

        let reopened = SessionHub(storage: storage)
        #expect(reopened.latest(of: task)?.state == .idle)
        // Regression: the old log is not played again after a restart (it moved the session back to needs-you).
        reopened.readLogs()
        #expect(reopened.latest(of: task)?.state == .idle)
        #expect(launch.environment["PATH"] == nil)
    }
}

struct StateMachineTests {
    let base = SessionRecord(taskID: ItemID("7k3m9pqa") ?? .random(), directory: URL(filePath: "/tmp"))

    @Test func remoteSessionFromTheHookLogReachesTheRecord() throws {
        let line = #"{"date": 1797000000, "remote": "session_01Abc", "event": {"hook_event_name": "SessionStart"}}"#
        let event = try #require(HookEvent(logLine: line))
        #expect(event.remoteSessionID == "session_01Abc")
        let record = SessionStateMachine.apply(event, to: base)
        #expect(record.remoteSessionID == "session_01Abc")
        #expect(SessionStateMachine.apply(HookEvent(name: "Stop"), to: record).remoteSessionID == "session_01Abc")
    }

    @Test func stopAfterQuestionKeepsNeedsYou() {
        var record = SessionStateMachine.apply(HookEvent(name: "Notification", message: "Approve?"), to: base)
        record = SessionStateMachine.apply(HookEvent(name: "Stop"), to: record)
        #expect(record.state == .needsYou)
        record = SessionStateMachine.apply(HookEvent(name: "UserPromptSubmit"), to: record)
        #expect(record.state == .running)
        #expect(record.question == nil)
    }

    /// Regression: a session whose turn ended with a question showed as "Waiting" and not in Needs you.
    @Test func finishedTurnNeedsYou() {
        var record = SessionStateMachine.apply(HookEvent(name: "SessionStart"), to: base)
        #expect(record.state == .idle)
        record = SessionStateMachine.apply(HookEvent(name: "UserPromptSubmit"), to: record)
        record = SessionStateMachine.apply(HookEvent(name: "SubagentStop"), to: record)
        #expect(record.state == .running)
        record = SessionStateMachine.apply(HookEvent(name: "Stop"), to: record)
        #expect(record.state == .needsYou)
        #expect(record.question == nil)
    }

    @Test func limitIsNotAFailure() {
        var record = SessionStateMachine.apply(
            HookEvent(name: "Notification", message: "Claude usage limit reached"), to: base)
        record = SessionStateMachine.apply(HookEvent(name: "SessionEnd"), to: record)
        #expect(record.state == .limited)
    }
}
