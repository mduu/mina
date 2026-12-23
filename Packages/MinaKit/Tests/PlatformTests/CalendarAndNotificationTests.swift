import CoreGraphics
import EventKit
import Foundation
import MinaCore
import Testing
import UserNotifications

@testable import Platform

struct CalendarColorTests {
    @Test func convertsComponentsToHex() {
        #expect(CalendarColor.hex(red: 1, green: 0.5, blue: 0) == "#FF8000")
        #expect(CalendarColor.hex(red: -1, green: 2, blue: 0.2) == "#00FF33")
    }

    @Test func convertsColorsToSRGBHex() {
        #expect(CalendarColor.hex(CGColor(srgbRed: 0, green: 0.4784, blue: 1, alpha: 1)) == "#007AFF")
        #expect(CalendarColor.hex(CGColor(gray: 1, alpha: 1)) == "#FFFFFF")
        #expect(CalendarColor.hex(nil) == CalendarColor.fallback)
    }
}

struct EventKitMappingTests {
    @Test func declinedOnlyWhenTheCurrentUserDeclined() {
        #expect(!EventKitCalendarSource.isDeclined(attendees: []))
        #expect(!EventKitCalendarSource.isDeclined(attendees: [(isCurrentUser: false, status: .declined)]))
        #expect(
            EventKitCalendarSource.isDeclined(attendees: [
                (isCurrentUser: false, status: .accepted), (isCurrentUser: true, status: .declined),
            ]))
        #expect(!EventKitCalendarSource.isDeclined(attendees: [(isCurrentUser: true, status: .tentative)]))
    }

    @Test func mapsAuthorization() {
        #expect(EventKitCalendarSource.access(for: .fullAccess) == .granted)
        #expect(EventKitCalendarSource.access(for: .notDetermined) == .notDetermined)
        #expect(EventKitCalendarSource.access(for: .writeOnly) == .denied)
        #expect(EventKitCalendarSource.access(for: .denied) == .denied)
    }
}

struct FakeCalendarSourceTests {
    let work = CalendarInfo(id: "work", title: "Work", source: "iCloud", colorHex: "#FF0000")
    let base = Date(timeIntervalSince1970: 1_800_000_000)

    func event(_ id: String, calendar: String, start: TimeInterval, minutes: TimeInterval = 30) -> CalendarEvent {
        CalendarEvent(
            externalID: id, title: id, start: base.addingTimeInterval(start),
            end: base.addingTimeInterval(start + minutes * 60), calendarID: calendar)
    }

    @Test func filtersByRangeAndCalendar() async {
        let source = FakeCalendarSource(
            calendars: [work],
            events: [
                event("b", calendar: "work", start: 3_600), event("a", calendar: "work", start: 0),
                event("other", calendar: "home", start: 0), event("late", calendar: "work", start: 86_400),
            ])
        let events = await source.events(from: base, to: base.addingTimeInterval(7_200), calendarIDs: ["work"])
        #expect(events.map(\.externalID) == ["a", "b"])
        #expect(await source.calendars() == [work])
    }

    @Test func accessGatesData() async {
        let source = FakeCalendarSource(calendars: [work], access: .notDetermined, accessOnRequest: .denied)
        #expect(await source.calendars().isEmpty)
        #expect(await source.requestAccess() == .denied)
        #expect(await source.authorizationStatus() == .denied)
    }

    @Test func updateNotifiesObservers() async {
        let source = FakeCalendarSource()
        var iterator = source.changes().makeAsyncIterator()
        source.update(calendars: [work])
        #expect(await iterator.next() != nil)
        #expect(await source.calendars() == [work])
    }
}

