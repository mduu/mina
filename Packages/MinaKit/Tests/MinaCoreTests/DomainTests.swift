import Foundation
import Testing

@testable import MinaCore

struct DateValueTests {
    @Test func parsesDayAndMoment() throws {
        #expect(DateValue("2026-12-18") == .day(year: 2026, month: 12, day: 18))
        let moment = try #require(DateValue("2026-12-18T14:00:00+01:00"))
        #expect(moment.hasTime)
        #expect(moment.text(in: TimeZone(secondsFromGMT: 3600) ?? .current) == "2026-12-18T14:00:00+01:00")
        #expect(DateValue("tomorrow") == nil)
        #expect(DateValue("2026-13-01") == nil)
    }
}

struct StepTests {
    @Test func findsTopLevelCheckboxesOnly() {
        let steps = Step.parse("Intro\n- [ ] a\n  - [ ] nested\n* [X] b\n- not a step\n")
        #expect(steps.map(\.text) == ["a", "b"])
        #expect(steps.map(\.isDone) == [false, true])
        #expect(steps.map(\.line) == [1, 3])
    }

    @Test func settingChangesOnlyTheMarker() {
        #expect(Step.setting(true, line: 0, in: "- [ ] a [ ] b\nrest") == "- [x] a [ ] b\nrest")
        #expect(Step.setting(true, line: 1, in: "- [ ] a\nnot a step") == "- [ ] a\nnot a step")
    }
}

struct SlugTests {
    @Test func makesFileNames() throws {
        #expect(Slug.make("Clean up feed tracking") == "clean-up-feed-tracking")
        #expect(Slug.make("Grüße & Straße!") == "grusse-strasse")
        #expect(Slug.make("!!!") == "untitled")
        #expect(Slug.make(String(repeating: "word ", count: 30)).count <= 48)
        let id = try #require(ItemID("7k3m9pqa"))
        #expect(Slug.fileName(title: "Clean up", id: id) == "clean-up-7k3m9pqa.md")
    }
}

struct FractionalIndexTests {
    @Test func keysSortBetweenTheirNeighbours() {
        var keys = FractionalIndex.sequence(after: nil, count: 20)
        #expect(keys == keys.sorted())
        var generator = SeededGenerator(seed: 7)
        for _ in 0..<300 {
            let index = Int.random(in: 0...keys.count, using: &generator)
            let lower = index > 0 ? keys[index - 1] : nil
            let upper = index < keys.count ? keys[index] : nil
            let key = FractionalIndex.between(lower, upper)
            if let lower { #expect(lower < key) }
            if let upper { #expect(key < upper) }
            keys.insert(key, at: index)
        }
        #expect(keys == keys.sorted())
        #expect(Set(keys).count == keys.count)
    }
}

struct ContextResolverTests {
    let a = ItemID("aaaaaaaa") ?? .random()
    let b = ItemID("bbbbbbbb") ?? .random()
    let c = ItemID("cccccccc") ?? .random()

    @Test func lowerLevelsAddAndRemove() {
        let effective = ContextResolver.resolve(
            personal: [a], group: ContextChoice(added: [b]), list: ContextChoice(removed: [a]),
            task: ContextChoice(added: [c, b]))
        #expect(effective.map(\.id) == [b, c])
        #expect(effective.map(\.origin) == [.group, .task])
    }

    @Test func hostOfTheLowestLevelWinsAndConflictsAreReported() {
        let contexts = [
            a: ContextItem(id: a, name: "A", host: "h1"), b: ContextItem(id: b, name: "B", host: "h2"),
            c: ContextItem(id: c, name: "C", host: "h3"),
        ]
        let effective = ContextResolver.resolve(personal: [a], group: nil, list: ContextChoice(added: [b]), task: nil)
        #expect(ContextResolver.host(of: effective, contexts: contexts).host == "h2")
        let conflicting = ContextResolver.resolve(
            personal: [], group: nil, list: ContextChoice(added: [b, c]), task: nil)
        #expect(ContextResolver.host(of: conflicting, contexts: contexts).conflict == ["h2", "h3"])
    }
}

struct PickupRulesTests {
    let task = TaskItem(title: "Run me", run: true)

    @Test func onlyMarkedAssignedAllowedUnclaimed() {
        #expect(PickupRules.shouldPickUp(task: task, hostID: "h1", host: "h1", runAllowed: true, claimed: false))
        #expect(!PickupRules.shouldPickUp(task: task, hostID: "h1", host: "h2", runAllowed: true, claimed: false))
        #expect(!PickupRules.shouldPickUp(task: task, hostID: "h1", host: nil, runAllowed: true, claimed: false))
        #expect(!PickupRules.shouldPickUp(task: task, hostID: "h1", host: "h1", runAllowed: false, claimed: false))
        #expect(!PickupRules.shouldPickUp(task: task, hostID: "h1", host: "h1", runAllowed: true, claimed: true))
        var unmarked = task
        unmarked.run = false
        #expect(!PickupRules.shouldPickUp(task: unmarked, hostID: "h1", host: "h1", runAllowed: true, claimed: false))
    }
}

struct RunHostTests {
    private func context(host: String?, allowed: Bool) -> ContextItem {
        var item = ContextItem(id: .random(), name: "C")
        item.host = host
        item.run.allowed = allowed
        return item
    }

    @Test func noHostWithoutAContextNamingOne() {
        let item = context(host: nil, allowed: true)
        let effective = [ContextResolver.Effective(id: item.id, origin: .list)]
        #expect(ContextResolver.runHost(of: effective, contexts: [item.id: item]) == nil)
    }

    @Test func allowedOnlyWhenAContextOfThatHostAllowsRunning() throws {
        let naming = context(host: "mac", allowed: false)
        let effective = [ContextResolver.Effective(id: naming.id, origin: .list)]
        let blocked = try #require(ContextResolver.runHost(of: effective, contexts: [naming.id: naming]))
        #expect(blocked.host == "mac" && !blocked.allowed)

        let allowing = context(host: "mac", allowed: true)
        let both = effective + [ContextResolver.Effective(id: allowing.id, origin: .task)]
        let run = try #require(
            ContextResolver.runHost(of: both, contexts: [naming.id: naming, allowing.id: allowing]))
        #expect(run.host == "mac" && run.allowed)
    }

    @Test func addingUndoesARemovalAndRemovingRecordsOne() {
        let id = ItemID.random()
        let removed = ContextChoice().removing(id)
        #expect(removed.removed == [id])
        #expect(removed.adding(id).isEmpty)
        #expect(ContextChoice().adding(id).added == [id])
        #expect(ContextChoice().adding(id).removing(id).isEmpty)
    }
}

struct TaskDragTests {
    @Test func roundTripsTaskIDsAndIgnoresOtherPayloads() {
        let id = ItemID.random()
        #expect(TaskDrag.taskIDs([TaskDrag.payload(id), "list:\(id.rawValue)", "task:not an id"]) == [id])
    }
}

struct MeetingDetailsTests {
    func event(location: String? = nil, url: URL? = nil, notes: String? = nil) -> CalendarEvent {
        CalendarEvent(
            externalID: "x", title: "Sync", start: Date(), end: Date(), calendarID: "c", location: location, url: url,
            notes: notes)
    }

