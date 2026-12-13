import Foundation
import MinaCore

/// Groups, contexts and knowledge (`specs/file_formats.md` §5.1, §6, §7).
extension ContainerStore {
    func loadContextsAndKnowledge(into next: inout Snapshot) throws {
        contextFiles = [:]
        for file in try markdownFiles(in: layout.contexts) {
            if let document = read(file, into: &next) {
                if let context = ContextCodec.decode(document) {
                    // A file copied in the Finder repeats the id: the first one is used and written, the copy is
                    // reported (index and write path must point at the same file).
                    guard contextFiles[context.id] == nil else {
                        next.problems[file] = String(
                            localized: "Another context file has the same id; this one is not used.")
                        continue
                    }
                    next.contexts.append(context)
                    contextFiles[context.id] = file
                } else {
                    next.problems[file] = String(localized: "The context has no valid id or name.")
                }
            }
        }
        next.contexts.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        for folder in try fileSystem.contents(of: layout.knowledge) where fileSystem.isDirectory(folder) {
            if let topic = loadTopic(folder, into: &next) { next.topics.append(topic) }
        }
        next.topics.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    func loadTopic(_ folder: URL, into next: inout Snapshot) -> KnowledgeTopic? {
        let name = folder.lastPathComponent
        let settings = layout.topicSettings(name)
        guard fileSystem.exists(settings), let document = read(settings, into: &next) else { return nil }
        guard var topic = KnowledgeCodec.decodeTopic(document, folder: name) else {
            next.problems[settings] = String(localized: "The topic has no valid id.")
            return nil
        }
        for file in (try? markdownFiles(in: folder)) ?? [] where file.lastPathComponent != "_topic.md" {
            if let page = read(file, into: &next) {
                topic.pages.append(
                    KnowledgeCodec.decodePage(page, fileName: file.deletingPathExtension().lastPathComponent))
            }
        }
        topic.pages.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        for file in (try? markdownFiles(in: layout.memory(name))) ?? [] {
            if let entry = read(file, into: &next) {
                if let memory = KnowledgeCodec.decodeMemory(
                    entry, fileName: file.deletingPathExtension().lastPathComponent)
                {
                    topic.memory.append(memory)
                } else {
                    next.problems[file] = String(localized: "The memory entry has no date.")
                }
            }
        }
        topic.memory.sort { $0.date.date() > $1.date.date() }
        return topic
    }

    // MARK: Groups and list settings

    /// Writes a group's title, order and contexts.
    public func update(_ group: ListGroup) throws {
        let file =
            groupFiles[group.id] ?? layout.groups.appending(path: Slug.fileName(title: group.title, id: group.id))
        try write(GroupCodec.encode(group, into: documents[file] ?? MarkdownDocument()), to: file)
        groupFiles[group.id] = file
        snapshot.groups = snapshot.groups.map { $0.id == group.id ? group : $0 }
    }

    // MARK: Contexts

    @discardableResult
    public func addContext(name: String) throws -> ContextItem {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw StoreError.invalidTitle }
        let context = ContextItem(name: name)
        let file = layout.contexts.appending(path: Slug.fileName(title: name, id: context.id))
        try write(ContextCodec.encode(context), to: file)
        contextFiles[context.id] = file
        snapshot.contexts.append(context)
        return context
    }

    public func update(_ context: ContextItem) throws {
        guard let file = contextFiles[context.id] else { throw StoreError.notFound(context.id) }
        try write(ContextCodec.encode(context, into: documents[file] ?? MarkdownDocument()), to: file)
        snapshot.contexts = snapshot.contexts.map { $0.id == context.id ? context : $0 }
    }

    public func deleteContext(_ id: ItemID) throws {
        guard let file = contextFiles[id] else { throw StoreError.notFound(id) }
        try fileSystem.remove(file)
        contextFiles[id] = nil
        documents[file] = nil
        snapshot.contexts.removeAll { $0.id == id }
    }

