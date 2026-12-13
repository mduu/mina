import DesignSystem
import MinaCore
import SwiftUI

/// Knowledge by topic: each topic with its pages and its memory, fields to add topics and pages.
/// Pure: data in, closures out.
public struct KnowledgeOutlineView: View {
    let topics: [KnowledgeTopic]
    @Binding var selection: KnowledgeSelection?
    let onAddTopic: (String) -> Void
    let onAddPage: (ItemID, String) -> Void
    let proposalCount: Int

    @Environment(\.minaPalette) private var palette
    @State private var newTopic = ""
    @State private var addingPageTo: ItemID?
    @State private var newPage = ""
    @State private var expandedMemory: Set<ItemID> = []
    @FocusState private var focus: Field?

    private enum Field: Hashable {
        case topic, page
    }

    public init(
        topics: [KnowledgeTopic], selection: Binding<KnowledgeSelection?>, onAddTopic: @escaping (String) -> Void,
        onAddPage: @escaping (ItemID, String) -> Void, proposalCount: Int = 0
    ) {
        self.proposalCount = proposalCount
        self.topics = topics
        _selection = selection
        self.onAddTopic = onAddTopic
        self.onAddPage = onAddPage
    }

    public var body: some View {
        List(selection: $selection) {
            if proposalCount > 0 {
                Section {
                    Label("Proposals from agents", systemImage: "sparkles")
                        .badge(proposalCount)
                        .foregroundStyle(palette.primary)
                        .tag(KnowledgeSelection.proposals)
                        .help("Knowledge agents propose; nothing is added until you accept it")
                }
            }
            ForEach(topics) { topic in
                Section { topicRows(topic) }
            }
            Section {
                addField("New topic", text: $newTopic, field: .topic) { title in onAddTopic(title) }
            }
        }
        .overlay {
            if topics.isEmpty {
                ContentUnavailableView {
                    Label("No Knowledge", systemImage: "books.vertical")
                } description: {
                    Text(
                        "Knowledge is kept by topic — a domain, a system, a project. Sessions read only the pages they need."
                    )
                } actions: {
                    Button("New Topic") { focus = .topic }
                }
                .offset(y: 40)
            }
        }
    }

    @ViewBuilder
    private func topicRows(_ topic: KnowledgeTopic) -> some View {
        HStack {
            Label(topic.title, systemImage: "books.vertical").font(.body.weight(.semibold))
            Spacer()
            Button {
                startAddingPage(to: topic.id)
            } label: {
                Image(systemName: "plus")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(palette.text2)
            .help("Add a page to \(topic.title)")
        }
        .tag(KnowledgeSelection.topic(topic.id))
        .contextMenu {
            Button("Add Page") { startAddingPage(to: topic.id) }
        }
        ForEach(topic.pages) { page in
            Label(page.title, systemImage: "doc.text")
                .padding(.leading, 12)
                .tag(KnowledgeSelection.page(topic.id, page.fileName))
        }
        if addingPageTo == topic.id {
            addField("New page", text: $newPage, field: .page) { title in
                onAddPage(topic.id, title)
                addingPageTo = nil
            }
            .padding(.leading, 12)
        } else {
            // Always visible (explorable): the "+" in the topic row alone was easy to miss.
            Button {
                startAddingPage(to: topic.id)
            } label: {
                Label("New Page", systemImage: "plus").foregroundStyle(palette.text2)
            }
            .buttonStyle(.borderless)
            .padding(.leading, 12)
            .help("Add a page to \(topic.title)")
        }
        if !topic.memory.isEmpty {
            DisclosureGroup(isExpanded: memoryExpansion(topic.id)) {
                ForEach(topic.memory) { entry in
                    Text(entry.summary)
                        .lineLimit(1)
                        .tag(KnowledgeSelection.memory(topic.id, entry.fileName))
                }
            } label: {
                Label("Memory (\(topic.memory.count))", systemImage: "clock.arrow.circlepath")
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 12)
        }
    }

    private func addField(
        _ prompt: LocalizedStringKey, text: Binding<String>, field: Field, submit: @escaping (String) -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "plus.circle").font(.title3).foregroundStyle(palette.text2)
            TextField(prompt, text: text)
                .textFieldStyle(.plain)
                .focused($focus, equals: field)
                .onSubmit {
                    let title = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !title.isEmpty else { return }
                    submit(title)
                    text.wrappedValue = ""
                }
                .onAppear {
                    if field == .page { focus = .page }
                }
                .onKeyPress(.escape) {
                    guard field == .page else { return .ignored }
                    addingPageTo = nil
                    return .handled
                }
                // Without a hardware keyboard there is no Escape: leaving the empty field closes it too.
                .onChange(of: focus) { _, now in
                    if field == .page, now != .page, text.wrappedValue.isEmpty { addingPageTo = nil }
                }
        }
        .padding(.vertical, 3)
    }

    private func startAddingPage(to topic: ItemID) {
        newPage = ""
        addingPageTo = topic
    }

    private func memoryExpansion(_ id: ItemID) -> Binding<Bool> {
        Binding(
            get: { expandedMemory.contains(id) },
            set: { if $0 { expandedMemory.insert(id) } else { expandedMemory.remove(id) } })
    }
}

#Preview("Knowledge") {
    @Previewable @State var selection: KnowledgeSelection?
    KnowledgeOutlineView(
        topics: [KnowledgeFixtures.payments, KnowledgeFixtures.feed], selection: $selection, onAddTopic: { _ in },
        onAddPage: { _, _ in }
    )
    .frame(width: 280, height: 420)
}

#Preview("Empty") {
    @Previewable @State var selection: KnowledgeSelection?
    KnowledgeOutlineView(topics: [], selection: $selection, onAddTopic: { _ in }, onAddPage: { _, _ in })
        .frame(width: 280, height: 420)
}