    @Test func findsTheTeamsLinkInTheInvitation() {
        let notes =
            "Agenda\n_____________________\nMicrosoft Teams meeting\nJoin: https://teams.microsoft.com/l/meetup-join/abc"
        let meeting = event(location: "Room 3", url: URL(string: "https://example.com/event"), notes: notes)
        #expect(meeting.joinURL?.host() == "teams.microsoft.com")
        #expect(meeting.onlineMeetingURL != nil)
        #expect(meeting.invitationText == "Agenda")
    }

    @Test func fallsBackToTheEventURLAndDropsAnEmptyInvitation() {
        let meeting = event(url: URL(string: "https://example.com/event"), notes: "  \n______________\nJoin")
        #expect(meeting.joinURL?.host() == "example.com")
        #expect(meeting.onlineMeetingURL == nil)  // a plain event link is no online meeting
        #expect(meeting.invitationText == nil)
        #expect(event(location: "https://us02web.zoom.us/j/123").joinURL?.host() == "us02web.zoom.us")
    }
}

struct PullRequestLinkTests {
    @Test func findsTheFirstPullRequestLink() throws {
        let link = try #require(
            PullRequestLink.first(in: [
                nil, "See https://example.com first", "Fix: https://github.com/acme/billing/pull/333/files?x=1 please",
            ]))
        #expect(link.url.absoluteString == "https://github.com/acme/billing/pull/333")
        #expect(link.repository == "acme/billing" && link.number == 333)
        let issue = PullRequestLink.first(in: ["https://github.com/acme/billing/issues/3"])
        #expect(issue == nil)
    }
}

struct BriefingNoteTests {
    @Test func onlyTheUnchangedOldTemplateIsRecognised() {
        let old = BriefingNote.legacyPrompt
        #expect(BriefingNote.isLegacyTemplate(old + "\n"))
        #expect(BriefingNote.isLegacyTemplate("Daily briefing\n\n" + old))
        #expect(!BriefingNote.isLegacyTemplate(old + "\nAlso name the open pull requests."))
        #expect(!BriefingNote.isLegacyTemplate("Daily briefing\nMine\n\n" + old))
        #expect(!BriefingNote.isLegacyTemplate(BriefingNote.prompt))
    }
}
