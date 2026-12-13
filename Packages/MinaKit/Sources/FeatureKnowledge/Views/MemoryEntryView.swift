import DesignSystem
import MinaCore
import SwiftUI

/// One memory entry of a topic, read-only: a decision or insight a session recorded, marked as AI content.
/// Pure: data in, closures out.
public struct MemoryEntryView: View {
    let entry: MemoryEntry
    let sourceTitle: String?
    let onDelete: () -> Void

    @Environment(\.minaPalette) private var palette

    /// - Parameter sourceTitle: the title of the task the entry came from, when it is known.
    public init(entry: MemoryEntry, sourceTitle: String?, onDelete: @escaping () -> Void) {
        self.entry = entry
        self.sourceTitle = sourceTitle
        self.onDelete = onDelete
    }

    public var body: some View {
        Form {
            Section {
                LabeledContent("Date", value: KnowledgeText.format(entry.date))
                LabeledContent("Source", value: sourceText)
            }
            Section("Memory") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(entry.summary).font(.body.weight(.semibold)).foregroundStyle(palette.text)
                    if !entry.body.isEmpty {
                        Text(entry.body).foregroundStyle(palette.text)
                    }
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .aiAccent()
                Text("Recorded by a session. Sessions of contexts with this topic can read it.")
                    .font(.caption)
                    .foregroundStyle(palette.text2)
            }
            Section {
                Button("Delete Memory Entry", role: .destructive, action: onDelete)
            }
        }
        .formStyle(.grouped)
    }

    private var sourceText: String {
        if let sourceTitle { return sourceTitle }
        if let source = entry.source { return String(localized: "Task \(source.rawValue)") }
        return String(localized: "Unknown", comment: "The source of a memory entry is not known")
    }
}

#Preview("Memory entry") {
    MemoryEntryView(entry: KnowledgeFixtures.retries, sourceTitle: "Fix the refund retry job", onDelete: {})
        .frame(width: 480, height: 420)
}

#Preview("Without source") {
    MemoryEntryView(
        entry: MemoryEntry(date: .moment(.now), summary: "Providers are chosen by country.", fileName: "x"),
        sourceTitle: nil, onDelete: {}
    )
    .frame(width: 480, height: 360)
}
