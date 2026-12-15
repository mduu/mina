import Foundation
import MinaCore
import Testing

@testable import DesignSystem

struct MarkdownStylerTests {
    func styles(_ text: String) -> [(String, MarkdownStyler.Style)] {
        let ns = text as NSString
        return MarkdownStyler.spans(in: text).map { (ns.substring(with: $0.range), $0.style) }
    }

    func has(_ text: String, _ part: String, _ style: MarkdownStyler.Style) -> Bool {
        styles(text).contains { $0.0 == part && $0.1 == style }
    }

    @Test func headingsQuotesAndInline() {
        let text = "# Title\n> quoted\nSome **bold**, _italic_ and `code` with [a link](https://x.y).\n"
        #expect(has(text, "# Title", .heading(1)))
        #expect(has(text, "# ", .marker))
        #expect(has(text, "> quoted", .quote))
        #expect(has(text, "**bold**", .bold))
        #expect(has(text, "_italic_", .italic))
        #expect(has(text, "`code`", .code))
        #expect(has(text, "[a link](https://x.y)", .link))
    }

    @Test func linksInAQuoteKeepTheirTarget() {
        let text = "> Prepared something\n> [https://wiki.example.com/x/1](https://wiki.example.com/x/1)\n"
        let link = "[https://wiki.example.com/x/1](https://wiki.example.com/x/1)"
        #expect(has(text, link, .link))
        #expect(MarkdownStyler.url(ofLink: link)?.absoluteString == "https://wiki.example.com/x/1")
    }

    @Test func linkTargets() {
        #expect(MarkdownStyler.url(ofLink: "[a link](https://x.y)")?.absoluteString == "https://x.y")
        #expect(MarkdownStyler.url(ofLink: "<https://x.y/a>")?.absoluteString == "https://x.y/a")
        #expect(MarkdownStyler.url(ofLink: "https://x.y/a?b=1")?.absoluteString == "https://x.y/a?b=1")
        #expect(MarkdownStyler.url(ofLink: "[mail](mailto:a@x.y)")?.scheme == "mailto")
        #expect(MarkdownStyler.url(ofLink: "[run](file:///Applications/Calculator.app)") == nil)
        #expect(MarkdownStyler.url(ofLink: "[here](notes.md)") == nil)
    }

    @Test func boldIsNotAlsoItalic() {
        let text = "Ship the **release build** with the _new_ editor."
        #expect(has(text, "**release build**", .bold))
        #expect(!styles(text).contains { $0.0.contains("release") && $0.1 == .italic })
        #expect(has(text, "_new_", .italic))
    }

    @Test func codeSpansAndFencesStayLiteral() {
        let text = "`**not bold**`\n```\n# not a heading\n```\n"
        #expect(!styles(text).contains { $0.1 == .bold })
        #expect(has(text, "# not a heading", .codeBlock))
        #expect(!styles(text).contains { $0.1 == .heading(1) })
    }

    @Test func checkboxes() {
        let text = "- [ ] open\n- [x] done step\n"
        #expect(has(text, "[ ]", .checkbox(checked: false)))
        #expect(has(text, "[x]", .checkbox(checked: true)))
        #expect(has(text, "done step", .done))
        let range = MarkdownStyler.spans(in: text).first { $0.style == .checkbox(checked: false) }?.range
        #expect(range.map { MarkdownStyler.togglingCheckbox(in: text, at: $0) } == "- [x] open\n- [x] done step\n")
    }

    @Test func listContinuation() {
        #expect(MarkdownStyler.continuation(of: "- item") == "- ")
        #expect(MarkdownStyler.continuation(of: "  * nested") == "  * ")
        #expect(MarkdownStyler.continuation(of: "3. step") == "4. ")
        #expect(MarkdownStyler.continuation(of: "- [x] done") == "- [ ] ")
        #expect(MarkdownStyler.continuation(of: "- ") == nil)
        #expect(MarkdownStyler.continuation(of: "plain") == nil)
        #expect(MarkdownStyler.isEmptyItem("- [ ]"))
        #expect(MarkdownStyler.isEmptyItem("2."))
        #expect(!MarkdownStyler.isEmptyItem("- x"))
    }
}

struct InheritedBoolPickerTests {
    @Test func inheritLabelNamesTheOrigin() {
        #expect(
            InheritedBoolPicker.inheritLabel(InheritedValue(value: false, origin: .settings))
                == "Inherit (Off — from Settings)")
        #expect(
            InheritedBoolPicker.inheritLabel(InheritedValue(value: true, origin: .group))
                == "Inherit (On — from the group)")
    }
}
