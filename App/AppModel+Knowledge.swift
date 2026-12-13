import AppKit
import FeatureContext
import FeatureKnowledge
import FeatureLists
import FeatureTasks
import Foundation
import MinaCore
import MinaStore

/// Contexts and knowledge (specs/projectidea.md §5.2, §5.5).
extension AppModel {
    // MARK: Contexts

    var selectedContext: ContextItem? { selectedContextID.flatMap(snapshot.context) }

    func addContext(_ name: String) {
        perform { store in
            let context = try await store.addContext(name: name)
            await MainActor.run { self.selectedContextID = context.id }
        }
    }

    func update(_ context: ContextItem) {
        perform { try await $0.update(context) }
    }

    func deleteContext(_ context: ContextItem) {
        selectedContextID = nil
        perform { try await $0.deleteContext(context.id) }
    }

    /// Adds a local repository to a context with the folder picker.
    func addLocalRepository(to context: ContextItem) {
        guard let path = Self.pick(directories: true) else { return }
        var updated = context
        updated.repositories.append(RepositoryRef(path: path, working: context.repositories.isEmpty))
        update(updated)
    }

    /// References a document in a context with the file picker; the file stays where it is.
    func addDocument(to context: ContextItem) {
        guard let path = Self.pick(directories: false) else { return }
        var updated = context
        updated.documents.append(path)
        update(updated)
    }

