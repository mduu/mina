import Foundation
import MinaCore
import MinaStore

/// The briefing's settings of each device (`UserDefaults`, set in the settings).
public enum BriefingSettings {
    /// Whether *Today* shows the briefing (default on).
    public static let shownKey = "briefing.shown"
    /// Whether it names big tasks due this week, to start early (default on).
    public static let startEarlyKey = "briefing.startEarly"
    /// Whether it names what comes up in the next days when today has room (default on).
    public static let upcomingKey = "briefing.upcoming"
    /// Whether the note from Claude is written again when today's meetings change (default on).
    public static let rewriteOnMeetingChangeKey = "briefing.rewriteOnMeetingChange"

    /// `2026-12-15`: the day the band was hidden, so it comes back the next day.
    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

extension DayBriefingBuilder {
    /// Today's briefing, the same on the Mac and the iPhone; `startEarly` and `upcoming` are the settings of the
    /// device (the Mac's Settings › Briefing; on the iPhone both are on).
    public static func today(
        snapshot: Snapshot, events: [CalendarEvent], freeMinutes: Int?, startEarly: Bool = true, upcoming: Bool = true
    ) -> DayBriefing {
        var builder = DayBriefingBuilder(snapshot: snapshot, events: events, freeMinutes: freeMinutes)
        builder.includesStartEarly = startEarly
        builder.includesUpcoming = upcoming
        return builder.build()
    }
}

extension DayBriefingView.Note {
    /// The note a run of the note automation wrote; nil without a run or text.
    public init?(run: AutomationRun?) {
        guard let run else { return nil }
        let text = run.result.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        self.init(text: text, written: run.finished ?? run.started)
    }
}
