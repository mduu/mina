import MinaCore
import Testing

@testable import FeaturePlanning

struct MeetingPointsTests {
    @Test func tickedPointsMoveBelowOpenOnes() {
        let steps = Step.parse("- [x] Budget\n- [ ] Hiring\nNotes\n- [ ] Release plan")
        #expect(MeetingPoints.ordered(steps).map(\.text) == ["Hiring", "Release plan", "Budget"])
    }

    @Test func aNewPointFollowsTheLastOne() {
        #expect(MeetingPoints.adding("Roadmap", to: "") == "- [ ] Roadmap\n")
        #expect(MeetingPoints.adding("Roadmap", to: "Hello\n") == "Hello\n\n- [ ] Roadmap\n")
        #expect(
            MeetingPoints.adding("Roadmap", to: "- [ ] Hiring\nAfter") == "- [ ] Hiring\n- [ ] Roadmap\nAfter")
    }
}
