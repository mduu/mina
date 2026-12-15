import Foundation

/// The briefing's settings of each device (`UserDefaults`, set in the settings).
public enum BriefingSettings {
    /// Whether *Today* shows the briefing (default on).
    public static let shownKey = "briefing.shown"
    /// Whether it names big tasks due this week, to start early (default on).
    public static let startEarlyKey = "briefing.startEarly"
    /// Whether it names what comes up in the next days when today has room (default on).
    public static let upcomingKey = "briefing.upcoming"

    public static func isOn(_ key: String, in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }

    /// `2026-12-15`: the day the band was hidden, so it comes back the next day.
    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
