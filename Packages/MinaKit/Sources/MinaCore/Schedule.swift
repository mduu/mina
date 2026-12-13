import Foundation

/// When an automation runs: one or more cron expressions (`specs/file_formats.md` §8); it runs at every time any of
/// them names. Several are needed for some plain schedules, e.g. every 30 minutes from 8:00 to 18:00 inclusive.
public struct Schedule: Hashable, Sendable {
    public var crons: [CronExpression]

    public init(crons: [CronExpression]) {
        self.crons = crons
    }

    /// A schedule made with the builder: on `spec.days` at `spec.times`.
    public init(spec: ScheduleSpec) {
        crons = spec.crons
    }

    /// The earlier form: on `days` (1 Monday … 7 Sunday; empty: every day) `at` a time, or `everyMinutes` from `from`
    /// until `until`. Kept for files written before cron.
    public init(
        days: [Int] = [], at: (hour: Int, minute: Int)? = nil, everyMinutes: Int? = nil,
        from: (hour: Int, minute: Int) = (8, 0), until: (hour: Int, minute: Int) = (18, 0)
    ) {
        let times: [Int]
        if let everyMinutes, everyMinutes > 0 {
            let start = from.hour * 60 + from.minute
            let end = until.hour * 60 + until.minute
            times = start <= end ? Array(stride(from: start, through: end, by: everyMinutes)) : [start]
        } else {
            let time = at ?? (8, 0)
            times = [time.hour * 60 + time.minute]
        }
        self.init(spec: ScheduleSpec(days: Set(days), times: times))
    }

    /// The builder's view of the schedule, nil when the crons say more than days and times (days of the month,
    /// months, different days per time).
    public var spec: ScheduleSpec? { ScheduleSpec(crons: crons) }

    /// The first run strictly after `date`.
    public func next(after date: Date, calendar: Calendar = .current) -> Date? {
        crons.compactMap { $0.next(after: date, calendar: calendar) }.min()
    }

    /// The latest run at or before `date` (to catch up a run missed while the Mac slept).
    public func previous(before date: Date, calendar: Calendar = .current) -> Date? {
        crons.compactMap { $0.previous(before: date, calendar: calendar) }.max()
    }

    /// The next `count` runs after `date`.
    public func upcoming(after date: Date, count: Int, calendar: Calendar = .current) -> [Date] {
        var runs: [Date] = []
        var last = date
        while runs.count < count, let next = next(after: last, calendar: calendar) {
            runs.append(next)
            last = next
        }
        return runs
    }

    /// A short description: "Weekdays at 08:00", "Tue, Thu, every 2 h, 08:00–14:00", or the crons.
    public var summary: String {
        spec?.summary
            ?? String(
                localized: "Custom: \(crons.map(\.description).joined(separator: " · "))",
                comment: "Schedule given as cron expressions")
    }

    public static func clock(_ time: (hour: Int, minute: Int)) -> String {
        String(format: "%02d:%02d", time.hour, time.minute)
    }

    public static func clock(minutes: Int) -> String { clock((minutes / 60, minutes % 60)) }
}

/// A schedule as the builder edits it: on these weekdays, at these times of day.
public struct ScheduleSpec: Hashable, Sendable {
    /// Weekdays 1 (Monday) … 7 (Sunday); empty means every day.
    public var days: Set<Int>
    /// Minutes of the day, sorted, unique.
    public var times: [Int]

    public init(days: Set<Int> = [], times: [Int]) {
        self.days = days.count == 7 ? [] : days
        self.times = Array(Set(times.filter { (0..<1440).contains($0) })).sorted()
    }

    /// Times at one interval: from `start` every `step` minutes until `end` (minutes of the day).
    public struct Repetition: Hashable, Sendable {
        public var start: Int
        public var step: Int
        public var end: Int

        public init(start: Int, step: Int, end: Int) {
            self.start = start
            self.step = step
            self.end = end
        }
    }

    /// The repetition the times form, if they are at least three at one interval.
    public var repetition: Repetition? {
        guard times.count >= 3, let first = times.first, let last = times.last else { return nil }
        let step = times[1] - first
        guard step > 0, zip(times, times.dropFirst()).allSatisfy({ $1 - $0 == step }) else { return nil }
        return Repetition(start: first, step: step, end: last)
    }

