import Foundation

/// Where a Markdown text gets which style, for the editor that shows Markdown styled while keeping the plain text
/// (`specs/ux_design.md`: notes are Markdown, styled as you type). Pure and line based: fast enough to run on every
/// keystroke for notes of a few thousand lines.
public enum MarkdownStyler {
    public enum Style: Equatable, Sendable {
        case heading(Int)
        case bold
        case italic
        case code
        case codeBlock
        case quote
        case link
        /// `- [ ]` / `- [x]`: the bracket range, clickable.
        case checkbox(checked: Bool)
        /// A done step's text.
        case done
        /// Syntax characters (`#`, `**`, `` ` ``, list markers), shown dimmed.
        case marker
    }

    public struct Span: Equatable, Sendable {
        public var range: NSRange
        public var style: Style

        public init(_ range: NSRange, _ style: Style) {
            self.range = range
            self.style = style
        }
    }

    public static func spans(in text: String) -> [Span] {
        let source = text as NSString
        var spans: [Span] = []
        var inFence = false
        let options: NSString.EnumerationOptions = [.byLines, .substringNotRequired]
        source.enumerateSubstrings(in: NSRange(location: 0, length: source.length), options: options) { _, line, _, _ in
            let content = source.substring(with: line)
            if content.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                inFence.toggle()
                spans.append(Span(line, .marker))
                return
            }
            if inFence {
                spans.append(Span(line, .codeBlock))
                return
            }
            spans += lineSpans(content, at: line.location)
        }
        return spans
    }

    // MARK: Lines

    private static let heading = regex(#"^(#{1,6})\s+.*$"#)
    private static let quote = regex(#"^(>\s?).*$"#)
    private static let checkbox = regex(#"^(\s*[-*+]\s+)(\[( |x|X)\])(\s+(.*))?$"#)
    private static let bullet = regex(#"^(\s*(?:[-*+]|\d+[.)]))\s+"#)
    private static let codeSpan = regex(#"`[^`\n]+`"#)
    private static let boldSpan = regex(#"(\*\*|__)(?=\S)(.+?)(?<=\S)\1"#)
    private static let italicSpan = regex(#"(?<![*_\w])([*_])(?![*_\s])(.+?)(?<![*_\s])\1(?![*_\w])"#)
    private static let linkSpan = regex(#"\[([^\]\n]+)\]\(([^)\s]+)\)|<?https?://[^\s>)]+>?"#)

    private static func lineSpans(_ line: String, at offset: Int) -> [Span] {
        let ns = line as NSString
        let whole = NSRange(location: 0, length: ns.length)
        var spans: [Span] = []
        func add(_ range: NSRange, _ style: Style) {
            guard range.location != NSNotFound, range.length > 0 else { return }
            spans.append(Span(NSRange(location: range.location + offset, length: range.length), style))
        }
        if let match = heading.firstMatch(in: line, range: whole) {
            let level = match.range(at: 1).length
            add(whole, .heading(level))
            add(NSRange(location: 0, length: match.range(at: 1).length + 1), .marker)
        } else if let match = quote.firstMatch(in: line, range: whole) {
            add(whole, .quote)
            add(match.range(at: 1), .marker)
        } else if let match = checkbox.firstMatch(in: line, range: whole) {
            let checked = ns.substring(with: match.range(at: 3)) != " "
            add(match.range(at: 1), .marker)
            add(match.range(at: 2), .checkbox(checked: checked))
            if checked, match.range(at: 5).location != NSNotFound { add(match.range(at: 5), .done) }
        } else if let match = bullet.firstMatch(in: line, range: whole) {
            add(match.range(at: 1), .marker)
        }
        var code: [NSRange] = []
        for match in codeSpan.matches(in: line, range: whole) {
            code.append(match.range)
            add(match.range, .code)
            add(NSRange(location: match.range.location, length: 1), .marker)
            add(NSRange(location: NSMaxRange(match.range) - 1, length: 1), .marker)
        }
        func outsideCode(_ range: NSRange) -> Bool { !code.contains { NSIntersectionRange($0, range).length > 0 } }
        for match in boldSpan.matches(in: line, range: whole) where outsideCode(match.range) {
            let marker = match.range(at: 1).length
            add(match.range, .bold)
            add(NSRange(location: match.range.location, length: marker), .marker)
            add(NSRange(location: NSMaxRange(match.range) - marker, length: marker), .marker)
        }
        for match in italicSpan.matches(in: line, range: whole) where outsideCode(match.range) {
            add(match.range, .italic)
            add(NSRange(location: match.range.location, length: 1), .marker)
            add(NSRange(location: NSMaxRange(match.range) - 1, length: 1), .marker)
        }
        for match in linkSpan.matches(in: line, range: whole) where outsideCode(match.range) {
            add(match.range, .link)
        }
        return spans
    }

    /// Where a link span (as returned in a `.link` span) points: the target of `[text](url)`, or a bare URL without
    /// its angle brackets. Only web and mail links, so a click never starts something else.
    public static func url(ofLink link: String) -> URL? {
        var target = link
        if link.hasPrefix("["), let open = link.range(of: "](", options: .backwards), link.hasSuffix(")") {
            target = String(link[open.upperBound..<link.index(before: link.endIndex)])
        } else if link.hasPrefix("<"), link.hasSuffix(">") {
            target = String(link.dropFirst().dropLast())
        }
        guard let url = URL(string: target), let scheme = url.scheme?.lowercased(),
            ["http", "https", "mailto"].contains(scheme)
        else { return nil }
        return url
    }

    /// The text with the checkbox at `range` (as returned in a `.checkbox` span) toggled.
    public static func togglingCheckbox(in text: String, at range: NSRange) -> String {
        let source = text as NSString
        guard NSMaxRange(range) <= source.length else { return text }
        let current = source.substring(with: range)
        let next = current == "[ ]" ? "[x]" : "[ ]"
        return source.replacingCharacters(in: range, with: next)
    }

    /// What Enter inserts on a list line: the next item's prefix, or `nil` to end the list (an empty item) or for a
    /// plain line. `- [x] done` continues with `- [ ] `; `3. step` with `4. `.
    public static func continuation(of line: String) -> String? {
        let ns = line as NSString
        let whole = NSRange(location: 0, length: ns.length)
        if let match = checkbox.firstMatch(in: line, range: whole) {
            return match.range(at: 5).location == NSNotFound || ns.substring(with: match.range(at: 5)).isEmpty
                ? nil : ns.substring(with: match.range(at: 1)) + "[ ] "
        }
        guard let match = bullet.firstMatch(in: line, range: whole) else { return nil }
        let prefix = ns.substring(with: match.range(at: 1))
        guard NSMaxRange(match.range) < ns.length,
            !ns.substring(from: NSMaxRange(match.range)).trimmingCharacters(in: .whitespaces).isEmpty
        else { return nil }
        let indent = String(prefix.prefix { $0 == " " || $0 == "\t" })
        let marker = prefix.dropFirst(indent.count)
        if let number = Int(marker.dropLast()), let last = marker.last {
            return indent + "\(number + 1)\(last) "
        }
        return prefix + " "
    }

    /// Whether `line` is a list item with nothing after its marker (Enter there ends the list).
    public static func isEmptyItem(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return ["-", "*", "+", "- [ ]", "- [x]", "* [ ]"].contains(trimmed)
            || trimmed.range(of: #"^\d+[.)]$"#, options: .regularExpression) != nil
    }

    private static func regex(_ pattern: String) -> NSRegularExpression {
        if let expression = try? NSRegularExpression(pattern: pattern) { return expression }
        assertionFailure("Invalid Markdown pattern: \(pattern)")  // the tests cover every pattern
        return NSRegularExpression()
    }
}
