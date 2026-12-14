import MinaCore
import Testing

@testable import FeatureTasks

struct TaskSectionInSightTests {
    /// Regression: a task ticked off left the list, but its detail stayed open.
    @Test func aTickedOffTaskLeavesSight() throws {
        let id = try #require(ItemID("7k3m9pqa"))
        let task = TaskItem(id: id, title: "Pay the invoice")
        let open = TaskSection(id: "open", tasks: [task])
        let completed = TaskSection(id: "done", title: "Completed", tasks: [task], collapsible: true)
        #expect(TaskSection.keepsInSight(id, in: [open]))
        #expect(!TaskSection.keepsInSight(id, in: [completed]))
        #expect(!TaskSection.keepsInSight(id, in: []))
    }
}