    /// Sets `remote-control` in `mina.md`: whether sessions start with Remote Control unless a group, list or task
    /// says otherwise.
    public func setRemoteControl(_ on: Bool?) throws {
        var settings = documents[layout.settingsFile] ?? MarkdownDocument()
        settings.set("remote-control", bool: on)
        try write(settings, to: layout.settingsFile)
        snapshot.remoteControl = on
    }

    /// Sets the personal contexts in `mina.md` (every list and task inherits them).
    public func setPersonalContexts(_ ids: [ItemID]) throws {
        var settings = documents[layout.settingsFile] ?? MarkdownDocument()
        settings.set("contexts", strings: ids.map(\.rawValue))
        try write(settings, to: layout.settingsFile)
        snapshot.personalContexts = ids
    }

    // MARK: Knowledge

    @discardableResult
    public func addTopic(title: String) throws -> KnowledgeTopic {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw StoreError.invalidTitle }
        var folder = Slug.make(title)
        if fileSystem.exists(layout.topicFolder(folder)) { folder += "-" + String(ItemID.random().rawValue.prefix(4)) }
        let topic = KnowledgeTopic(title: title, folder: folder)
        try write(KnowledgeCodec.encodeTopic(topic), to: layout.topicSettings(folder))
        snapshot.topics.append(topic)
        return topic
    }

    /// Writes a topic's title, summary and tags (not its pages).
    public func update(_ topic: KnowledgeTopic) throws {
        let file = layout.topicSettings(topic.folder)
        try write(KnowledgeCodec.encodeTopic(topic, into: documents[file] ?? MarkdownDocument()), to: file)
        snapshot.topics = snapshot.topics.map { $0.id == topic.id ? topic : $0 }
    }

    @discardableResult
    public func addPage(title: String, to topicID: ItemID) throws -> KnowledgePage {
        guard let topic = snapshot.topic(topicID) else { throw StoreError.notFound(topicID) }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw StoreError.invalidTitle }
        var fileName = Slug.make(title)
        if topic.pages.contains(where: { $0.fileName == fileName })
            || fileSystem.exists(layout.page(topic.folder, fileName))
        {
            fileName += "-" + String(ItemID.random().rawValue.prefix(4))
        }
        let page = KnowledgePage(title: title, updated: .day(of: Self.now()), fileName: fileName)
        try write(KnowledgeCodec.encodePage(page), to: layout.page(topic.folder, fileName))
        replaceTopic(topicID) { $0.pages.append(page) }
        return page
    }

    public func update(_ page: KnowledgePage, in topicID: ItemID) throws {
        guard let topic = snapshot.topic(topicID) else { throw StoreError.notFound(topicID) }
        var page = page
        page.updated = .day(of: Self.now())
        let file = layout.page(topic.folder, page.fileName)
        try write(KnowledgeCodec.encodePage(page, into: documents[file] ?? MarkdownDocument()), to: file)
        replaceTopic(topicID) { topic in topic.pages = topic.pages.map { $0.fileName == page.fileName ? page : $0 } }
    }

    public func deletePage(_ fileName: String, in topicID: ItemID) throws {
        guard let topic = snapshot.topic(topicID) else { throw StoreError.notFound(topicID) }
        try fileSystem.remove(layout.page(topic.folder, fileName))
        replaceTopic(topicID) { $0.pages.removeAll { $0.fileName == fileName } }
    }

    public func deleteMemory(_ fileName: String, in topicID: ItemID) throws {
        guard let topic = snapshot.topic(topicID) else { throw StoreError.notFound(topicID) }
        try fileSystem.remove(layout.memory(topic.folder).appending(path: fileName + ".md"))
        replaceTopic(topicID) { $0.memory.removeAll { $0.fileName == fileName } }
    }

    private func replaceTopic(_ id: ItemID, _ edit: (inout KnowledgeTopic) -> Void) {
        snapshot.topics = snapshot.topics.map { topic in
            guard topic.id == id else { return topic }
            var topic = topic
            edit(&topic)
            return topic
        }
    }
}
