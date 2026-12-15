#if os(macOS)
    import AppKit
    import Testing

    @testable import DesignSystem

    @MainActor
    struct RichTextMarkdownTests {
        func markdown(_ html: String) throws -> String {
            let text = try NSAttributedString(
                data: Data(html.utf8),
                options: [
                    .documentType: NSAttributedString.DocumentType.html,
                    .characterEncoding: String.Encoding.utf8.rawValue,
                ],
                documentAttributes: nil)
            return RichTextMarkdown.markdown(from: text)
        }

        @Test func emphasisAndLinksBecomeMarkdown() throws {
            let result = try markdown(
                #"<p>Hi <b>Alex</b>, see <i>the plan</i> on <a href="https://example.com/plan">the wiki</a>.</p>"#)
            #expect(result == "Hi **Alex**, see *the plan* on [the wiki](https://example.com/plan).")
        }

        @Test func listsKeepTheirBulletsNumbersAndNesting() throws {
            let result = try markdown(
                """
                <p>Next steps:</p>
                <ul><li>Cap the retries</li><li>Add the <b>alert</b><ul><li>on-call</li></ul></li></ul>
                <ol><li>First</li><li>Second</li></ol>
                <p>Thanks</p>
                """)
            #expect(
                result == """
                    Next steps:
                    - Cap the retries
                    - Add the **alert**
                       - on-call
                    1. First
                    2. Second

                    Thanks
                    """)
        }

        @Test func sentencesStartingWithANumberOrAnAbbreviationStayText() throws {
            let result = try markdown("<p>15. Dezember: Release</p><p>z. B. die Tests</p>")
            #expect(result == "15. Dezember: Release\n\nz. B. die Tests")
        }

        @Test func aSectionSignOrADashStartingASentenceStaysText() throws {
            let result = try markdown("<p>§ 5 applies</p><p>– so we agreed</p>")
            #expect(result.split(separator: "\n").filter { !$0.isEmpty } == ["§ 5 applies", "– so we agreed"])
        }

        @Test func aSecondParagraphOfAnItemContinuesIt() throws {
            let result = try markdown("<ol><li><p>First</p><p>more on it</p></li><li><p>Second</p></li></ol>")
            #expect(result == "1. First\n   more on it\n2. Second")
        }

        @Test func aNumberedListKeepsItsNumbers() throws {
            let result = try markdown(#"<ol start="3"><li>Third</li><li>Fourth</li></ol>"#)
            #expect(result == "3. Third\n4. Fourth")
        }

        @Test func codeAndPlainTextAreNotConverted() throws {
            let code = try NSAttributedString(
                data: Data("<pre>  let x = 1\n  - not a list</pre>".utf8),
                options: [
                    .documentType: NSAttributedString.DocumentType.html,
                    .characterEncoding: String.Encoding.utf8.rawValue,
                ], documentAttributes: nil)
            #expect(!RichTextMarkdown.hasFormatting(code))
            #expect(!RichTextMarkdown.hasFormatting(NSAttributedString(string: "Just a sentence.")))
            let mail = try NSAttributedString(
                data: Data("<p>Hi <b>Alex</b></p>".utf8),
                options: [
                    .documentType: NSAttributedString.DocumentType.html,
                    .characterEncoding: String.Encoding.utf8.rawValue,
                ], documentAttributes: nil)
            #expect(RichTextMarkdown.hasFormatting(mail))
        }

        @Test func wordListsFromOutlookBecomeItems() throws {
            let result = try markdown(
                """
                <p class=MsoListParagraph><span style='font-family:Symbol'>·</span>\
                <span>&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;</span>Book the room</p>
                <p class=MsoListParagraph><span>1.</span><span>&nbsp;&nbsp;&nbsp;&nbsp;</span>Send the agenda</p>
                """)
            #expect(result == "- Book the room\n1. Send the agenda")
        }
    }
#endif
