import MinaCore
import Testing

@testable import FeatureLists

struct SidebarDragTests {
    @Test func payloadsRoundTrip() throws {
        let id = try #require(ItemID("q4n2c7xe"))
        #expect(SidebarDrag(SidebarDrag.list(id).payload) == .list(id))
        #expect(SidebarDrag(SidebarDrag.group(id).payload)?.groupID == id)
        #expect(SidebarDrag("q4n2c7xe") == nil)
    }

    /// Groups: A B C D. Dropping is before or after a title, counted among the groups without the moving one.
    @Test func aDroppedGroupGoesBeforeOrAfterTheTitle() {
        #expect(SidebarDrag.groupIndex(from: 3, onto: 0, after: false) == 0)  // D before A: D A B C
        #expect(SidebarDrag.groupIndex(from: 0, onto: 2, after: true) == 2)  // A after C: B C A D
        #expect(SidebarDrag.groupIndex(from: 0, onto: 3, after: true) == 3)  // A after D: B C D A
        #expect(SidebarDrag.groupIndex(from: 2, onto: 1, after: false) == 1)  // C before B: A C B D
        #expect(SidebarDrag.groupIndex(from: 1, onto: 1, after: true) == 1)  // B on itself: no change
        #expect(SidebarDrag.groupIndex(from: 1, onto: 2, after: false) == 1)  // B before C: no change
    }
}
