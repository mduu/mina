import DesignSystem
import SwiftUI

extension DayBriefingView {
    /// Writing the AI note again, by hand: when the day changed after the morning (tasks moved, a meeting added).
    public struct NoteRewrite {
        public var isRunning: Bool
        public var action: () -> Void

        public init(isRunning: Bool, action: @escaping () -> Void) {
            self.isRunning = isRunning
            self.action = action
        }
    }

    /// Offers writing the AI note again (or the first one of the day); nil hides the button.
    public func noteRewrite(_ rewrite: NoteRewrite?) -> Self {
        var view = self
        view.rewrite = rewrite
        return view
    }
}

/// The AI note of the morning with the AI accent, and the button that writes it again.
struct BriefingNoteView: View {
    let note: DayBriefingView.Note?
    let rewrite: DayBriefingView.NoteRewrite?
    let showsAll: Bool

    @Environment(\.minaPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Label("From Claude", systemImage: "sparkles")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.text2)
                Spacer(minLength: 8)
                if let rewrite { rewriteButton(rewrite) }
            }
            if let note {
                Text(markdown(note.text))
                    .foregroundStyle(palette.text)
                    .lineLimit(showsAll ? nil : 2)
                    .textSelection(.enabled)
                    .help("Written by Claude at \(note.written.formatted(date: .omitted, time: .shortened))")
            } else {
                Text("No note yet today.")
                    .font(.callout)
                    .foregroundStyle(palette.text2)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .aiAccent()
    }

    /// No spinner while it writes (an endless animation keeps the window server busy): the label says it.
    private func rewriteButton(_ rewrite: DayBriefingView.NoteRewrite) -> some View {
        Button(action: rewrite.action) {
            if rewrite.isRunning {
                Label("Writing …", systemImage: "ellipsis")
            } else {
                Label(note == nil ? "Write" : "Write Again", systemImage: "arrow.clockwise")
            }
        }
        .font(.caption)
        .buttonStyle(.borderless)
        .disabled(rewrite.isRunning)
        .help(
            rewrite.isRunning
                ? "Claude is writing the note"
                : "Let Claude write the note again for the day as it is now (runs its automation)")
    }

    private func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}

#Preview("Note with rewrite") {
    VStack {
        BriefingNoteView(
            note: .init(text: "The **architecture review** at 14:00 is the big one today.", written: Date()),
            rewrite: .init(isRunning: false) {}, showsAll: true)
        BriefingNoteView(note: nil, rewrite: .init(isRunning: true) {}, showsAll: true)
    }
    .padding()
    .frame(width: 520)
}
