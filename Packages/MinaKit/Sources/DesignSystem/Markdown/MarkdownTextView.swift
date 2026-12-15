#if os(macOS)
    import AppKit

    /// The text view behind `MarkdownEditor`: styling, checkbox and link clicks, list continuation and ⌘B / ⌘I.
    final class MarkdownTextView: NSTextView {
        var theme: MarkdownTheme?
        private var checkboxes: [NSRange] = []

        /// Restyles the whole text (attributes only; the characters, the selection and undo stay as they are).
        func restyle() {
            guard let theme, let storage = textStorage else { return }
            let whole = NSRange(location: 0, length: storage.length)
            let paragraph = NSMutableParagraphStyle()
            paragraph.paragraphSpacing = 2
            let base: [NSAttributedString.Key: Any] = [
                .font: theme.body, .foregroundColor: theme.text, .paragraphStyle: paragraph,
            ]
            storage.beginEditing()
            storage.setAttributes(base, range: whole)
            checkboxes = []
            for span in MarkdownStyler.spans(in: storage.string) {
                style(span, theme: theme, in: storage)
            }
            storage.endEditing()
            typingAttributes = base
            linkTextAttributes = [
                .foregroundColor: theme.primary, .underlineStyle: NSUnderlineStyle.single.rawValue,
                .cursor: NSCursor.pointingHand,
            ]
        }

        private func style(_ span: MarkdownStyler.Span, theme: MarkdownTheme, in storage: NSTextStorage) {
            let range = span.range
            switch span.style {
            case .heading(let level): storage.addAttribute(.font, value: theme.heading(level), range: range)
            case .bold: storage.applyFontTraits(.boldFontMask, range: range)
            case .italic: storage.applyFontTraits(.italicFontMask, range: range)
            case .code:
                storage.addAttributes([.font: theme.code, .backgroundColor: theme.codeBackground], range: range)
            case .codeBlock: storage.addAttributes([.font: theme.code, .foregroundColor: theme.text], range: range)
            case .quote:
                storage.addAttribute(.foregroundColor, value: theme.secondary, range: range)
                storage.applyFontTraits(.italicFontMask, range: range)
            case .link: styleLink(range, theme: theme, in: storage)
            case .checkbox:
                checkboxes.append(range)
                storage.addAttributes(
                    [
                        .foregroundColor: theme.primary,
                        .font: NSFont.monospacedSystemFont(ofSize: theme.fontSize, weight: .bold),
                    ], range: range)
                storage.addAttribute(.cursor, value: NSCursor.pointingHand, range: range)
            case .done:
                storage.addAttributes(
                    [.foregroundColor: theme.secondary, .strikethroughStyle: NSUnderlineStyle.single.rawValue],
                    range: range
                )
            case .marker:
                storage.addAttribute(.foregroundColor, value: theme.secondary.withAlphaComponent(0.7), range: range)
            }
        }

        /// A click on a link opens it in the browser: NSTextView follows `.link`, also while editable.
        private func styleLink(_ range: NSRange, theme: MarkdownTheme, in storage: NSTextStorage) {
            storage.addAttributes(
                [.foregroundColor: theme.primary, .underlineStyle: NSUnderlineStyle.single.rawValue], range: range)
            if let url = MarkdownStyler.url(ofLink: storage.mutableString.substring(with: range)) {
                storage.addAttribute(.link, value: url, range: range)
            }
        }

        // MARK: Checkboxes

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 1, event.modifierFlags.isDisjoint(with: [.shift, .command, .option]),
                let range = checkbox(at: convert(event.locationInWindow, from: nil))
            {
                replace(range, with: MarkdownStyler.togglingCheckbox(in: string, at: range).substring(range))
                return
            }
            super.mouseDown(with: event)
        }

        private func checkbox(at point: NSPoint) -> NSRange? {
            guard let layoutManager, let textContainer else { return nil }
            let local = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
            var fraction: CGFloat = 0
            let glyph = layoutManager.glyphIndex(
                for: local, in: textContainer, fractionOfDistanceThroughGlyph: &fraction)
            let rect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer)
            guard rect.insetBy(dx: -2, dy: -2).contains(local) else { return nil }
            let index = layoutManager.characterIndexForGlyph(at: glyph)
            return checkboxes.first { NSLocationInRange(index, $0) }
        }

        // MARK: Pasting

        /// Formatted text (an e-mail from Outlook, a web page) comes in as Markdown, not as plain text that loses
        /// its lists, links and emphasis.
        override func paste(_ sender: Any?) {
            guard let markdown = Self.markdown(from: .general) else { return super.paste(sender) }
            insertText(markdown, replacementRange: selectedRange())
        }

        static func markdown(from pasteboard: NSPasteboard) -> String? {
            let options: [NSAttributedString.DocumentReadingOptionKey: Any]
            let data: Data
            if let html = pasteboard.data(forType: .html) {
                // No images or style sheets: the import would fetch them (tracking pixels) and block while it does.
                let source = String(decoding: html, as: UTF8.self).replacingOccurrences(
                    of: #"<(img|link|script|iframe|object|embed|video|audio|source)\b[^>]*>"#, with: "",
                    options: [.regularExpression, .caseInsensitive])
                data = Data(source.utf8)
                options = [
                    .documentType: NSAttributedString.DocumentType.html,
                    .characterEncoding: String.Encoding.utf8.rawValue,
                ]
            } else if let rtf = pasteboard.data(forType: .rtf) {
                data = rtf
                options = [.documentType: NSAttributedString.DocumentType.rtf]
            } else {
                return nil
            }
            guard let text = try? NSAttributedString(data: data, options: options, documentAttributes: nil) else {
                return nil
            }
            guard RichTextMarkdown.hasFormatting(text) else { return nil }
            let markdown = RichTextMarkdown.markdown(from: text)
            return markdown.isEmpty ? nil : markdown
        }

        // MARK: Lists and shortcuts

        override func insertNewline(_ sender: Any?) {
            let source = string as NSString
            let cursor = selectedRange().location
            let lineRange = source.lineRange(for: NSRange(location: cursor, length: 0))
            let line = source.substring(
                with: NSRange(location: lineRange.location, length: cursor - lineRange.location))
            if selectedRange().length == 0, MarkdownStyler.isEmptyItem(line) {
                replace(NSRange(location: lineRange.location, length: cursor - lineRange.location), with: "")
                return
            }
            super.insertNewline(sender)
            if let prefix = MarkdownStyler.continuation(of: line) {
                insertText(prefix, replacementRange: selectedRange())
            }
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard window?.firstResponder === self,
                event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
            else {
                return super.performKeyEquivalent(with: event)
            }
            switch event.charactersIgnoringModifiers {
            case "b": wrapSelection(with: "**")
            case "i": wrapSelection(with: "_")
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }

        private func wrapSelection(with marker: String) {
            let selection = selectedRange()
            let selected = (string as NSString).substring(with: selection)
            replace(selection, with: marker + selected + marker)
            let markerLength = (marker as NSString).length
            setSelectedRange(NSRange(location: selection.location + markerLength, length: selection.length))
        }

        /// Replaces text the way typing does, so undo and the binding see it.
        private func replace(_ range: NSRange, with text: String) {
            guard shouldChangeText(in: range, replacementString: text) else { return }
            textStorage?.replaceCharacters(in: range, with: text)
            didChangeText()
        }
    }

    extension String {
        fileprivate func substring(_ range: NSRange) -> String { (self as NSString).substring(with: range) }
    }
#endif
