#if os(iOS)
    import SwiftUI
    import UIKit

    /// The Markdown editor on iOS: the same styling as on the Mac (`MarkdownStyler`) in a `UITextView`; the text stays
    /// plain Markdown. A tap on `[ ]` ticks a step, a tap on a link opens it, Return continues a list and ends it on an
    /// empty item.
    public struct MarkdownEditor: UIViewRepresentable {
        @Binding var text: String
        var fontSize: CGFloat
        var grows: Bool
        var minHeight: CGFloat?

        /// - Parameter grows: as tall as its text (at least `minHeight`) instead of scrolling inside.
        public init(
            text: Binding<String>, fontSize: CGFloat = UIFont.preferredFont(forTextStyle: .body).pointSize,
            grows: Bool = false, minHeight: CGFloat? = nil
        ) {
            _text = text
            self.fontSize = fontSize
            self.grows = grows
            self.minHeight = minHeight
        }

        public func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
            guard grows, let width = proposal.width, width.isFinite, width > 0 else { return nil }
            let fitted = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
            return CGSize(width: width, height: max(minHeight ?? 0, ceil(fitted.height)))
        }

        public func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

        public func makeUIView(context: Context) -> UITextView {
            let view = UITextView()
            view.delegate = context.coordinator
            view.backgroundColor = .clear
            view.isScrollEnabled = !grows
            view.autocorrectionType = .default
            view.smartQuotesType = .no
            view.smartDashesType = .no
            view.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
            view.text = text
            // Only taps on a checkbox or a link reach this recogniser (its delegate decides); every other tap goes to the text
            // view as usual, so focus and the cursor are not disturbed.
            let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
            tap.delegate = context.coordinator
            tap.cancelsTouchesInView = true
            view.addGestureRecognizer(tap)
            context.coordinator.theme = IOSMarkdownTheme(palette: context.environment.minaPalette, fontSize: fontSize)
            context.coordinator.openURL = context.environment.openURL
            context.coordinator.restyle(view)
            return view
        }

        public func updateUIView(_ view: UITextView, context: Context) {
            context.coordinator.text = $text
            context.coordinator.openURL = context.environment.openURL
            let theme = IOSMarkdownTheme(palette: context.environment.minaPalette, fontSize: fontSize)
            var changed = context.coordinator.theme != theme
            context.coordinator.theme = theme
            if view.text != text {
                let selection = view.selectedRange
                view.text = text
                view.selectedRange = NSRange(location: min(selection.location, (text as NSString).length), length: 0)
                changed = true
            }
            if changed { context.coordinator.restyle(view) }
        }

        public final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
            var text: Binding<String>
            var theme: IOSMarkdownTheme?
            var openURL: OpenURLAction?
            private var checkboxes: [NSRange] = []
            private var links: [(range: NSRange, url: URL)] = []

            init(text: Binding<String>) {
                self.text = text
            }

            public func textViewDidChange(_ view: UITextView) {
                restyle(view)
                if text.wrappedValue != view.text { text.wrappedValue = view.text }
            }

            /// Return on a list line continues the list; on an empty item it ends the list.
            public func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText: String) -> Bool
            {
                guard replacementText == "\n", range.length == 0 else { return true }
                let source = view.text as NSString
                let lineRange = source.lineRange(for: NSRange(location: range.location, length: 0))
                let line = source.substring(
                    with: NSRange(location: lineRange.location, length: range.location - lineRange.location))
                if MarkdownStyler.isEmptyItem(line) {
                    replace(
                        NSRange(location: lineRange.location, length: range.location - lineRange.location), with: "",
                        in: view)
                    return false
                }
                guard let prefix = MarkdownStyler.continuation(of: line) else { return true }
                replace(range, with: "\n" + prefix, in: view)
                return false
            }

            public func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
                guard let view = gesture.view as? UITextView else { return false }
                let point = touch.location(in: view)
                return checkbox(at: point, in: view) != nil || link(at: point, in: view) != nil
            }

            private func index(at point: CGPoint, in view: UITextView) -> Int? {
                guard let position = view.closestPosition(to: point) else { return nil }
                return view.offset(from: view.beginningOfDocument, to: position)
            }

            private func checkbox(at point: CGPoint, in view: UITextView) -> NSRange? {
                guard let index = index(at: point, in: view) else { return nil }
                return checkboxes.first { NSLocationInRange(index, $0) || NSMaxRange($0) == index }
            }

            private func link(at point: CGPoint, in view: UITextView) -> URL? {
                guard let index = index(at: point, in: view) else { return nil }
                return links.first { NSLocationInRange(index, $0.range) }?.url
            }

            @objc func tapped(_ gesture: UITapGestureRecognizer) {
                guard let view = gesture.view as? UITextView else { return }
                if let url = link(at: gesture.location(in: view), in: view) {
                    openURL?(url)
                    return
                }
                guard let range = checkbox(at: gesture.location(in: view), in: view) else { return }
                let toggled = (MarkdownStyler.togglingCheckbox(in: view.text, at: range) as NSString).substring(
                    with: range)
                replace(range, with: toggled, in: view)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }

            private func replace(_ range: NSRange, with string: String, in view: UITextView) {
                guard let start = view.position(from: view.beginningOfDocument, offset: range.location),
                    let end = view.position(from: start, offset: range.length),
                    let textRange = view.textRange(from: start, to: end)
                else { return }
                view.replace(textRange, withText: string)
            }

            /// Restyles the whole text (attributes only; characters and selection stay).
            func restyle(_ view: UITextView) {
                guard let theme else { return }
                let storage = view.textStorage
                let whole = NSRange(location: 0, length: storage.length)
                let base: [NSAttributedString.Key: Any] = [.font: theme.body, .foregroundColor: theme.text]
                storage.beginEditing()
                storage.setAttributes(base, range: whole)
                checkboxes = []
                links = []
                for span in MarkdownStyler.spans(in: storage.string) { style(span, theme: theme, in: storage) }
                storage.endEditing()
                view.typingAttributes = base
                view.tintColor = theme.primary
            }

            private func styleLink(_ range: NSRange, theme: IOSMarkdownTheme, in storage: NSTextStorage) {
                storage.addAttributes(
                    [.foregroundColor: theme.primary, .underlineStyle: NSUnderlineStyle.single.rawValue], range: range)
                if let url = MarkdownStyler.url(ofLink: storage.mutableString.substring(with: range)) {
                    links.append((range, url))
                }
            }

            private func style(_ span: MarkdownStyler.Span, theme: IOSMarkdownTheme, in storage: NSTextStorage) {
                let range = span.range
                switch span.style {
                case .heading(let level): storage.addAttribute(.font, value: theme.heading(level), range: range)
                case .bold: storage.addAttribute(.font, value: theme.body.with(.traitBold), range: range)
                case .italic: storage.addAttribute(.font, value: theme.body.with(.traitItalic), range: range)
                case .code:
                    storage.addAttributes([.font: theme.code, .backgroundColor: theme.codeBackground], range: range)
                case .codeBlock: storage.addAttribute(.font, value: theme.code, range: range)
                case .quote:
                    storage.addAttributes(
                        [.foregroundColor: theme.secondary, .font: theme.body.with(.traitItalic)], range: range)
                case .link: styleLink(range, theme: theme, in: storage)
                case .checkbox:
                    checkboxes.append(range)
                    storage.addAttributes([.foregroundColor: theme.primary, .font: theme.checkbox], range: range)
                case .done:
                    storage.addAttributes(
                        [.foregroundColor: theme.secondary, .strikethroughStyle: NSUnderlineStyle.single.rawValue],
                        range: range)
                case .marker:
                    storage.addAttribute(.foregroundColor, value: theme.secondary.withAlphaComponent(0.7), range: range)
                }
            }
        }
    }

    /// Colours and fonts of the iOS editor, from the theme palette.
    public struct IOSMarkdownTheme: Equatable {
        var text: UIColor
        var secondary: UIColor
        var primary: UIColor
        var codeBackground: UIColor
        var fontSize: CGFloat

        init(palette: ThemePalette, fontSize: CGFloat) {
            text = UIColor(palette.text)
            secondary = UIColor(palette.text2)
            primary = UIColor(palette.primary)
            codeBackground = UIColor(palette.tint).withAlphaComponent(0.6)
            self.fontSize = fontSize
        }

        var body: UIFont { .systemFont(ofSize: fontSize) }
        var code: UIFont { .monospacedSystemFont(ofSize: fontSize - 1, weight: .regular) }
        var checkbox: UIFont { .monospacedSystemFont(ofSize: fontSize, weight: .bold) }

        func heading(_ level: Int) -> UIFont {
            let extra: CGFloat = [8, 5, 3, 1, 0, 0][max(0, min(5, level - 1))]
            return .systemFont(ofSize: fontSize + extra, weight: .bold)
        }
    }

    extension UIFont {
        fileprivate func with(_ trait: UIFontDescriptor.SymbolicTraits) -> UIFont {
            guard let descriptor = fontDescriptor.withSymbolicTraits(fontDescriptor.symbolicTraits.union(trait)) else {
                return self
            }
            return UIFont(descriptor: descriptor, size: pointSize)
        }
    }
#endif
