import DesignSystem
import MinaCore
import SwiftUI

/// The knowledge of a context: the linked topics only, each removable, and an "Add Topic" menu with the others
/// (a toggle per topic got long with many topics). Pure: data in, closure out.
struct ContextKnowledgeSection: View {
    let knowledge: [ItemID]
    let topics: [KnowledgeTopic]
    let onChange: ([ItemID]) -> Void
    @Environment(\.minaPalette) private var palette

    var body: some View {
        Section("Knowledge") {
            let linked = knowledge.compactMap { id in topics.first { $0.id == id } }
            let others = topics.filter { !knowledge.contains($0.id) }
            if topics.isEmpty {
                caption("No knowledge topics yet. Add one under Knowledge, then link it here.")
            } else if linked.isEmpty {
                caption("Sessions of this context read the topics you add here.")
            }
            ForEach(linked) { topic in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(topic.title)
                        if !topic.summary.isEmpty {
                            Text(topic.summary).font(.caption).foregroundStyle(palette.text2).lineLimit(1)
                        }
                    }
                    Spacer()
                    Button {
                        onChange(knowledge.filter { $0 != topic.id })
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(palette.text2)
                    .help("Remove \(topic.title) from this context")
                    .accessibilityLabel("Remove \(topic.title)")
                }
            }
            if !others.isEmpty {
                Menu {
                    ForEach(others) { topic in
                        Button(topic.title) { onChange(knowledge + [topic.id]) }
                    }
                } label: {
                    Label("Add Topic", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Link a knowledge topic: sessions of this context read its pages")
            }
        }
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.caption).foregroundStyle(palette.text2)
    }
}

#Preview {
    Form {
        ContextKnowledgeSection(
            knowledge: [ContextFixtures.feed.id], topics: [ContextFixtures.feed, ContextFixtures.payments],
            onChange: { _ in })
    }
    .formStyle(.grouped)
    .frame(width: 420)
}
