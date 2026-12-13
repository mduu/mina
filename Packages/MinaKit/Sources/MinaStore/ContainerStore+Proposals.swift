import Foundation
import MinaCore

/// Knowledge proposals: read from every host's `proposals/`, accepted into knowledge or dismissed by the user
/// (product rule 7: what an agent writes into knowledge is a proposal until the user accepts it).
extension ContainerStore {
    func loadProposals(into next: inout Snapshot) throws {
        for host in try fileSystem.contents(of: layout.hosts) where fileSystem.isDirectory(host) {
            for file in try markdownFiles(in: host.appending(path: "proposals", directoryHint: .isDirectory)) {
                guard let document = read(file, into: &next) else { continue }
                guard let topic = document.string("topic").flatMap(ItemID.init), let kind = document.string("kind")
                else {
                    next.problems[file] = String(localized: "The proposal has no topic or kind.")
                    continue
                }
                var proposal = KnowledgeProposal(
                    topicID: topic, kind: kind, title: document.string("title") ?? "",
                    summary: document.string("summary"),
                    text: document.body, source: document.string("source").flatMap(ItemID.init))
                proposal.id = file.deletingPathExtension().lastPathComponent
                proposal.hostID = host.lastPathComponent
                proposal.date = document.string("date").flatMap(DateValue.init)
                next.proposals.append(proposal)
            }
        }
        next.proposals.sort { ($0.date?.date() ?? .distantPast) < ($1.date?.date() ?? .distantPast) }
    }

    /// Writes the proposal, with the user's edits in `text`, into its topic: a new page, a change to the page of the
    /// same title (a new page if there is none) or a memory entry; then removes the proposal.
    public func accept(_ proposal: KnowledgeProposal, text: String) throws {
        guard let topic = snapshot.topic(proposal.topicID) else { throw StoreError.notFound(proposal.topicID) }
        let body = text.hasSuffix("\n") ? text : text + "\n"
        let title = Self.title(of: proposal, text: text)
        switch proposal.kind {
        case "memory":
            try writeMemory(in: topic, summary: proposal.summary ?? title, source: proposal.source, body: body)
        default:
            var page =
                proposal.kind == "change"
                ? topic.pages.first { $0.title.caseInsensitiveCompare(title) == .orderedSame } : nil
            if page == nil { page = try addPage(title: title, to: topic.id) }
            guard var page else { return }
            page.body = body
            if let summary = proposal.summary { page.summary = summary }
            try update(page, in: topic.id)
        }
        try dismiss(proposal)
    }

    public func dismiss(_ proposal: KnowledgeProposal) throws {
        let file = layout.hostFolder(proposal.hostID).appending(path: "proposals/\(proposal.id).md")
        if fileSystem.exists(file) { try fileSystem.remove(file) }
        snapshot.proposals.removeAll { $0.id == proposal.id && $0.hostID == proposal.hostID }
    }

    private func writeMemory(in topic: KnowledgeTopic, summary: String, source: ItemID?, body: String) throws {
        let date = DateValue.day(of: Self.now())
        var fileName = date.text() + "-" + Slug.make(summary).prefix(40)
        if fileSystem.exists(layout.memory(topic.folder).appending(path: fileName + ".md")) {
            fileName += "-" + String(ItemID.random().rawValue.prefix(4))
        }
        var document = MarkdownDocument()
        document.set("date", plain: date.text())
        document.set("source", source?.rawValue)
        document.set("summary", summary)
        document.body = body
        try write(document, to: layout.memory(topic.folder).appending(path: fileName + ".md"))
        let entry = MemoryEntry(date: date, source: source, summary: summary, fileName: fileName, body: body)
        snapshot.topics = snapshot.topics.map { current in
            guard current.id == topic.id else { return current }
            var changed = current
            changed.memory.insert(entry, at: 0)
            return changed
        }
    }

    /// The proposal's title, else the text's first heading or line.
    static func title(of proposal: KnowledgeProposal, text: String) -> String {
        if !proposal.title.trimmingCharacters(in: .whitespaces).isEmpty { return proposal.title }
        let first =
            text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first {
                !$0.isEmpty
            } ?? ""
        let title = first.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? "Proposed page" : String(title.prefix(80))
    }
}
