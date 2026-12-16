import Foundation
import Testing

@testable import DesignSystem

struct InlineMarkdownTests {
    @Test func aStepShowsItsFormattingNotItsMarks() {
        let text = AttributedString(inlineMarkdown: "Ask **Anna** about `deploy`")
        #expect(String(text.characters) == "Ask Anna about deploy")
        let bold = text.runs.first { $0.inlinePresentationIntent == .stronglyEmphasized }
        #expect(bold.map { String(text[$0.range].characters) } == "Anna")
    }

    @Test func percentSignsAndBracketsStayAsWritten() {
        #expect(String(AttributedString(inlineMarkdown: "Raise to 50% [draft]").characters) == "Raise to 50% [draft]")
    }
}
