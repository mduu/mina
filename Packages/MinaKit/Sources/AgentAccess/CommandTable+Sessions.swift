import Foundation
import MinaCore
import MinaStore

/// Commands for sessions started outside Mina (`mina mcp`): find what to work on, link the session to a task or
/// start one for it, and get the task's prompt with its contexts (`specs/architecture.md` §6).
extension CommandTable {
    func overview(_ scope: CommandScope) async -> String {
        let snapshot = await store.current
        let rules = PlanningRules()
        func count(_ list: ListRef) -> String {
            " — \(snapshot.tasks(in: list).filter(rules.isToDo).count) open"
        }
        var lines = ["Lists:", "- Inbox" + count(.inbox)]
        for list in snapshot.lists {
            let group = list.group.flatMap(snapshot.group).map { " (\($0.title))" } ?? ""
            lines.append("- \(list.title)\(group)" + count(.list(list.id)))
        }
        lines.append("Contexts:")
        for context in snapshot.contexts {
            let first = context.body.split(whereSeparator: \.isNewline).first.map { " — \($0)" } ?? ""
            lines.append("- \(context.name)\(first)")
        }
        guard scope.readsAll else { return lines.joined(separator: "\n") }
        lines.append("Knowledge topics:")
        lines += snapshot.topics.map { "- \($0.title): \($0.summary)" }
        lines.append("Automations:")
        lines += snapshot.automations.map { "- \($0.title)\($0.enabled ? "" : " (off)")" }
        lines.append(
            "This session may read all of Mina: task_list, task_read, context_read, plan_read, automation_list, "
                + "automation_read.")
        return lines.joined(separator: "\n")
    }

    func taskFind(_ arguments: [String: JSONValue]) async throws -> String {
        guard let query = arguments.text("query") else { throw CommandError.missing("query") }
        let snapshot = await store.current
        let hits = Self.openTasks(matching: query, in: snapshot)
        guard !hits.isEmpty else { return "No open task matches “\(query)”." }
        let rules = PlanningRules()
        return hits.prefix(20).map { Self.line($0, in: snapshot, rules: rules) }.joined(separator: "\n")
    }

    /// Links this session to an existing task; returns the text for the agent and the task.
    func sessionLink(_ arguments: [String: JSONValue], scope: CommandScope) async throws -> (String, ItemID) {
        guard let reference = arguments.text("task") else { throw CommandError.missing("task") }
        let snapshot = await store.current
        let task = try Self.task(reference, in: snapshot)
        return try await link(task, scope: scope, verb: "Linked to")
    }

    /// Adds a task for what this session is about (with a context and list by name) and links the session to it.
    func taskStart(_ arguments: [String: JSONValue], scope: CommandScope) async throws -> (String, ItemID) {
        guard let title = arguments.text("title") else { throw CommandError.missing("title") }
        let snapshot = await store.current
        let list = try Self.list(arguments.text("list"), in: snapshot)
        let context = try arguments.text("context").map { try Self.context($0, in: snapshot) }
        let notes = arguments.text("notes") ?? ""
        let task = try await store.addTask(title: title, to: list) { task in
            task.body = notes
            if let context { task.contexts = task.contexts.adding(context.id) }
        }
        return try await link(task, scope: scope, verb: "Started")
    }

    private func link(_ task: TaskItem, scope: CommandScope, verb: String) async throws -> (String, ItemID) {
        guard let session = scope.agentSessionID, let directory = scope.directory else {
            throw CommandError.notInScope("this session is Mina's own and belongs to its task already")
        }
        try await store.linkExternalSession(
            hostID: scope.hostID, taskID: task.id, session: session, directory: directory, title: task.title)
        let snapshot = await store.current
        let contexts = snapshot.effectiveContexts(of: task).compactMap { snapshot.context($0.id) }
        let prompt = SessionPrompt.make(task: task, contexts: contexts, topics: snapshot.topics)
        return (
            "\(verb) “\(task.title)” (\(task.id)). Mina shows this session with the task. Mina's tools now work on "
                + "this task. The task and its context:\n\n" + prompt,
            task.id
        )
    }

    // MARK: Resolving names

    static func openTasks(matching query: String, in snapshot: Snapshot) -> [TaskItem] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        return snapshot.allTasks.filter { task in
            !task.isDone && words.allSatisfy { task.title.lowercased().contains($0) }
        }
    }

    /// A task by its id or by words of its title (exactly one open task must match).
    static func task(_ reference: String, in snapshot: Snapshot) throws -> TaskItem {
        if let id = ItemID(reference), let task = snapshot.task(id) { return task }
        let hits = openTasks(matching: reference, in: snapshot)
        guard let first = hits.first else { throw CommandError.notFound("open task “\(reference)”") }
        guard hits.count == 1 else {
            throw CommandError.notFound(
                "one task for “\(reference)”: \(hits.count) match (\(hits.prefix(5).map(\.title).joined(separator: ", ")))"
            )
        }
        return first
    }

    /// A list by name (nil or "Inbox": the Inbox).
    static func list(_ name: String?, in snapshot: Snapshot) throws -> ListRef {
        guard let name, name.caseInsensitiveCompare("Inbox") != .orderedSame else { return .inbox }
        let hits = snapshot.lists.filter { $0.title.localizedCaseInsensitiveContains(name) }
        let exact = hits.first { $0.title.caseInsensitiveCompare(name) == .orderedSame }
        guard let list = exact ?? (hits.count == 1 ? hits.first : nil) else {
            throw CommandError.notFound("one list “\(name)” (mina_overview lists them)")
        }
        return .list(list.id)
    }

    static func context(_ name: String, in snapshot: Snapshot) throws -> ContextItem {
        let hits = snapshot.contexts.filter { $0.name.localizedCaseInsensitiveContains(name) }
        let exact = hits.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        guard let context = exact ?? (hits.count == 1 ? hits.first : nil) else {
            throw CommandError.notFound("one context “\(name)” (mina_overview lists them)")
        }
        return context
    }
}