struct NotificationChangesTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich") ?? .gmt
        return calendar
    }()
    let taskID = ItemID("01234567")
    let fireDate = Date(timeIntervalSince1970: 1_800_000_000)

    func planned(_ id: String, title: String = "Pay rent", at date: Date? = nil) -> PlannedNotification {
        PlannedNotification(
            id: id, kind: .reminder, fireDate: date ?? fireDate, title: title, body: "Reminder", taskID: taskID)
    }

    func pending(_ notifications: [PlannedNotification]) -> [String: NotificationFingerprint] {
        Dictionary(
            uniqueKeysWithValues: notifications.map {
                ($0.id, UserNotificationScheduler.fingerprint(of: $0, calendar: calendar))
            })
    }

    @Test func addsEverythingWhenNothingIsPending() {
        let changes = UserNotificationScheduler.changes(
            pending: [:], planned: [planned("reminder-a-0"), planned("due-a")], calendar: calendar)
        #expect(changes.remove.isEmpty)
        #expect(changes.add.map(\.id) == ["reminder-a-0", "due-a"])
    }

    @Test func isIdempotent() {
        let plan = [planned("reminder-a-0"), planned("start-a")]
        let changes = UserNotificationScheduler.changes(pending: pending(plan), planned: plan, calendar: calendar)
        #expect(changes == NotificationChanges(remove: [], add: []))
    }

    @Test func removesStaleAndKeepsForeignRequests() {
        var current = pending([planned("reminder-a-0"), planned("meeting-x@1")])
        current["session-finished-1"] = NotificationFingerprint(
            dateComponents: DateComponents(), title: "Done", body: "", taskID: nil)
        let changes = UserNotificationScheduler.changes(
            pending: current, planned: [planned("reminder-a-0")], calendar: calendar)
        #expect(changes.remove == ["meeting-x@1"])
        #expect(changes.add.isEmpty)
    }

    @Test func updatesChangedOnes() {
        let current = pending([planned("reminder-a-0"), planned("due-a")])
        let plan = [
            planned("reminder-a-0", title: "Pay the rent"), planned("due-a", at: fireDate.addingTimeInterval(60)),
        ]
        let changes = UserNotificationScheduler.changes(pending: current, planned: plan, calendar: calendar)
        #expect(changes.remove.isEmpty)
        #expect(changes.add.map(\.id) == ["reminder-a-0", "due-a"])
    }

    @Test func skipsDuplicateIdentifiers() {
        let changes = UserNotificationScheduler.changes(
            pending: [:], planned: [planned("start-a"), planned("start-a", title: "Other")], calendar: calendar)
        #expect(changes.add.map(\.title) == ["Pay rent"])
    }

    @Test func mapsActions() {
        #expect(UserNotificationScheduler.action(for: "done") == .done)
        #expect(UserNotificationScheduler.action(for: "snooze") == .snooze)
        #expect(UserNotificationScheduler.action(for: UNNotificationDefaultActionIdentifier) == .open)
        #expect(UserNotificationScheduler.action(for: UNNotificationDismissActionIdentifier) == nil)
    }
}

struct FakeNotificationSchedulerTests {
    @Test func recordsCalls() async {
        let scheduler = FakeNotificationScheduler(authorized: false)
        let notification = PlannedNotification(
            id: "start-a", kind: .start, fireDate: Date(), title: "T", body: "B", taskID: nil)
        #expect(await !scheduler.requestAuthorization())
        await scheduler.replaceAll(with: [notification])
        #expect(scheduler.calls.scheduled == [notification])
        await scheduler.removeAll()
        #expect(scheduler.calls.scheduled.isEmpty)
        #expect(scheduler.calls.replaced.count == 1)
        #expect(scheduler.calls.removeAllCount == 1)
        #expect(scheduler.calls.authorizationRequests == 1)
    }
}

/// Regression: the iPhone app crashed when a notification action launched it in the background, because the system's
/// completion handler was called off the main thread.
@MainActor
struct NotificationResponseRouterTests {
    final class Recorder: @unchecked Sendable {
        var actions: [(NotificationAction, ItemID?)] = []
        var completedOnMain: [Bool] = []
    }

    func receive(
        _ router: NotificationResponseRouter, _ action: NotificationAction?, _ taskID: ItemID?, _ recorder: Recorder
    ) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            // From a background thread, as the system may call the delegate.
            DispatchQueue.global().async {
                router.receive(action, taskID: taskID) {
                    recorder.completedOnMain.append(Thread.isMainThread)
                    continuation.resume()
                }
            }
        }
    }

    @Test func finishesEveryResponseOnTheMainThread() async {
        let router = NotificationResponseRouter()
        let recorder = Recorder()
        router.handler = { action, taskID in recorder.actions.append((action, taskID)) }
        let id = ItemID("7k3m9pqa")
        await receive(router, .done, id, recorder)
        await receive(router, nil, id, recorder)
        #expect(recorder.completedOnMain == [true, true])
        #expect(recorder.actions.map(\.0) == [.done])
        #expect(recorder.actions.map(\.1) == [id])
    }

    @Test func keepsResponsesUntilThereIsAHandler() async {
        let router = NotificationResponseRouter()
        let recorder = Recorder()
        await receive(router, .snooze, nil, recorder)
        #expect(recorder.completedOnMain == [true])
        #expect(recorder.actions.isEmpty)
        router.handler = { action, taskID in recorder.actions.append((action, taskID)) }
        await Task.yield()
        for _ in 0..<10 where recorder.actions.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(recorder.actions.map(\.0) == [.snooze])
        await receive(router, .open, nil, recorder)
        #expect(recorder.actions.map(\.0) == [.snooze, .open])
    }
}

struct NotificationDelegateTests {
    /// The system finds the delegate methods by their Objective-C selectors: a signature that only nearly matches would
    /// never be called.
    @Test func implementsTheSelectorsTheSystemCalls() {
        let didReceive = #selector(
            UNUserNotificationCenterDelegate.userNotificationCenter(_:didReceive:withCompletionHandler:))
        let willPresent = #selector(
            UNUserNotificationCenterDelegate.userNotificationCenter(_:willPresent:withCompletionHandler:))
        #expect(UserNotificationScheduler.instancesRespond(to: didReceive))
        #expect(UserNotificationScheduler.instancesRespond(to: willPresent))
    }
}
