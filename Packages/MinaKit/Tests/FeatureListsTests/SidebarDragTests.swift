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
}
