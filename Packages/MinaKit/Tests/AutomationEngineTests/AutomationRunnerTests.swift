import Foundation
import MinaCore
import Testing

@testable import AutomationEngine

struct AutomationRunnerTests {
    /// Regression: a run that ended without a result said only "The run left no result.", never why.
    @Test func aRunWithoutResultKeepsWhyItEnded() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "mina-runner-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let script = folder.appending(path: "claude")
        try Data("#!/bin/sh\necho 'not logged in' >&2\nexit 2\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        let progress = await AutomationRunner().run(
            AutomationRunner.Request(
                automation: try #require(ItemID("r5j8d2nw")), claude: script.path, arguments: ["--", "hi"],
                directory: folder,
                limitMinutes: 1))
        #expect(progress.state == SessionState.failed)
        #expect(progress.result?.contains("exit status 2") == true)
        #expect(progress.result?.contains("not logged in") == true)
    }
}
