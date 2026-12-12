import Foundation

/// Reads a quickly typed task (`specs/ux_design.md` §2.1): a date in plain words becomes the due date, `!` flags it,
/// `#word` adds a tag. Example: `Call the bank tomorrow 9:00 #admin !` → due tomorrow at 9:00, tag `admin`, flagged.
public struct QuickEntry: Equatable, Sendable {
    public var title: String
    public var due: DateValue?
    public var flagged: Bool
    public var tags: [String]

    public init(title: String, due: DateValue? = nil, flagged: Bool = false, tags: [String] = []) {
        self.title = title
        self.due = due
        self.flagged = flagged
        self.tags = tags
    }

    /// Parses `text`, relative dates counted from `now`.
    public static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> QuickEntry {
        var words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var flagged = false
        var tags: [String] = []
        words.removeAll { word in
            if word == "!" {
                flagged = true
                return true
            }
            if word.hasPrefix("#"), word.count > 1 {
                tags.append(String(word.dropFirst()))
                return true
            }
            return false
        }
        var title = words.joined(separator: " ")
        var due: DateValue?
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
            let match = detector.matches(in: title, range: NSRange(title.startIndex..., in: title)).last,
            let detected = match.date, let range = Range(match.range, in: title)
        {
            // The detector counts relative dates from the real clock; move them to `now` by whole days, so the time
            // it picks (noon for "tomorrow", or the one typed) stays and late evenings don't slip to another day.
            let days =
                calendar.dateComponents(
                    [.day], from: calendar.startOfDay(for: Date()), to: calendar.startOfDay(for: now)
                ).day ?? 0
            let date = calendar.date(byAdding: .day, value: days, to: detected) ?? detected
            let phrase = String(title[range])
            let hasTime = Self.mentionsTime(phrase)
            due = hasTime ? .moment(date) : .day(of: date, in: calendar)
            title.removeSubrange(range)
            title = title.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces)
            for dangling in [" on", " at", " by", " until", " due"] where title.lowercased().hasSuffix(dangling) {
                title = String(title.dropLast(dangling.count))
            }
        }
        return QuickEntry(title: title.isEmpty ? text : title, due: due, flagged: flagged, tags: tags)
    }

    private static func mentionsTime(_ phrase: String) -> Bool {
        let lower = phrase.lowercased()
        return lower.contains(":") || lower.contains("am") || lower.contains("pm") || lower.contains("noon")
            || lower.contains(" uhr")
    }
}
