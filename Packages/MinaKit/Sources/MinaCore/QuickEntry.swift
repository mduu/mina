import Foundation

/// Reads a quickly typed task (`specs/ux_design.md` §2.1): a date in plain words becomes the due date, `!` flags it,
/// `#word` adds a tag, `@word` picks the list. Example: `Call the bank tomorrow 9:00 #admin @home !` → due tomorrow at
/// 9:00, tag `admin`, in the list starting with "home", flagged.
public struct QuickEntry: Equatable, Sendable {
    public var title: String
    public var due: DateValue?
    public var flagged: Bool
    public var tags: [String]
    /// The word after `@`: the start of a list's title (see `resolved(in:)`); `title` still holds `@word`.
    public var list: String?

    public init(
        title: String, due: DateValue? = nil, flagged: Bool = false, tags: [String] = [], list: String? = nil
    ) {
        self.title = title
        self.due = due
        self.flagged = flagged
        self.tags = tags
        self.list = list
    }

    /// The title and list once the lists are known: a matching `@word` leaves the title, one that matches no list stays
    /// in it (a mention, a handle), so nothing typed is lost.
    public func resolved(in choices: [(ref: ListRef, title: String)]) -> (title: String, list: ListRef?) {
        guard let word = list else { return (title, nil) }
        guard let ref = list(in: choices) else { return (title, nil) }
        let words = title.split(separator: " ", omittingEmptySubsequences: true).filter { $0 != "@\(word)" }
        let rest = words.joined(separator: " ")
        return (rest.isEmpty ? title : rest, ref)
    }

    /// The list `@word` names: the first whose title, without spaces, starts with the word (case ignored).
    public func list(in choices: [(ref: ListRef, title: String)]) -> ListRef? {
        guard let list, !list.isEmpty else { return nil }
        let key = list.lowercased()
        return choices.first { $0.title.replacingOccurrences(of: " ", with: "").lowercased().hasPrefix(key) }?.ref
    }

    /// Parses `text`, relative dates counted from `now`.
    public static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> QuickEntry {
        var words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var flagged = false
        var tags: [String] = []
        var list: String?
        words.removeAll { word in
            if word.hasPrefix("@"), word.count > 1 {
                list = String(word.dropFirst())
                return false
            }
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
            let start = match.date, let range = Range(match.range, in: title)
        {
            let phrase = String(title[range])
            // "by Friday", "bis Freitag" come as a span from now; the deadline is its end.
            let detected = Self.namesDeadline(phrase) ? start.addingTimeInterval(match.duration) : start
            // The detector counts relative dates from the real clock; move them to `now` by whole days, so the time
            // it picks (noon for "tomorrow", or the one typed) stays and late evenings don't slip to another day.
            let days =
                calendar.dateComponents(
                    [.day], from: calendar.startOfDay(for: Date()), to: calendar.startOfDay(for: now)
                ).day ?? 0
            let date = calendar.date(byAdding: .day, value: days, to: detected) ?? detected
            let hasTime = Self.mentionsTime(phrase)
            due = hasTime ? .moment(date) : .day(of: date, in: calendar)
            title.removeSubrange(range)
            title = title.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces)
            for dangling in Self.danglingWords where title.lowercased().hasSuffix(dangling) {
                title = String(title.dropLast(dangling.count))
                break
            }
        }
        return QuickEntry(title: title.isEmpty ? text : title, due: due, flagged: flagged, tags: tags, list: list)
    }

    /// Words left before a removed date, in English and German (longest first: " bis zum" before " zum").
    private static let danglingWords = [
        " until", " due", " on", " at", " by", " bis zum", " bis am", " bis", " fällig", " am", " um", " ab", " zum",
    ]

    private static func namesDeadline(_ phrase: String) -> Bool {
        let lower = phrase.lowercased()
        return ["by ", "due by ", "until ", "till ", "bis ", "spätestens "].contains { lower.hasPrefix($0) }
    }

    private static func mentionsTime(_ phrase: String) -> Bool {
        let lower = phrase.lowercased()
        return lower.contains(":") || lower.contains("am") || lower.contains("pm") || lower.contains("noon")
            || lower.contains(" uhr")
    }
}
