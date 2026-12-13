import Foundation

/// A calendar on this device (`specs/projectidea.md` §5.9). Which ones are *mine* is a setting of the device.
public struct CalendarInfo: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var source: String
    /// The calendar's colour as `#RRGGBB`.
    public var colorHex: String
    /// A subscribed (ICS) calendar, read-only.
    public var isSubscribed: Bool

    public init(id: String, title: String, source: String, colorHex: String, isSubscribed: Bool = false) {
        self.id = id
        self.title = title
        self.source = source
        self.colorHex = colorHex
        self.isSubscribed = isSubscribed
    }
}

/// One occurrence of a meeting, read from the calendar. Read-only in V1.
public struct CalendarEvent: Identifiable, Hashable, Sendable {
    /// The event's external identifier (stable across devices for most accounts); occurrences share it.
    public var externalID: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var calendarID: String
    /// The user declined it (where the calendar says so).
    public var isDeclined: Bool
    public var location: String?
    public var url: URL?
    /// The invitation's text (for Teams meetings it ends with the join block).
    public var notes: String?
    /// Who is invited, the organizer first.
    public var attendees: [MeetingAttendee]

    /// Unique per occurrence: the external identifier plus the start.
    public var id: String { "\(externalID)@\(Int(start.timeIntervalSince1970))" }

    public init(
        externalID: String, title: String, start: Date, end: Date, isAllDay: Bool = false, calendarID: String,
        isDeclined: Bool = false, location: String? = nil, url: URL? = nil, notes: String? = nil,
        attendees: [MeetingAttendee] = []
    ) {
        self.externalID = externalID
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.calendarID = calendarID
        self.isDeclined = isDeclined
        self.location = location
        self.url = url
        self.notes = notes
        self.attendees = attendees
    }

    /// Whether it takes my time: not declined, not all-day.
    public var isBusy: Bool { !isDeclined && !isAllDay }
}

/// Someone invited to a meeting, with their answer.
public struct MeetingAttendee: Hashable, Sendable {
    public enum Response: Sendable {
        case accepted, declined, tentative, pending
    }

    public var name: String
    public var email: String?
    public var response: Response
    public var isOrganizer: Bool
    public var isMe: Bool

    public init(
        name: String, email: String? = nil, response: Response = .pending, isOrganizer: Bool = false, isMe: Bool = false
    ) {
        self.name = name
        self.email = email
        self.response = response
        self.isOrganizer = isOrganizer
        self.isMe = isMe
    }
}

extension CalendarEvent {
    /// Hosts of online meeting services, for the *Join* link.
    static let meetingHosts = [
        "teams.microsoft.com", "teams.live.com", "zoom.us", "meet.google.com", "webex.com", "whereby.com",
    ]

    /// The link to join the meeting online: the first link to a meeting service in the URL, the location or the
    /// invitation (Teams puts it there), else the event's URL.
    public var joinURL: URL? {
        onlineMeetingURL ?? url
    }

    /// The link to a meeting service (Teams, Zoom, Meet …) in the URL, the location or the invitation, if any: the
    /// meeting takes place online.
    public var onlineMeetingURL: URL? {
        let texts = [url?.absoluteString, location, notes].compactMap { $0 }
        return texts.flatMap(Self.links).first { link in
            guard let host = link.host()?.lowercased() else { return false }
            return Self.meetingHosts.contains { host == $0 || host.hasSuffix("." + $0) }
        }
    }

    /// The invitation without the join block that Teams and others append after a line of underscores, trimmed;
    /// nil when nothing is left.
    public var invitationText: String? {
        guard let notes else { return nil }
        var lines: [Substring] = []
        for line in notes.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("________") { break }
            lines.append(line)
        }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Made once: a calendar view asks for every meeting it shows. Matching is thread-safe.
    private nonisolated(unsafe) static let linkDetector = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue)

    private static func links(in text: String) -> [URL] {
        guard let detector = linkDetector else { return [] }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url)
            .filter { $0.scheme == "https" || $0.scheme == "http" }
    }
}

/// The link of a meeting note to its meeting (`specs/file_formats.md` §4.2).
public struct MeetingLink: Hashable, Sendable {
    public var event: String
    /// Start of this occurrence.
    public var at: Date
    public var title: String
    /// The note follows the recurring meeting.
    public var series: Bool

    public init(event: String, at: Date, title: String, series: Bool = false) {
        self.event = event
        self.at = at
        self.title = title
        self.series = series
    }

    /// Whether this link points at the given occurrence (by identifier, else by title and start).
    public func matches(_ occurrence: CalendarEvent) -> Bool {
        if occurrence.externalID == event { return abs(occurrence.start.timeIntervalSince(at)) < 60 }
        return occurrence.title == title && abs(occurrence.start.timeIntervalSince(at)) < 60
    }
}

/// Free time of a day: the working hours minus busy meetings.
public struct DayCapacity: Sendable {
    public var workStart: (hour: Int, minute: Int)
    public var workEnd: (hour: Int, minute: Int)

    public init(workStart: (hour: Int, minute: Int) = (8, 0), workEnd: (hour: Int, minute: Int) = (17, 0)) {
        self.workStart = workStart
        self.workEnd = workEnd
    }

    /// Minutes of working time on `day` not covered by busy events (overlaps counted once). From `now` on if today.
    public func freeMinutes(on day: Date, events: [CalendarEvent], now: Date? = nil, calendar: Calendar = .current)
        -> Int
    {
        guard
            var start = calendar.date(bySettingHour: workStart.hour, minute: workStart.minute, second: 0, of: day),
            let end = calendar.date(bySettingHour: workEnd.hour, minute: workEnd.minute, second: 0, of: day)
        else { return 0 }
        if let now, calendar.isDate(now, inSameDayAs: day), now > start { start = min(now, end) }
        guard end > start else { return 0 }
        let busy = events.filter(\.isBusy).map { (max($0.start, start), min($0.end, end)) }.filter { $0.0 < $0.1 }
            .sorted { $0.0 < $1.0 }
        var covered: TimeInterval = 0
        var cursor = start
        for (eventStart, eventEnd) in busy where eventEnd > cursor {
            covered += eventEnd.timeIntervalSince(max(eventStart, cursor))
            cursor = eventEnd
        }
        return Int((end.timeIntervalSince(start) - covered) / 60)
    }
}
