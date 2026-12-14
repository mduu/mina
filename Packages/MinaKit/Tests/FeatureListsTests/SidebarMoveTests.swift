import Foundation
import MinaCore
import Testing

@testable import FeatureLists

struct SidebarMoveTests {
    let work = ListGroup(title: "Work")
    let home = ListGroup(title: "Private")
    let inbox2 = TaskList(title: "Loose", folder: "loose")

    let lists: [TaskList]

    init() {
        var checkout = TaskList(title: "Checkout", folder: "checkout")
        checkout.group = work.id
        var platform = TaskList(title: "Platform", folder: "platform")
        platform.group = work.id
        var household = TaskList(title: "Household", folder: "household")
        household.group = home.id
        lists = [inbox2, checkout, platform, household]
    }

    /// Rows: 0 Loose · 1 Work · 2 Checkout · 3 Platform · 4 Private · 5 Household
    var rows: [SidebarEntry] { SidebarEntry.rows(groups: [work, home], lists: lists) }

    @Test func rowsFollowTheSidebar() {
        #expect(rows.map(\.id).count == 6)
        #expect(rows[1] == .group(work.id))
        #expect(SidebarEntry.rows(groups: [work], lists: [])[0] == .empty(group: nil))
        #expect(SidebarEntry.rows(groups: [work], lists: [])[2] == .empty(group: work.id))
    }

    @Test func aGroupGoesOnlyBetweenGroups() {
        // Private before Work's title.
        #expect(SidebarMove.resolve(rows, source: [4], destination: 1) == .placeGroup(home.id, 0))
        // Private among Work's lists, nearer Work's title: before Work.
        #expect(SidebarMove.resolve(rows, source: [4], destination: 2) == .placeGroup(home.id, 0))
        // Work to the end.
        #expect(SidebarMove.resolve(rows, source: [1], destination: 6) == .placeGroup(work.id, 1))
        // Work among its own lists: stays.
        #expect(SidebarMove.resolve(rows, source: [1], destination: 3) == nil)
    }

    @Test func aListGoesIntoTheGroupAboveTheDropPoint() {
        let household = lists[3].id
        // Household between Checkout and Platform: into Work at 1.
        #expect(SidebarMove.resolve(rows, source: [5], destination: 3) == .placeLists([household], work.id, 1))
        // Household to the top: out of every group.
        #expect(SidebarMove.resolve(rows, source: [5], destination: 0) == .placeLists([household], nil, 0))
        // Loose right below Private's title.
        #expect(SidebarMove.resolve(rows, source: [0], destination: 5) == .placeLists([inbox2.id], home.id, 0))
    }
}