    private static func pick(directories: Bool) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directories
        panel.canChooseFiles = !directories
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return (url.path as NSString).abbreviatingWithTildeInPath
    }

    /// The hosts a context can name: every Mac with a host file, this one first if it has none yet.
    var hostChoices: [HostChoice] {
        var choices = snapshot.hosts.map { HostChoice(id: $0.id, name: $0.name) }
        if let host, !choices.contains(where: { $0.id == host.id }) {
            choices.insert(HostChoice(id: host.id, name: host.name), at: 0)
        }
        return choices
    }

    var hostNames: [String: String] {
        Dictionary(hostChoices.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    }

    func hostLine(_ effective: [ContextResolver.Effective]) -> (host: String?, conflict: [String]) {
        snapshot.hostLine(effective, hostNames: hostNames)
    }

    func setContexts(_ choice: ContextChoice, of task: TaskItem) {
        var updated = task
        updated.contexts = choice
        update(updated)
    }

    func update(_ list: TaskList) {
        perform { try await $0.update(list) }
    }

    /// Deletes a list; its tasks move to `target` first, or go with it (`nil`).
    func deleteList(_ list: TaskList, movingTasksTo target: ListRef?) {
        if selection == .list(list.id) { selection = .inbox }
        perform { try await $0.deleteList(list.id, movingTasksTo: target) }
    }

    /// Deletes a group; its lists stay, without a group.
    func deleteGroup(_ group: ListGroup) {
        perform { try await $0.deleteGroup(group.id) }
    }

    /// Puts lists at `index` of a group (nil: the lists without group), as dragged in the sidebar; `index` counts the
    /// dragged lists where they still are, as SwiftUI's drop reports it.
    func placeLists(_ ids: [ItemID], inGroup group: ItemID?, at index: Int) {
        let groupIDs = Set(snapshot.groups.map(\.id))
        let siblings = snapshot.lists.filter { list in
            group == nil ? list.group.map { !groupIDs.contains($0) } ?? true : list.group == group
        }
        let position = SidebarOrder.index(index, among: siblings.map(\.id), moving: ids)
        let changes = SidebarOrder.reordered(siblings.map { ($0.id, $0.order) }, moving: ids, to: position)
        let updates: [TaskList] = snapshot.lists.compactMap { list in
            var updated = list
            if ids.contains(list.id) { updated.group = group }
            if let order = changes[list.id] { updated.order = order }
            return updated == list ? nil : updated
        }
        guard !updates.isEmpty else { return }
        perform { store in
            for list in updates { try await store.update(list) }
        }
    }

    /// Puts tasks dragged within a list at `index` among its open tasks that do not start later (`index` as SwiftUI
    /// reports it, counting the dragged tasks where they still are). Tasks of other lists are left alone: dropping
    /// them on a list in the sidebar moves them.
    func placeTasks(_ ids: [ItemID], in list: ListRef, at index: Int) {
        let shown = TaskSectionBuilder(snapshot: snapshot).list(list).first { $0.id == "open" }?.tasks ?? []
        let moving = ids.filter { id in shown.contains { $0.id == id } }
        guard !moving.isEmpty else { return }
        let position = SidebarOrder.index(index, among: shown.map(\.id), moving: moving)
        let changes = SidebarOrder.reordered(shown.map { ($0.id, $0.order) }, moving: moving, to: position)
        let updates: [TaskItem] = shown.compactMap { task in
            guard let order = changes[task.id] else { return nil }
            var updated = task
            updated.order = order
            return updated
        }
        guard !updates.isEmpty else { return }
        perform { store in
            for task in updates { try await store.update(task) }
        }
    }

    /// Puts a group at `index` among the others, as dragged in the sidebar or moved up and down in its menu.
    func placeGroup(_ id: ItemID, at index: Int) {
        let changes = SidebarOrder.reordered(snapshot.groups.map { ($0.id, $0.order) }, moving: [id], to: index)
        let updates = snapshot.groups.compactMap { group -> ListGroup? in
            guard let order = changes[group.id] else { return nil }
            var updated = group
            updated.order = order
            return updated
        }
        guard !updates.isEmpty else { return }
        perform { store in
            for group in updates { try await store.update(group) }
        }
    }

    func move(_ list: TaskList, to group: ItemID?) {
        var moved = list
        moved.group = group
        update(moved)
    }

    func setContexts(_ choice: ContextChoice, of list: TaskList) {
        var updated = list
        updated.contexts = choice
        let final = updated
        perform { try await $0.update(final) }
    }

    func rename(_ list: TaskList, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        var updated = list
        updated.title = title
        let final = updated
        perform { try await $0.update(final) }
    }

    func update(_ group: ListGroup) {
        perform { try await $0.update(group) }
    }

    func setPersonalContexts(_ ids: [ItemID]) {
        perform { try await $0.setPersonalContexts(ids) }
    }

    // MARK: Knowledge

    func addTopic(_ title: String) {
        perform { store in
            let topic = try await store.addTopic(title: title)
            await MainActor.run { self.knowledgeSelection = .topic(topic.id) }
        }
    }

    func update(_ topic: KnowledgeTopic) {
        perform { try await $0.update(topic) }
    }

    func addPage(_ title: String, to topicID: ItemID) {
        perform { store in
            let page = try await store.addPage(title: title, to: topicID)
            await MainActor.run { self.knowledgeSelection = .page(topicID, page.fileName) }
        }
    }

    func update(_ page: KnowledgePage, in topicID: ItemID) {
        perform { try await $0.update(page, in: topicID) }
    }

    func deletePage(_ fileName: String, in topicID: ItemID) {
        knowledgeSelection = .topic(topicID)
        perform { try await $0.deletePage(fileName, in: topicID) }
    }

    func deleteMemory(_ fileName: String, in topicID: ItemID) {
        knowledgeSelection = .topic(topicID)
        perform { try await $0.deleteMemory(fileName, in: topicID) }
    }

    // MARK: Proposals

    /// Accepts an agent's proposal, with the user's edits, into its topic.
    func accept(_ proposal: KnowledgeProposal, text: String) {
        perform { store in
            try await store.accept(proposal, text: text)
            if await store.current.proposals.isEmpty {
                await MainActor.run { self.knowledgeSelection = .topic(proposal.topicID) }
            }
        }
    }

    func dismiss(_ proposal: KnowledgeProposal) {
        perform { try await $0.dismiss(proposal) }
    }
}
