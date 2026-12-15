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
