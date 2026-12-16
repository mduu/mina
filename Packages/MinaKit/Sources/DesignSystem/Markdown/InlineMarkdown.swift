import SwiftUI

extension AttributedString {
    /// A line the user wrote in Markdown (a step, a point of a note) with its inline formatting: bold, italic, code,
    /// links. Plain if it is not valid Markdown.
    public init(inlineMarkdown line: String) {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        self = (try? AttributedString(markdown: line, options: options)) ?? AttributedString(line)
    }
}

extension Text {
    /// A line the user wrote in Markdown, formatted: never as a localization key.
    public init(inlineMarkdown line: String) {
        self.init(AttributedString(inlineMarkdown: line))
    }
}
