import Foundation
import MinaCore

/// How the builder edits a schedule: at set times, repeating within hours, or a cron expression it cannot show.
public enum TriggerKind: String, CaseIterable, Hashable, Sendable {
    case times
    case repeating
    case custom

    public var label: String {
        switch self {
        case .times: String(localized: "At set times")
        case .repeating: String(localized: "Repeating within hours")
        case .custom: String(localized: "Custom (cron)")
        }
    }
}

/// Pure text and edit helpers for the automation views.
public enum AutomationFormat {
    /// Short weekday names, Monday first (weekday 1 … 7 in `Schedule.days`).
    public static let weekdayShortNames = [
        String(localized: "Mon", comment: "Short weekday name"),
        String(localized: "Tue", comment: "Short weekday name"),
        String(localized: "Wed", comment: "Short weekday name"),
        String(localized: "Thu", comment: "Short weekday name"),
        String(localized: "Fri", comment: "Short weekday name"),
        String(localized: "Sat", comment: "Short weekday name"),
        String(localized: "Sun", comment: "Short weekday name"),
    ]

    /// Full weekday names, Monday first.
    public static let weekdayNames = [
        String(localized: "Monday"), String(localized: "Tuesday"), String(localized: "Wednesday"),
        String(localized: "Thursday"), String(localized: "Friday"), String(localized: "Saturday"),
        String(localized: "Sunday"),
    ]

    /// "45 s", "3 min", "1 h 5 min": the time from `start` to `end`.
    public static func duration(from start: Date, to end: Date) -> String {
        let seconds = max(0, Int(end.timeIntervalSince(start)))
        if seconds < 60 { return String(localized: "\(seconds) s", comment: "Duration in seconds") }
        let minutes = seconds / 60
        if minutes < 60 { return String(localized: "\(minutes) min", comment: "Duration in minutes") }
        let rest = minutes % 60
        return rest == 0
            ? String(localized: "\(minutes / 60) h", comment: "Duration in hours")
            : String(localized: "\(minutes / 60) h \(rest) min", comment: "Duration in hours and minutes")
    }

    /// The duration of a run; a run that has not finished counts up to `now`.
    public static func duration(of run: AutomationRun, now: Date = Date()) -> String {
        duration(from: run.started, to: run.finished ?? now)
    }

    /// "Next run in 25 min", "Next run in 3 h 10 min", or a weekday and time a day or more ahead.
    public static func nextRun(_ next: Date?, now: Date = Date(), enabled: Bool = true) -> String {
        guard enabled else { return String(localized: "Off", comment: "Automation is switched off") }
        guard let next else { return String(localized: "No next run") }
        let seconds = next.timeIntervalSince(now)
        if seconds < 60 { return String(localized: "Next run in less than a minute") }
        if seconds < 86_400 { return String(localized: "Next run in \(duration(from: now, to: next))") }
        let date = next.formatted(.dateTime.weekday(.abbreviated).day().month().hour().minute())
        return String(localized: "Next run \(date)", comment: "Followed by a weekday, date and time")
    }

    /// Whether the schedule runs on `day` (1 = Monday); empty days mean every day.
    public static func runs(on day: Int, days: Set<Int>) -> Bool {
        days.isEmpty || days.contains(day)
    }

    /// The days after switching `day` on or off. All seven become `[]` (every day); the last day cannot be switched off.
    public static func toggling(_ day: Int, in days: Set<Int>) -> Set<Int> {
        var set = days.isEmpty ? Set(1...7) : days
        if set.contains(day) { set.remove(day) } else { set.insert(day) }
        if set.isEmpty { return days }
        return set.count == 7 ? [] : set
    }

    /// The kind the builder shows for a schedule.
    public static func kind(of schedule: Schedule) -> TriggerKind {
        guard let spec = schedule.spec else { return .custom }
        return spec.repetition == nil ? .times : .repeating
    }

    /// The spec switched to another kind, keeping the days and, as far as they fit, the times.
    public static func switching(_ spec: ScheduleSpec, to kind: TriggerKind) -> ScheduleSpec {
        let first = spec.times.first ?? 8 * 60
        switch kind {
        case .times, .custom:
            return ScheduleSpec(days: spec.days, times: spec.repetition == nil ? spec.times : [first])
        case .repeating:
            if spec.repetition != nil { return spec }
            let end = spec.times.count > 1 ? (spec.times.last ?? first) : first + 8 * 60
            return ScheduleSpec(days: spec.days, times: repeating(start: first, step: 60, end: end))
        }
    }

    /// The times of a repeating schedule: from `start` every `step` minutes until `end` (inclusive), within the day.
    public static func repeating(start: Int, step: Int, end: Int) -> [Int] {
        guard step > 0, start <= end else { return [start] }
        return Array(stride(from: start, through: min(end, 1439), by: step))
    }

    /// A time added after the last one: an hour later, or 08:00 for the first.
    public static func nextTime(after times: [Int]) -> Int {
        guard let last = times.last else { return 8 * 60 }
        return min(last + 60, 23 * 60 + 59)
    }

    /// Crons from text, one expression per line (or separated by `;`), or the first error.
    public static func crons(from text: String) -> Result<[CronExpression], CronExpression.ParseError> {
        let lines = text.split(whereSeparator: { $0 == "\n" || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !lines.isEmpty else { return .failure(.fieldCount(0)) }
        do {
            return .success(try lines.map(CronExpression.init))
        } catch let error as CronExpression.ParseError {
            return .failure(error)
        } catch {
            return .failure(.fieldCount(0))
        }
    }

    /// "15 min", "1 h", "1 h 30 min".
    public static func intervalText(_ minutes: Int) -> String {
        if minutes % 60 == 0 { return String(localized: "\(minutes / 60) h", comment: "Duration in hours") }
        return minutes > 60
            ? String(localized: "\(minutes / 60) h \(minutes % 60) min", comment: "Duration in hours and minutes")
            : String(localized: "\(minutes) min", comment: "Duration in minutes")
    }

    /// Runs newest first.
    public static func newestFirst(_ runs: [AutomationRun]) -> [AutomationRun] {
        runs.sorted { $0.started > $1.started }
    }

    /// The result as rendered Markdown (inline, keeping line breaks); plain text if it does not parse.
    public static func markdown(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }

    /// A time of day as a date today, for a time picker.
    static func date(for time: (hour: Int, minute: Int), calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: Date()) ?? Date()
    }

    /// The time of day of a date from a time picker.
    static func time(of date: Date, calendar: Calendar = .current) -> (hour: Int, minute: Int) {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0, parts.minute ?? 0)
    }
}
