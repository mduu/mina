#if os(macOS)
    import AppKit
    import SwiftUI

    /// A Markdown editor that shows the text styled while it stays plain Markdown: headings, bold, italic, code, quotes
    /// and links get their look, syntax characters are dimmed, `- [ ]` steps tick with a click, Enter continues a list,
    /// ⌘B and ⌘I wrap the selection. Colours come from the theme.
    public struct MarkdownEditor: NSViewRepresentable {
        @Binding var text: String
        var fontSize: CGFloat
        var minHeight: CGFloat?
        var grows: Bool

        /// - Parameter grows: as tall as its text (at least `minHeight`) instead of scrolling inside, for a form that
        ///   scrolls as a whole.
        public init(
            text: Binding<String>, fontSize: CGFloat = NSFont.systemFontSize + 1, grows: Bool = false,
            minHeight: CGFloat? = nil
        ) {
            _text = text
            self.fontSize = fontSize
            self.grows = grows
            self.minHeight = minHeight
        }

        public func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
            guard grows, let width = proposal.width, width.isFinite, width > 0,
                let textView = nsView.documentView as? NSTextView, let layoutManager = textView.layoutManager,
                let container = textView.textContainer
            else { return nil }
            let inset = textView.textContainerInset
            container.containerSize = NSSize(width: max(width - inset.width * 2, 1), height: .greatestFiniteMagnitude)
            layoutManager.ensureLayout(for: container)
            let used = layoutManager.usedRect(for: container).height + inset.height * 2 + fontSize
            // Measuring sets the container to the proposed width; a layout pass may propose a narrower one than it
            // finally places, and the container would keep wrapping at that width until the frame changes again.
            if textView.frame.width > 0 {
                container.containerSize = NSSize(
                    width: max(textView.frame.width - inset.width * 2, 1), height: .greatestFiniteMagnitude)
            }
            return CGSize(width: width, height: max(minHeight ?? 0, ceil(used)))
        }

        public func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

        public func makeNSView(context: Context) -> NSScrollView {
            let textView = MarkdownTextView(frame: .zero)
            textView.delegate = context.coordinator
            textView.isRichText = false
            textView.allowsUndo = true
            textView.drawsBackground = false
            textView.isAutomaticQuoteSubstitutionEnabled = false
            textView.isAutomaticDashSubstitutionEnabled = false
            textView.isAutomaticTextReplacementEnabled = false
            textView.textContainerInset = NSSize(width: 2, height: 6)
            textView.isVerticallyResizable = true
            textView.isHorizontallyResizable = false
            textView.autoresizingMask = [.width]
            textView.textContainer?.widthTracksTextView = true
            textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
            textView.setAccessibilityLabel(String(localized: "Markdown"))
            let scrollView = EditorScrollView()
            scrollView.passesScrollOn = grows
            scrollView.drawsBackground = false
            scrollView.hasVerticalScroller = !grows
            scrollView.autohidesScrollers = true
            scrollView.documentView = textView
            textView.string = text
            apply(context.environment.minaPalette, to: textView)
            return scrollView
        }

        public func updateNSView(_ scrollView: NSScrollView, context: Context) {
            guard let textView = scrollView.documentView as? MarkdownTextView else { return }
            context.coordinator.text = $text
            if textView.string != text {
                let selection = textView.selectedRange()
                textView.string = text
                let length = (text as NSString).length
                textView.setSelectedRange(NSRange(location: min(selection.location, length), length: 0))
            }
            apply(context.environment.minaPalette, to: textView)
        }

        private func apply(_ palette: ThemePalette, to textView: MarkdownTextView) {
            let theme = MarkdownTheme(palette: palette, fontSize: fontSize)
            if textView.theme != theme {
                textView.theme = theme
                textView.insertionPointColor = theme.primary
            }
            textView.restyle()
        }

        public final class Coordinator: NSObject, NSTextViewDelegate {
            var text: Binding<String>

            init(text: Binding<String>) {
                self.text = text
            }

            public func textDidChange(_ notification: Notification) {
                guard let textView = notification.object as? MarkdownTextView else { return }
                textView.restyle()
                if text.wrappedValue != textView.string { text.wrappedValue = textView.string }
            }
        }
    }

    /// The editor's scroll view: when the editor grows with its text it has nothing to scroll, and hands the scroll
    /// wheel on to the form around it, which would otherwise stop scrolling over the notes.
    final class EditorScrollView: NSScrollView {
        var passesScrollOn = false

        override func scrollWheel(with event: NSEvent) {
            if passesScrollOn, let next = nextResponder {
                next.scrollWheel(with: event)
            } else {
                super.scrollWheel(with: event)
            }
        }
    }

    /// The colours and fonts the editor draws with, taken from the theme palette.
    struct MarkdownTheme: Equatable {
        var text: NSColor
        var secondary: NSColor
        var primary: NSColor
        var codeBackground: NSColor
        var fontSize: CGFloat

        init(palette: ThemePalette, fontSize: CGFloat) {
            text = NSColor(palette.text)
            secondary = NSColor(palette.text2)
            primary = NSColor(palette.primary)
            codeBackground = NSColor(palette.tint).withAlphaComponent(0.6)
            self.fontSize = fontSize
        }

        var body: NSFont { .systemFont(ofSize: fontSize) }

        func heading(_ level: Int) -> NSFont {
            let extra: CGFloat = [8, 5, 3, 1, 0, 0][max(0, min(5, level - 1))]
            return .systemFont(ofSize: fontSize + extra, weight: .bold)
        }

        var code: NSFont { .monospacedSystemFont(ofSize: fontSize - 1, weight: .regular) }
    }

    #Preview {
        @Previewable @State var text = """
            # Release checklist
            Ship **0.2** with the _new_ editor. See `scripts/release.sh` and [the roadmap](https://github.com/mduu/mina).

            - [x] Build and notarize
            - [ ] Put the DMG on iCloud Drive
            1. Bump the version
            2. Push

            > Agents propose, the user decides.
            """
        MarkdownEditor(text: $text).frame(width: 460, height: 320).padding()
    }
#endif
