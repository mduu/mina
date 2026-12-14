import FeatureTasks
import MinaCore
import SwiftUI

/// Quick capture (specs/ux_design.md §2): type a task, Return adds it to the chosen list (the Inbox unless picked).
/// Plain-word dates become the due date (`tomorrow 9:00`), `!` flags, `#tag` tags, `@list` picks the list.
struct QuickCaptureView: View {
    let model: AppModel
    /// Its own window is wider than the menu bar's: the view fills the width it is given.
    var width: CGFloat = 520
    var onDone: () -> Void = {}
    @State private var text = ""
    @State private var picked: ListRef = .inbox
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(Color.accentColor)
                TextField("New task in \(title(of: target))", text: $text)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focused)
                    .onSubmit(add)
                Picker("List", selection: $picked) {
                    ForEach(model.listChoices, id: \.ref) { Text($0.title).tag($0.ref) }
                }
                .labelsHidden()
                .fixedSize()
                .help("The list the task goes to, with its context; typing @ and a list's name picks it too")
            }
            Text(hint).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(16)
        .frame(width: width)
        .onAppear { focused = true }
        .onExitCommand(perform: onDone)
    }

    private var entry: QuickEntry { QuickEntry.parse(text) }

    /// `@list` in the text wins over the picker.
    private var target: ListRef { entry.list(in: model.quickEntryChoices) ?? picked }

    private func title(of list: ListRef) -> String {
        model.listChoices.first { $0.ref == list }?.title ?? String(localized: "Inbox")
    }

    private var hint: String {
        guard !text.isEmpty else {
            return String(
                localized: "Try: Call the bank tomorrow 9:00 #admin @home !",
                comment: "Quick capture example; keep the date words the parser understands")
        }
        var parts = [
            "“\(entry.resolved(in: model.quickEntryChoices).title)”",
            String(localized: "in \(title(of: target))", comment: "Quick capture hint: the list the task goes to"),
        ]
        if let word = entry.list, entry.list(in: model.quickEntryChoices) == nil {
            parts.append(String(localized: "no list matches @\(word), it stays in the title"))
        }
        if let due = entry.due { parts.append(String(localized: "due \(DueFormat.text(due))")) }
        if entry.flagged {
            parts.append(String(localized: "flagged", comment: "Quick capture hint: the task gets a flag"))
        }
        if !entry.tags.isEmpty { parts.append(entry.tags.map { "#" + $0 }.joined(separator: " ")) }
        return parts.joined(separator: " · ")
    }

    private func add() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        model.quickAdd(trimmed, to: target)
        text = ""
        picked = .inbox
        onDone()
    }
}
