import Foundation
import Testing

@testable import FeatureHosts

@Test func thisMacFirstThenOnlineThenByName() {
    func row(_ name: String, online: Bool, this: Bool = false) -> HostRowData {
        HostRowData(id: name, name: name, isOnline: online, isThisMac: this, lastSeen: nil, agents: [], work: [])
    }
    let sorted = HostRowData.sortedForDisplay([
        row("studio", online: false), row("air", online: true), row("pro", online: true, this: true),
        row("Mini", online: true),
    ])
    #expect(sorted.map(\.name) == ["pro", "air", "Mini", "studio"])
}

struct HostSeenTextTests {
    @Test func showsMinutesNeverSeconds() {
        let now = Date(timeIntervalSinceReferenceDate: 1_000_000)
        #expect(HostRowData.seenText(now.addingTimeInterval(-20), now: now) == "just now")
        let text = HostRowData.seenText(now.addingTimeInterval(-182), now: now)
        #expect(text.contains("3") && !text.contains("sec"))
    }
}
