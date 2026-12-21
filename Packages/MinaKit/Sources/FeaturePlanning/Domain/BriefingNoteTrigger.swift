import Foundation
import MinaCore

/// When the note from Claude is written again because today's meetings changed (`specs/ux_design.md` §2.1).
public enum BriefingNoteTrigger {
    /// How long Mina waits after a calendar change, so that several changes in a row give one run.
    public static let delay: Duration = .seconds(60)

    /// What the note depends on: today's meetings that are not over at `now`, with their time, title and whether
    /// they were declined. A meeting that ends between two reads is no change.
    static func signature(of events: [CalendarEvent], now: Date, calendar: Calendar) -> [String] {
        events
            .filter { calendar.isDate($0.start, inSameDayAs: now) && $0.end > now }
            .map { "\($0.id)|\(Int($0.end.timeIntervalSince1970))|\($0.isDeclined)|\($0.title)" }
            .sorted()
    }

    /// Whether today's meetings changed from `previous` to `current` in a way the note may have to tell.
    public static func meetingsChanged(
        from previous: [CalendarEvent], to current: [CalendarEvent], now: Date, calendar: Calendar = .current
    ) -> Bool {
        signature(of: previous, now: now, calendar: calendar) != signature(of: current, now: now, calendar: calendar)
    }

    /// Whether to write the note again: the setting is on, its automation is on, and Claude wrote today's note
    /// already (before that, the morning run reads the calendar as it is).
    public static func shouldRewrite(
        enabled: Bool, automationEnabled: Bool, noteWritten: Date?, now: Date, calendar: Calendar = .current
    ) -> Bool {
        guard enabled, automationEnabled, let noteWritten else { return false }
        return calendar.isDate(noteWritten, inSameDayAs: now)
    }
}