    public var summary: String {
        let dayText = Self.dayText(days)
        if let repetition {
            let step =
                repetition.step % 60 == 0
                ? String(localized: "\(repetition.step / 60) h", comment: "Hours of a repeating schedule")
                : String(localized: "\(repetition.step) min", comment: "Minutes of a repeating schedule")
            let start = Schedule.clock(minutes: repetition.start)
            let end = Schedule.clock(minutes: repetition.end)
            return String(
                localized: "\(dayText), every \(step), \(start)–\(end)",
                comment: "Schedule summary: days, interval, time range")
        }
        let clocks = times.map(Schedule.clock(minutes:))
        let shown =
            clocks.count > 4
            ? String(
                localized: "\(clocks.prefix(4).joined(separator: ", ")) and \(clocks.count - 4) more",
                comment: "Schedule times: the first four, then how many more")
            : Self.joined(clocks)
        return String(localized: "\(dayText) at \(shown)", comment: "Schedule summary: days at times of day")
    }

    static func dayText(_ days: Set<Int>) -> String {
        switch days.sorted() {
        case []: String(localized: "Every day")
        case [1, 2, 3, 4, 5]: String(localized: "Weekdays", comment: "Monday to Friday")
        case [6, 7]: String(localized: "Weekends")
        case let list: list.map { Self.shortDays[max(0, min(6, $0 - 1))] }.joined(separator: ", ")
        }
    }

    static var shortDays: [String] {
        [
            String(localized: "Mon", comment: "Short weekday"), String(localized: "Tue", comment: "Short weekday"),
            String(localized: "Wed", comment: "Short weekday"), String(localized: "Thu", comment: "Short weekday"),
            String(localized: "Fri", comment: "Short weekday"), String(localized: "Sat", comment: "Short weekday"),
            String(localized: "Sun", comment: "Short weekday"),
        ]
    }

    private static func joined(_ items: [String]) -> String {
        guard items.count > 1, let last = items.last else { return items.first ?? "" }
        return String(
            localized: "\(items.dropLast().joined(separator: ", ")) and \(last)",
            comment: "The last two items of a list")
    }

    // MARK: Cron

    /// Crons for the spec: one per group of minutes that share the same hours, ranges written compactly.
    public var crons: [CronExpression] {
        let weekdays = days.isEmpty ? "*" : Self.compact(days.map { $0 % 7 }.sorted())
        var hoursByMinute: [Int: [Int]] = [:]
        for time in times { hoursByMinute[time % 60, default: []].append(time / 60) }
        var minutesByHours: [[Int]: [Int]] = [:]
        for (minute, hours) in hoursByMinute { minutesByHours[hours.sorted(), default: []].append(minute) }
        return minutesByHours.sorted {
            ($0.key.first ?? 0, $0.value.min() ?? 0) < ($1.key.first ?? 0, $1.value.min() ?? 0)
        }
        .compactMap { hours, minutes in
            try? CronExpression("\(Self.compact(minutes.sorted())) \(Self.compact(hours)) * * \(weekdays)")
        }
    }

    /// The spec for crons that only name minutes, hours and the same weekdays (or every day).
    public init?(crons: [CronExpression]) {
        guard let first = crons.first,
            crons.allSatisfy({ $0.dayOfMonthIsAny && $0.months.count == 12 && $0.weekdays == first.weekdays })
        else { return nil }
        let days = first.weekdayIsAny ? Set<Int>() : Set(first.weekdays.map { $0 == 1 ? 7 : $0 - 1 })
        let times = crons.flatMap { cron in cron.hours.flatMap { hour in cron.minutes.map { hour * 60 + $0 } } }
        self.init(days: days, times: times)
    }

    /// `1-5`, `0,6`, `8-14/2`, `0-45/15`: a sorted list written as compactly as cron allows.
    static func compact(_ values: [Int]) -> String {
        guard values.count > 2, let first = values.first, let last = values.last else {
            return values.map(String.init).joined(separator: ",")
        }
        let step = values[1] - first
        if step > 0, zip(values, values.dropFirst()).allSatisfy({ $1 - $0 == step }) {
            return step == 1 ? "\(first)-\(last)" : "\(first)-\(last)/\(step)"
        }
        return values.map(String.init).joined(separator: ",")
    }
}
