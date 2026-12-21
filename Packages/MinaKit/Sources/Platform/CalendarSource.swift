import CoreGraphics
import EventKit
import Foundation
import MinaCore
import OSLog
import Synchronization

/// Whether Mina may read the calendar.
public enum CalendarAccess: Sendable {
    case notDetermined
    case denied
    case granted
}

/// Read-only access to the calendars of this device (`specs/architecture.md` §15).
public protocol CalendarSource: Sendable {
    func authorizationStatus() async -> CalendarAccess
    func requestAccess() async -> CalendarAccess
    func calendars() async -> [CalendarInfo]
    /// Occurrences overlapping `from..<to` in the given calendars; an empty set gives no events.
    func events(from: Date, to: Date, calendarIDs: Set<String>) async -> [CalendarEvent]
    /// Yields whenever the calendar database changed (no polling); reconcile by reading again.
    func changes() -> AsyncStream<Void>
    /// Asks the accounts (Exchange, Google, CalDAV …) to fetch changes from their servers; what arrives comes as a
    /// change (`changes()`).
    func refreshSources() async
}

/// The calendar through EventKit, with one long-lived `EKEventStore`.
public actor EventKitCalendarSource: CalendarSource {
    private let store = EKEventStore()
    private let logger = Logger(subsystem: "com.marcduerst.mina", category: "calendar")

    public init() {}

    public func authorizationStatus() -> CalendarAccess {
        Self.access(for: EKEventStore.authorizationStatus(for: .event))
    }

    public func requestAccess() async -> CalendarAccess {
        do {
            return try await store.requestFullAccessToEvents() ? .granted : .denied
        } catch {
            logger.error("Calendar access request failed: \(error.localizedDescription, privacy: .public)")
            return authorizationStatus()
        }
    }

    public func calendars() -> [CalendarInfo] {
        guard authorizationStatus() == .granted else { return [] }
        return store.calendars(for: .event).filter { $0.type != .birthday }.map(Self.info)
    }

    public func events(from: Date, to: Date, calendarIDs: Set<String>) -> [CalendarEvent] {
        guard authorizationStatus() == .granted, from < to, !calendarIDs.isEmpty else { return [] }
        let calendars = store.calendars(for: .event).filter { calendarIDs.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: calendars)
        return store.events(matching: predicate).compactMap(Self.event)
    }

    public func refreshSources() {
        guard authorizationStatus() == .granted else { return }
        store.refreshSourcesIfNecessary()
    }

    public nonisolated func changes() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let task = Task {
                for await _ in NotificationCenter.default.notifications(named: .EKEventStoreChanged) {
                    continuation.yield()
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func access(for status: EKAuthorizationStatus) -> CalendarAccess {
        switch status {
        case .notDetermined: .notDetermined
        case .fullAccess: .granted
        default: .denied
        }
    }

    private static func info(_ calendar: EKCalendar) -> CalendarInfo {
        CalendarInfo(
            id: calendar.calendarIdentifier, title: calendar.title, source: calendar.source?.title ?? "",
            colorHex: CalendarColor.hex(calendar.cgColor), isSubscribed: calendar.type == .subscription)
    }

    private static func event(_ event: EKEvent) -> CalendarEvent? {
        guard event.status != .canceled, let calendar = event.calendar else { return nil }
        let externalID = event.calendarItemExternalIdentifier ?? event.eventIdentifier ?? ""
        guard !externalID.isEmpty else { return nil }
        let attendees = (event.attendees ?? []).map { (isCurrentUser: $0.isCurrentUser, status: $0.participantStatus) }
        return CalendarEvent(
            externalID: externalID, title: event.title ?? "", start: event.startDate, end: event.endDate,
            isAllDay: event.isAllDay, calendarID: calendar.calendarIdentifier,
            isDeclined: isDeclined(attendees: attendees), location: event.location, url: event.url,
            notes: event.hasNotes ? event.notes : nil, attendees: Self.attendees(of: event))
    }

    /// The organizer, then the other attendees (rooms and resources left out), as the calendar lists them.
    private static func attendees(of event: EKEvent) -> [MeetingAttendee] {
        let organizer = event.organizer.map { attendee($0, isOrganizer: true) }
        let others = (event.attendees ?? [])
            .filter { $0.participantType != .room && $0.participantType != .resource }
            .filter { participant in !(event.organizer.map { $0.url == participant.url } ?? false) }
            .map { attendee($0, isOrganizer: false) }
        return (organizer.map { [$0] } ?? []) + others
    }

    private static func attendee(_ participant: EKParticipant, isOrganizer: Bool) -> MeetingAttendee {
        let email =
            participant.url.scheme == "mailto"
            ? participant.url.absoluteString.replacingOccurrences(of: "mailto:", with: "") : nil
        return MeetingAttendee(
            name: participant.name ?? email ?? "Unknown", email: email,
            response: response(participant.participantStatus),
            isOrganizer: isOrganizer, isMe: participant.isCurrentUser)
    }

    static func response(_ status: EKParticipantStatus) -> MeetingAttendee.Response {
        switch status {
        case .accepted, .completed, .delegated: .accepted
        case .declined: .declined
        case .tentative: .tentative
        default: .pending
        }
    }

    /// The current user is among the attendees and declined.
    static func isDeclined(attendees: [(isCurrentUser: Bool, status: EKParticipantStatus)]) -> Bool {
        attendees.first { $0.isCurrentUser }?.status == .declined
    }
}

/// Converts calendar colours to `#RRGGBB` in sRGB.
public enum CalendarColor {
    public static let fallback = "#808080"

    public static func hex(_ color: CGColor?) -> String {
        guard
            let color, let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
            let converted = color.converted(to: sRGB, intent: .defaultIntent, options: nil),
            let components = converted.components, components.count >= 3
        else { return fallback }
        return hex(red: components[0], green: components[1], blue: components[2])
    }

    /// Components in 0…1, clamped and rounded.
    public static func hex(red: CGFloat, green: CGFloat, blue: CGFloat) -> String {
        func byte(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }
}

/// An in-memory calendar for tests, previews and the demo mode.
public final class FakeCalendarSource: CalendarSource {
    private struct State {
        var access: CalendarAccess
        var accessOnRequest: CalendarAccess
        var calendars: [CalendarInfo]
        var events: [CalendarEvent]
        var continuations: [UUID: AsyncStream<Void>.Continuation] = [:]
        var refreshes = 0
    }

    private let state: Mutex<State>

    public init(
        calendars: [CalendarInfo] = [], events: [CalendarEvent] = [], access: CalendarAccess = .granted,
        accessOnRequest: CalendarAccess = .granted
    ) {
        state = Mutex(State(access: access, accessOnRequest: accessOnRequest, calendars: calendars, events: events))
    }

    public func authorizationStatus() async -> CalendarAccess { state.withLock { $0.access } }

    public func requestAccess() async -> CalendarAccess {
        state.withLock { state in
            if state.access == .notDetermined { state.access = state.accessOnRequest }
            return state.access
        }
    }

    public func calendars() async -> [CalendarInfo] {
        state.withLock { $0.access == .granted ? $0.calendars : [] }
    }

    public func events(from: Date, to: Date, calendarIDs: Set<String>) async -> [CalendarEvent] {
        state.withLock { state in
            guard state.access == .granted else { return [] }
            return state.events.filter { calendarIDs.contains($0.calendarID) && $0.start < to && $0.end > from }
                .sorted { $0.start < $1.start }
        }
    }

    public func changes() -> AsyncStream<Void> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        state.withLock { $0.continuations[id] = continuation }
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { _ = $0.continuations.removeValue(forKey: id) }
        }
        return stream
    }

    public func refreshSources() async { state.withLock { $0.refreshes += 1 } }

    /// How often `refreshSources()` was called.
    public var refreshCount: Int { state.withLock { $0.refreshes } }

    /// Replaces the contents and tells the observers.
    public func update(calendars: [CalendarInfo]? = nil, events: [CalendarEvent]? = nil) {
        let continuations = state.withLock { state in
            if let calendars { state.calendars = calendars }
            if let events { state.events = events }
            return Array(state.continuations.values)
        }
        continuations.forEach { $0.yield() }
    }
}

extension FakeCalendarSource {
    /// A demo day of meetings (`--demo-calendar`, screenshots and checks without calendar access).
    static let demoInvitation = """
        Let's walk through the retry design before the release.

        Agenda:
        - Retry policy
        - Open questions
        ________________________________________________________________________________
        Microsoft Teams meeting
        Join: https://teams.microsoft.com/l/meetup-join/demo
        """

    public static func demo(now: Date = Date()) -> FakeCalendarSource {
        let calendar = Calendar.current
        func at(_ hour: Int, _ minute: Int = 0, dayOffset: Int = 0) -> Date {
            let day = calendar.date(byAdding: .day, value: dayOffset, to: now) ?? now
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? now
        }
        let work = CalendarInfo(id: "demo-work", title: "Work", source: "Exchange", colorHex: "#E07A4F")
        let home = CalendarInfo(id: "demo-home", title: "Home", source: "iCloud", colorHex: "#4F8BE0")
        let events = [
            CalendarEvent(
                externalID: "standup", title: "Team stand-up", start: at(9, 15), end: at(9, 30), calendarID: work.id),
            CalendarEvent(externalID: "weekly", title: "Weekly sync", start: at(10), end: at(11), calendarID: work.id),
            CalendarEvent(
                externalID: "weekly", title: "Weekly sync", start: at(10, dayOffset: 7), end: at(11, dayOffset: 7),
                calendarID: work.id),
            CalendarEvent(
                externalID: "review", title: "Architecture review", start: at(14), end: at(15, 30), calendarID: work.id,
                location: "Room Nord", notes: Self.demoInvitation,
                attendees: [
                    MeetingAttendee(name: "Alex Example", response: .accepted, isOrganizer: true),
                    MeetingAttendee(name: "Sam Sample", response: .tentative),
                    MeetingAttendee(name: "Me", response: .accepted, isMe: true),
                    MeetingAttendee(name: "Robin Placeholder", response: .declined),
                ]),
            CalendarEvent(externalID: "dentist", title: "Dentist", start: at(17, 30), end: at(18), calendarID: home.id),
        ]
        // The rest of the week, so the week calendar has something to show.
        let monday = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        let week = [
            DemoSlot(day: 0, hour: 13, minutes: 30, title: "1:1 with Alex", calendar: work, online: true),
            DemoSlot(day: 1, hour: 15, minutes: 60, title: "Refund incident review", calendar: work, online: true),
            DemoSlot(day: 2, hour: 11, minutes: 90, title: "Sprint planning", calendar: work),
            DemoSlot(day: 3, hour: 16, minutes: 60, title: "Demo day", calendar: work),
            DemoSlot(day: 4, hour: 12, minutes: 60, title: "Team lunch", calendar: work),
            DemoSlot(day: 5, hour: 10, minutes: 120, title: "Climbing", calendar: home),
        ]
        let others = week.compactMap { slot -> CalendarEvent? in
            guard let date = calendar.date(byAdding: .day, value: slot.day, to: monday),
                !calendar.isDate(date, inSameDayAs: now),
                let start = calendar.date(bySettingHour: slot.hour, minute: 0, second: 0, of: date)
            else { return nil }
            return CalendarEvent(
                externalID: "week-\(slot.day)", title: slot.title, start: start,
                end: start.addingTimeInterval(Double(slot.minutes) * 60), calendarID: slot.calendar.id,
                url: slot.online ? URL(string: "https://teams.microsoft.com/l/meetup-join/demo") : nil)
        }
        return FakeCalendarSource(
            calendars: [work, home], events: events + others, access: .granted, accessOnRequest: .granted)
    }

    /// A meeting of the demo week: the day after Monday, the start hour, its length.
    private struct DemoSlot {
        let day: Int
        let hour: Int
        let minutes: Int
        let title: String
        let calendar: CalendarInfo
        var online = false
    }
}
