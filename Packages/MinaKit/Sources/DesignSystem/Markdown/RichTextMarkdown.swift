#if os(macOS)
    import AppKit

    typealias PlatformFont = NSFont

    /// Formatted text pasted from another app (an e-mail in Outlook, a web page) as Markdown: bold, italic,
    /// strikethrough, links, bulleted and numbered lists (also nested), headings by size. Anything else becomes its
    /// plain text, so nothing is lost.
    enum RichTextMarkdown {
        /// Markdown of `text`, as AppKit or UIKit read it from HTML or RTF.
        static func markdown(from text: NSAttributedString) -> String {
            let source = text.string as NSString
            let body = bodySize(of: text)
            var lines: [String] = []
            var counters: [Int: Int] = [:]
            var location = 0
            while location <= source.length {
                let range = source.lineRange(for: NSRange(location: location, length: 0))
                var content = range
                let lineText = source.substring(with: range)
                let trimmedEnd = lineText.trimmingCharacters(in: .newlines)
                content.length = (trimmedEnd as NSString).length
                lines.append(line(text, range: content, body: body, counters: &counters))
                if range.length == 0 { break }
                location = range.location + range.length
                if location == source.length { break }
            }
            return tidy(lines)
        }

        // MARK: Lines

        private static func line(
            _ text: NSAttributedString, range: NSRange, body: CGFloat, counters: inout [Int: Int]
        ) -> String {
            let style =
                range.length > 0 ? text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) : nil
            let paragraph = style as? NSParagraphStyle
            let plain = (text.string as NSString).substring(with: range)
            let lists = paragraph?.textLists ?? []
            let (found, markerLength) = listMarker(plain, inList: !lists.isEmpty)
            let contentRange = NSRange(location: range.location + markerLength, length: range.length - markerLength)
            let raw = inlineMarkdown(text, range: contentRange)
            // Code keeps its indentation; other text is trimmed.
            let inline =
                isMonospaced(text, at: contentRange)
                ? raw.replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression)
                : raw.trimmingCharacters(in: .whitespaces)
            let level = max(lists.count - 1, 0)
            if let marker = found {
                let ordered = marker.ordered || lists.last.map(isOrdered) == true
                let indent = String(repeating: "   ", count: level)
                if ordered {
                    // A list keeps its own numbers (one that starts at 3 stays so); letters and roman numerals count.
                    counters[level] = marker.number ?? (counters[level] ?? 0) + 1
                    counters = counters.filter { $0.key <= level }
                    return indent + "\(counters[level] ?? 1). " + inline
                }
                counters[level] = nil
                return indent + "- " + inline
            }
            // A further paragraph of a list item (no marker of its own) continues it, indented.
            if !lists.isEmpty {
                return inline.isEmpty ? "" : String(repeating: "   ", count: level + 1) + inline
            }
            counters = [:]
            guard !inline.isEmpty else { return "" }
            if let heading = headingLevel(text, range: contentRange, body: body) {
                return String(repeating: "#", count: heading) + " " + inline.replacingOccurrences(of: "**", with: "")
            }
            return inline
        }

        private static func isMonospaced(_ text: NSAttributedString, at range: NSRange) -> Bool {
            guard range.length > 0,
                let font = text.attribute(.font, at: range.location, effectiveRange: nil) as? PlatformFont
            else { return false }
            return font.isFixedPitch || font.fontDescriptor.symbolicTraits.contains(.monoSpace)
        }

        private struct Marker {
            var ordered: Bool
            var number: Int?
        }

        /// The bullet or number a list item starts with (AppKit writes `\t•\t` and `\t1\t`, Outlook's Word lists `·`
        /// or `1.` and several spaces). Outside a list style a number needs a tab or two spaces after it, as Word writes
        /// them: «15. Dezember» or «z. B.» at the start of a sentence stays text.
        private static func listMarker(_ line: String, inList: Bool) -> (Marker?, Int) {
            let space = "[\\t \u{00A0}]"
            let gap = inList ? "\(space)+" : "(\\t|\(space){2,})"
            let patterns: [(String, Bool)] = [
                ("^\(space)*[•·◦▪▫‣⁃∙\\-]\(space)+", false),
                // «§ 5», «– so» or «* note» starting a sentence: an item only with a tab or two spaces, or in a list.
                ("^\(space)*[–*§]\(gap)", false),
                ("^\(space)*o(\\t|\(space){2,})", false),
                ("^\(space)*(\\d+|[a-zA-Z]|[ivxIVX]+)[.)]\(gap)", true),
                ("^\\t+(\\d+|[a-zA-Z]|[ivxIVX]+)\\t", true),
            ]
            for (pattern, ordered) in patterns {
                guard let match = line.range(of: pattern, options: .regularExpression) else { continue }
                let marker = String(line[match])
                let digits = marker.filter(\.isNumber)
                let number =
                    ordered && marker.allSatisfy({ $0.isNumber || ".)\t \u{00A0}".contains($0) }) ? Int(digits) : nil
                return (Marker(ordered: ordered, number: number), (marker as NSString).length)
            }
            return (nil, 0)
        }

        /// Whether the text carries formatting worth converting: a link, emphasis, strikethrough, a list or a heading.
        /// Plain text (code from an editor, Markdown source) whose app also put RTF on the pasteboard does not, and
        /// neither does text mostly in a monospaced font: both are pasted as they are.
        static func hasFormatting(_ text: NSAttributedString) -> Bool {
            let whole = NSRange(location: 0, length: text.length)
            guard whole.length > 0 else { return false }
            var formatted = false
            var monospaced = 0
            let body = bodySize(of: text)
            text.enumerateAttributes(in: whole) { attributes, range, _ in
                if let font = attributes[.font] as? PlatformFont {
                    if font.isFixedPitch || font.fontDescriptor.symbolicTraits.contains(.monoSpace) {
                        monospaced += range.length
                    }
                    let traits = traits(font)
                    if traits.bold || traits.italic || font.pointSize / max(body, 1) >= 1.15 { formatted = true }
                }
                if link(attributes[.link]) != nil || (attributes[.strikethroughStyle] as? Int ?? 0) != 0 {
                    formatted = true
                }
                if let style = attributes[.paragraphStyle] as? NSParagraphStyle, !style.textLists.isEmpty {
                    formatted = true
                }
            }
            if monospaced * 2 > whole.length { return false }
            return formatted
                || text.string.components(separatedBy: "\n").contains { listMarker($0, inList: false).0 != nil }
        }

        private static func isOrdered(_ list: NSTextList) -> Bool {
            let format = list.markerFormat.rawValue
            return format.contains("decimal") || format.contains("alpha") || format.contains("roman")
        }

        // MARK: Inline

        private static func inlineMarkdown(_ text: NSAttributedString, range: NSRange) -> String {
            guard range.length > 0 else { return "" }
            var result = ""
            text.enumerateAttributes(in: range) { attributes, run, _ in
                var piece = (text.string as NSString).substring(with: run)
                    .replacingOccurrences(of: "\u{00A0}", with: " ")
                    .replacingOccurrences(of: "\u{FFFC}", with: "")
                    .replacingOccurrences(of: "\t", with: " ")
                guard !piece.isEmpty else { return }
                let font = attributes[.font] as? PlatformFont
                let traits = font.map(Self.traits) ?? (bold: false, italic: false)
                let struck = (attributes[.strikethroughStyle] as? Int ?? 0) != 0
                if let link = Self.link(attributes[.link]), !piece.trimmingCharacters(in: .whitespaces).isEmpty {
                    piece = wrap(piece, open: "[", close: "](\(link))")
                }
                if struck { piece = wrap(piece, open: "~~", close: "~~") }
                if traits.italic { piece = wrap(piece, open: "*", close: "*") }
                if traits.bold { piece = wrap(piece, open: "**", close: "**") }
                result += piece
            }
            // Neighbouring runs with the same style: `**a****b**` reads as `**ab**`.
            return result.replacingOccurrences(of: "****", with: "").replacingOccurrences(of: "~~~~", with: "")
        }

        /// Wraps the text inside its spaces: `** bold**` is no Markdown, ` **bold**` is.
        private static func wrap(_ piece: String, open: String, close: String) -> String {
            let leading = piece.prefix { $0 == " " }
            let trailing = piece.reversed().prefix { $0 == " " }
            let core = piece.trimmingCharacters(in: .whitespaces)
            guard !core.isEmpty else { return piece }
            return leading + open + core + close + String(trailing)
        }

        private static func link(_ value: Any?) -> String? {
            let text = (value as? URL)?.absoluteString ?? (value as? String)
            guard let text, !text.isEmpty, !text.hasPrefix("#") else { return nil }
            return text.replacingOccurrences(of: " ", with: "%20").replacingOccurrences(of: ")", with: "%29")
        }

        private static func traits(_ font: PlatformFont) -> (bold: Bool, italic: Bool) {
            let traits = font.fontDescriptor.symbolicTraits
            return (traits.contains(.bold), traits.contains(.italic))
        }

        // MARK: Headings and tidying

        /// The most common font size: the body text.
        private static func bodySize(of text: NSAttributedString) -> CGFloat {
            var sizes: [CGFloat: Int] = [:]
            text.enumerateAttribute(.font, in: NSRange(location: 0, length: text.length)) { value, range, _ in
                if let font = value as? PlatformFont { sizes[font.pointSize.rounded(), default: 0] += range.length }
            }
            return sizes.max { $0.value < $1.value }?.key ?? 12
        }

        private static func headingLevel(_ text: NSAttributedString, range: NSRange, body: CGFloat) -> Int? {
            guard range.length > 0, range.length < 120,
                let font = text.attribute(.font, at: range.location, effectiveRange: nil) as? PlatformFont
            else { return nil }
            let ratio = font.pointSize / max(body, 1)
            if ratio >= 1.6 { return 1 }
            if ratio >= 1.3 { return 2 }
            if ratio >= 1.15, traits(font).bold { return 3 }
            return nil
        }

        /// No blank lines at the ends, at most one between paragraphs, none inside a list.
        private static func tidy(_ lines: [String]) -> String {
            var result: [String] = []
            for (index, line) in lines.enumerated() {
                let item = isItem(line)
                if line.isEmpty {
                    let next = lines[(index + 1)...].first { !$0.isEmpty }
                    if result.last.map(\.isEmpty) ?? true { continue }
                    if let last = result.last, isItem(last), let next, isItem(next) { continue }
                    result.append("")
                } else {
                    if item == false, let last = result.last, isItem(last) { result.append("") }
                    result.append(line.replacingOccurrences(of: #" +$"#, with: "", options: .regularExpression))
                }
            }
            while result.last?.isEmpty == true { result.removeLast() }
            return result.joined(separator: "\n")
        }

        private static func isItem(_ line: String) -> Bool {
            line.range(of: #"^\s*(- |\d+\. )|^ {3,}\S"#, options: .regularExpression) != nil
        }
    }
#endif
