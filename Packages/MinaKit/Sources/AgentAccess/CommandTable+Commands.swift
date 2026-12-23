import Foundation
import MinaCore
import MinaStore

extension CommandTable {
    func scopedTask(_ scope: CommandScope) async throws -> TaskItem {
        guard let id = scope.taskID else { throw CommandError.notInScope("this session has no task") }
        guard let task = await store.current.task(id) else { throw CommandError.notFound("task \(id)") }
        return task
    }

    func contexts(of task: TaskItem) async -> [ContextItem] {
        let snapshot = await store.current
        return snapshot.effectiveContexts(of: task).compactMap { snapshot.context($0.id) }
    }

    /// The contexts a caller may read: those of its task, or all of them for a caller that reads all of Mina.
    func readableContexts(_ scope: CommandScope) async throws -> (task: TaskItem?, contexts: [ContextItem]) {
        let snapshot = await store.current
        let task = scope.taskID.flatMap(snapshot.task)
        if scope.readsAll {
            guard let task else { return (nil, snapshot.contexts) }
            return (task, await contexts(of: task))
        }
        let scoped = try await scopedTask(scope)
        return (scoped, await contexts(of: scoped))
    }

    func contextIndex(_ scope: CommandScope) async throws -> String {
        let snapshot = await store.current
        let (task, contexts) = try await readableContexts(scope)
        var lines = [task.map { "Task: \($0.title)" } ?? "All contexts of Mina:"]
        if contexts.isEmpty { lines.append("No contexts.") }
        for context in contexts {
            lines.append("\nContext \"\(context.name)\"")
            let firstLine = context.body.split(separator: "\n").first.map(String.init) ?? ""
            if !firstLine.isEmpty { lines.append("Notes (read with context_read kind=context): \(firstLine)…") }
            for repository in context.repositories {
                lines.append("Repository: \(repository.displayName)\(repository.working ? " (working)" : "")")
            }
            for topic in snapshot.topics where context.knowledge.contains(topic.id) {
                lines.append("Knowledge topic \"\(topic.title)\": \(topic.summary)")
                lines.append(
                    topic.index.isEmpty
                        ? "  (no pages)" : topic.index.split(separator: "\n").map { "  " + $0 }.joined(separator: "\n"))
                if !topic.memory.isEmpty { lines.append("  Memory: \(topic.memory.count) entries") }
            }
            for document in context.documents { lines.append("Document: \(document)") }
        }
        if scope.readsAll {
            let shown = Set(contexts.flatMap(\.knowledge))
            let others = snapshot.topics.filter { !shown.contains($0.id) }
            if !others.isEmpty {
                lines.append("\nKnowledge topics in no context above (read them with context_read too):")
                lines += others.map { "- \($0.title): \($0.summary)" }
            }
        }
        return lines.joined(separator: "\n")
    }

