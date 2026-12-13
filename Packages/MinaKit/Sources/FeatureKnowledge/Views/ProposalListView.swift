import DesignSystem
import MinaCore
import MinaStore
import SwiftUI

/// Knowledge agents propose, for the user to accept (with edits) or dismiss (product rule 7). Pure: data in,
/// closures out.
public struct ProposalListView: View {
    let proposals: [KnowledgeProposal]
    let topicTitle: (ItemID) -> String
    let taskTitle: (ItemID) -> String?
    let onAccept: (KnowledgeProposal, String) -> Void
    let onDismiss: (KnowledgeProposal) -> Void
    let onOpenTask: (ItemID) -> Void

    public init(
        proposals: [KnowledgeProposal], topicTitle: @escaping (ItemID) -> String,
        taskTitle: @escaping (ItemID) -> String?,
        onAccept: @escaping (KnowledgeProposal, String) -> Void, onDismiss: @escaping (KnowledgeProposal) -> Void,
        onOpenTask: @escaping (ItemID) -> Void
    ) {
        self.proposals = proposals
        self.topicTitle = topicTitle
        self.taskTitle = taskTitle
        self.onAccept = onAccept
        self.onDismiss = onDismiss
        self.onOpenTask = onOpenTask
    }

    public var body: some View {
        if proposals.isEmpty {
            ContentUnavailableView(
                "No proposals", systemImage: "sparkles",
                description: Text(
                    "When an agent learns something worth keeping, it proposes it here for you to accept."))
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    Text(
                        "Agents propose, you decide: edit the text if needed, then accept it into the topic or dismiss it."
                    )
                    .font(.callout).foregroundStyle(.secondary)
                    ForEach(proposals) { proposal in
                        ProposalCard(
                            proposal: proposal, topic: topicTitle(proposal.topicID),
                            source: proposal.source.flatMap(taskTitle),
                            onAccept: { onAccept(proposal, $0) }, onDismiss: { onDismiss(proposal) },
                            onOpenTask: { proposal.source.map(onOpenTask) }
                        )
                        .id("\(proposal.hostID)/\(proposal.id)")
                    }
                }
                .padding(20)
            }
        }
    }
}

/// One proposal: what it is, where it goes, its text (editable, with the AI accent) and the decision.
struct ProposalCard: View {
    let proposal: KnowledgeProposal
    let topic: String
    let source: String?
    let onAccept: (String) -> Void
    let onDismiss: () -> Void
    let onOpenTask: () -> Void

    @State private var text: String
    @Environment(\.minaPalette) private var palette

    init(
        proposal: KnowledgeProposal, topic: String, source: String?, onAccept: @escaping (String) -> Void,
        onDismiss: @escaping () -> Void, onOpenTask: @escaping () -> Void
    ) {
        self.proposal = proposal
        self.topic = topic
        self.source = source
        self.onAccept = onAccept
        self.onDismiss = onDismiss
        self.onOpenTask = onOpenTask
        _text = State(initialValue: proposal.text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label(ProposalText.kind(proposal.kind), systemImage: ProposalText.symbol(proposal.kind))
                    .font(.caption.weight(.semibold)).foregroundStyle(palette.primary)
                Text(verbatim: "→ \(topic)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let date = proposal.date {
                    Text(date.date(), format: .dateTime.day().month()).font(.caption).foregroundStyle(.secondary)
                }
            }
            if !proposal.title.isEmpty { Text(proposal.title).font(.headline) }
            if let summary = proposal.summary { Text(summary).font(.callout).foregroundStyle(.secondary) }
            MarkdownEditor(text: $text)
                .frame(minHeight: 120, maxHeight: 280)
                .padding(8)
                .aiAccent()
            HStack {
                if let source {
                    Button(action: onOpenTask) { Label(source, systemImage: "arrow.up.forward.square") }
                        .buttonStyle(.plain).foregroundStyle(palette.primary).lineLimit(1)
                        .help("Open the task whose session proposed this")
                }
                Spacer()
                Button("Dismiss", role: .destructive, action: onDismiss)
                    .help("Delete the proposal without changing the knowledge")
                Button("Accept") { onAccept(text) }
                    .buttonStyle(.borderedProminent)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help(ProposalText.acceptHelp(proposal.kind))
            }
        }
        .padding(14)
        .background(palette.elevated, in: .rect(cornerRadius: 12))
    }
}

/// Texts of the proposal views.
enum ProposalText {
    static func kind(_ kind: String) -> String {
        switch kind {
        case "change": String(localized: "Change to a page")
        case "memory": String(localized: "Memory entry")
        default: String(localized: "New page")
        }
    }

    static func symbol(_ kind: String) -> String {
        switch kind {
        case "change": "pencil.line"
        case "memory": "brain"
        default: "doc.badge.plus"
        }
    }

    static func acceptHelp(_ kind: String) -> String {
        switch kind {
        case "change": String(localized: "Replace the text of the page with this title (or add it as a new page)")
        case "memory": String(localized: "Add it to the topic's memory with today's date")
        default: String(localized: "Add it to the topic as a new page")
        }
    }
}

#Preview {
    ProposalListView(
        proposals: [
            KnowledgeProposal(
                topicID: KnowledgeFixtures.payments.id, kind: "memory", title: "",
                summary: "Chargebacks arrive a day late from the second provider.",
                text: "Seen in the reconciliation job: the provider sends **chargebacks** with a one-day delay.",
                source: ItemID("7k3m9pqa")),
            KnowledgeProposal(
                topicID: KnowledgeFixtures.payments.id, kind: "page", title: "Chargebacks", summary: nil,
                text: "## Chargebacks\nHow a dispute becomes a chargeback …", source: nil),
        ],
        topicTitle: { _ in "Payments" }, taskTitle: { _ in "Fix the reconciliation job" }, onAccept: { _, _ in },
        onDismiss: { _ in }, onOpenTask: { _ in }
    )
    .frame(width: 520, height: 640)
}
