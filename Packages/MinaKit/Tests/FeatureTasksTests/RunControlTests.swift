import Foundation
import MinaCore
import Testing

@testable import FeatureTasks

struct RunControlTests {
    private func task(run: Bool) -> TaskItem {
        var task = TaskItem(title: "Fix the build", created: Date())
        task.run = run
        return task
    }

    @Test func startsOnTheMacItsContextNames() {
        #expect(RunControl(task: task(run: false), target: .host("Studio"), status: nil) == .ready(host: "Studio"))
        #expect(RunControl(task: task(run: true), target: .host("Studio"), status: nil) == .waiting(host: "Studio"))
    }

    @Test func showsTheStateAMacWrote() {
        let control = RunControl(task: task(run: true), target: .host("Studio"), status: ("Studio", .needsYou))
        #expect(control == .started(host: "Studio", state: .needsYou))
        #expect(control.message == "Needs you on Studio")
    }

    @Test func saysWhyNoMacStartsIt() {
        #expect(RunControl(task: task(run: false), target: .noHost, status: nil) == .unavailable(.noHost))
        #expect(
            RunControl(task: task(run: true), target: .notAllowed("Studio"), status: nil)
                == .unavailable(.notAllowed("Studio")))
    }
}