    func contextRead(_ arguments: [String: JSONValue], scope: CommandScope) async throws -> String {
        let snapshot = await store.current
        let contexts = scope.readsAll ? snapshot.contexts : try await readableContexts(scope).contexts
        switch arguments.text("kind") {
        case "context":
            guard let name = arguments.text("name") else { throw CommandError.missing("name") }
            guard let context = contexts.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
                throw scope.readsAll
                    ? CommandError.notFound("context \(name)") : CommandError.notInScope("context \(name)")
            }
            return context.body
        case "page", "memory":
            let allowed = scope.readsAll ? Set(snapshot.topics.map(\.id)) : Set(contexts.flatMap(\.knowledge))
            return try readKnowledge(arguments, allowed: allowed, topics: snapshot.topics)
        default:
            throw CommandError.missing("kind (context, page or memory)")
        }
    }

    func readKnowledge(_ arguments: [String: JSONValue], allowed: Set<ItemID>, topics: [KnowledgeTopic]) throws
        -> String
    {
        guard let topicName = arguments.text("topic"), let page = arguments.text("page") else {
            throw CommandError.missing("topic and page")
        }
        guard let topic = topics.first(where: { $0.title.caseInsensitiveCompare(topicName) == .orderedSame }) else {
            throw CommandError.notFound("topic \(topicName)")
        }
        guard allowed.contains(topic.id) else { throw CommandError.notInScope("topic \(topicName)") }
        if arguments.text("kind") == "memory" {
            guard let entry = topic.memory.first(where: { $0.fileName == page }) else {
                throw CommandError.notFound(page)
            }
            return "\(entry.summary)\n\n\(entry.body)"
        }
        guard
            let found = topic.pages.first(where: {
                $0.fileName == page || $0.title.caseInsensitiveCompare(page) == .orderedSame
            })
        else { throw CommandError.notFound(page) }
        return "# \(found.title)\n\n\(found.body)"
    }

    func knowledgeSearch(_ arguments: [String: JSONValue]) async throws -> String {
        guard let query = arguments.text("query") else { throw CommandError.missing("query") }
        let words = query.lowercased().split(separator: " ")
        func matches(_ text: String) -> Bool { words.allSatisfy { text.lowercased().contains($0) } }
        var hits: [String] = []
        for topic in await store.current.topics {
            for page in topic.pages where matches(page.title + " " + page.summary + " " + page.body) {
                hits.append("\(topic.title) / \(page.fileName): \(page.summary)")
            }
            for entry in topic.memory where matches(entry.summary + " " + entry.body) {
                hits.append("\(topic.title) / memory \(entry.fileName): \(entry.summary)")
            }
        }
        return hits.isEmpty ? "Nothing found." : hits.prefix(30).joined(separator: "\n")
    }

    func taskAdd(_ arguments: [String: JSONValue], scope: CommandScope) async throws -> String {
        guard let title = arguments.text("title") else { throw CommandError.missing("title") }
        let snapshot = await store.current
        let list =
            try arguments.text("list").map { try Self.list($0, in: snapshot) }
            ?? scope.taskID.flatMap(snapshot.listRef(of:)) ?? .inbox
        let context = try arguments.text("context").map { try Self.context($0, in: snapshot) }
        let notes = arguments.text("notes") ?? ""
        let configure: (inout TaskItem) -> Void = { task in
            task.body = notes
            if let context { task.contexts = task.contexts.adding(context.id) }
        }
        if let key = arguments.text("source_key") {
            let added = try await store.addTask(
                title: title, to: list, source: TaskSource(key: key, url: arguments.text("source_url")),
                configure: configure)
            return added.existed
                ? "Exists already: \(added.task.title) (\(added.task.id))"
                : "Added: \(added.task.title) (\(added.task.id))"
        }
        let task = try await store.addTask(title: title, to: list, configure: configure)
        return "Added: \(task.title) (\(task.id))"
    }

    func taskNote(_ arguments: [String: JSONValue], scope: CommandScope) async throws -> String {
        let task = try await scopedTask(scope)
        let steps = arguments["steps"]?.array?.compactMap(\.string) ?? []
        let text = arguments.text("text")
        guard !steps.isEmpty || text != nil else { throw CommandError.missing("text or steps") }
        if !steps.isEmpty {
            try await store.appendToStatus(
                hostID: scope.hostID, taskID: task.id, heading: "Proposed steps",
                text: steps.map { "- [ ] " + $0 }.joined(separator: "\n"))
        }
        if let text {
            try await store.appendToStatus(hostID: scope.hostID, taskID: task.id, heading: "Notes", text: text)
        }
        return "Proposed. The user sees it with the AI accent and decides."
    }

    func statusValue(_ key: String, _ value: String?, _ argument: String, _ scope: CommandScope) async throws -> String
    {
        let task = try await scopedTask(scope)
        guard let value else { throw CommandError.missing(argument) }
        try await store.setStatusValue(hostID: scope.hostID, taskID: task.id, key: key, value: value)
        return "Linked."
    }

    func taskEstimate(_ arguments: [String: JSONValue], scope: CommandScope) async throws -> String {
        let task = try await scopedTask(scope)
        guard let text = arguments.text("estimate"), let effort = Effort(text) else {
            throw CommandError.missing("estimate like 2h")
        }
        try await store.setStatusValue(
            hostID: scope.hostID, taskID: task.id, key: "proposed-estimate", value: effort.text)
        return "Proposed \(effort.text)."
    }

    func knowledgePropose(_ arguments: [String: JSONValue], scope: CommandScope) async throws -> String {
        guard let topicName = arguments.text("topic"), let kind = arguments.text("kind"),
            let text = arguments.text("text")
        else {
            throw CommandError.missing("topic, kind and text")
        }
        guard ["page", "change", "memory"].contains(kind) else {
            throw CommandError.missing("kind page, change or memory")
        }
        guard
            let topic = await store.current.topics.first(where: {
                $0.title.caseInsensitiveCompare(topicName) == .orderedSame
            })
        else {
            throw CommandError.notFound("topic \(topicName)")
        }
        let proposal = KnowledgeProposal(
            topicID: topic.id, kind: kind, title: arguments.text("title") ?? "", summary: arguments.text("summary"),
            text: text,
            source: scope.taskID)
        try await store.writeKnowledgeProposal(proposal, hostID: scope.hostID)
        return "Proposed to the user."
    }

    func askUser(_ arguments: [String: JSONValue], scope: CommandScope) async throws -> String {
        let task = try await scopedTask(scope)
        guard let question = arguments.text("question") else { throw CommandError.missing("question") }
        try await store.setStatusValue(hostID: scope.hostID, taskID: task.id, key: "question", value: question)
        try await store.setStatusValue(
            hostID: scope.hostID, taskID: task.id, key: "state", value: SessionState.needsYou.rawValue)
        await onAsk(task.id, question)
        return "Asked. The answer comes as your next prompt."
    }

    func automationGet(_ scope: CommandScope) async throws -> String {
        guard let id = scope.automationID else { throw CommandError.notInScope("this is not an automation run") }
        let state = await store.automationState(hostID: scope.hostID, automationID: id)
        return state.isEmpty
            ? "No state yet."
            : state.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "\n")
    }

    func automationSet(_ arguments: [String: JSONValue], scope: CommandScope) async throws -> String {
        guard let id = scope.automationID else { throw CommandError.notInScope("this is not an automation run") }
        guard let key = arguments.text("key"), let value = arguments.text("value") else {
            throw CommandError.missing("key and value")
        }
        try await store.setAutomationState(hostID: scope.hostID, automationID: id, key: key, value: value)
        return "Saved."
    }
}
