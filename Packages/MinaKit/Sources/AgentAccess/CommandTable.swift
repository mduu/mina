import Foundation
import MinaCore
import MinaStore

/// What a caller may read and write (`specs/architecture.md` §6): a session's token maps to its task and host.
public struct CommandScope: Sendable, Equatable {
    public var taskID: ItemID?
    public var hostID: String
    public var automationID: ItemID?
    /// For a session started outside Mina (`mina mcp`): Claude Code's session id and the folder it runs in, so the
    /// session can link itself to a task.
    public var agentSessionID: String?
    public var directory: String?

    public init(
        taskID: ItemID?, hostID: String, automationID: ItemID? = nil, agentSessionID: String? = nil,
        directory: String? = nil
    ) {
        self.taskID = taskID
        self.hostID = hostID
        self.automationID = automationID
        self.agentSessionID = agentSessionID
        self.directory = directory
    }
}

/// A tool as agents see it.
public struct CommandDescriptor: Sendable, Equatable {
    public var name: String
    public var description: String
    public var inputSchema: JSONValue
}

public enum CommandError: Error, Equatable, CustomStringConvertible {
    case unknownCommand(String)
    case missing(String)
    case notInScope(String)
    case notFound(String)

    public var description: String {
        switch self {
        case .unknownCommand(let name): "Unknown command \(name)."
        case .missing(let argument): "Missing argument \(argument)."
        case .notInScope(let what): "Not allowed in this session: \(what)."
        case .notFound(let what): "Not found: \(what)."
        }
    }
}

/// The one command table for the MCP server and the CLI: each command is implemented once, on the store.
public struct CommandTable: Sendable {
    let store: ContainerStore
    /// Called when an agent asks the user a question (the app shows it in *Needs you* and notifies).
    let onAsk: @Sendable (ItemID, String) async -> Void
    /// The meetings of a period, for `plan_read` (the app reads them from the calendar).
    let meetings: @Sendable (Date, Date) async -> [CalendarEvent]

    public init(
        store: ContainerStore, onAsk: @escaping @Sendable (ItemID, String) async -> Void = { _, _ in },
        meetings: @escaping @Sendable (Date, Date) async -> [CalendarEvent] = { _, _ in [] }
    ) {
        self.store = store
        self.onAsk = onAsk
        self.meetings = meetings
    }

    // Tool descriptions are prose read by agents; they are kept whole rather than broken at 140 columns.
    // swiftlint:disable line_length
    public static let descriptors: [CommandDescriptor] = [
        CommandDescriptor(
            name: "context_index",
            description:
                "The index of this task's context: contexts, repositories, notes, knowledge topics with their page index, documents. Read this first; then read only what you need.",
            inputSchema: Schema.object([:])),
        CommandDescriptor(
            name: "context_read",
            description:
                "Read one item of the context: a context's notes (kind 'context', name), a knowledge page (kind 'page', topic, page) or memory entry (kind 'memory', topic, page).",
            inputSchema: Schema.object(
                [
                    "kind": ("string", "context, page or memory"), "name": ("string", "Context name"),
                    "topic": ("string", "Topic title"),
                    "page": ("string", "Page or memory file name"),
                ], required: ["kind"])),
        CommandDescriptor(
            name: "knowledge_search",
            description: "Search all knowledge pages and memory by words; returns topic, page and summary.",
            inputSchema: Schema.object(["query": ("string", "Words to search for")], required: ["query"])),
        CommandDescriptor(
            name: "mina_overview",
            description: "Mina's lists and contexts by name, to pick a list or context for task_start or task_add.",
            inputSchema: Schema.object([:])),
        CommandDescriptor(
            name: "task_find",
            description: "Find open tasks by words of their title; returns id, title and list.",
            inputSchema: Schema.object(["query": ("string", "Words of the title")], required: ["query"])),
        CommandDescriptor(
            name: "session_link",
            description:
                "Link this Claude Code session (started outside Mina) to an existing task, by its id or words of its title. Mina then shows the session with the task, and Mina's other tools work on it. Returns the task with its context.",
            inputSchema: Schema.object(["task": ("string", "Task id or words of its title")], required: ["task"])),
        CommandDescriptor(
            name: "task_start",
            description:
                "Add a task for what this session (started outside Mina) works on, optionally with a context and list by name, and link the session to it. Returns the task with its context.",
            inputSchema: Schema.object(
                [
                    "title": ("string", "Title"), "notes": ("string", "Markdown notes"),
                    "context": ("string", "Context name (mina_overview)"),
                    "list": ("string", "List name, else the Inbox"),
                ], required: ["title"])),
        CommandDescriptor(
            name: "task_add",
            description:
                "Add a new task (to the given list, else this task's list, else the Inbox), optionally with a context by name and notes, e.g. a conclusion of this session. With source_key, adding the same outside item again returns the existing task.",
            inputSchema: Schema.object(
                [
                    "title": ("string", "Title"), "notes": ("string", "Markdown notes"),
                    "context": ("string", "Context name (mina_overview)"), "list": ("string", "List name"),
                    "source_key": ("string", "Unique key of the outside item, e.g. teams:<team>/<channel>/<message>"),
                    "source_url": ("string", "Link to the outside item"),
                ], required: ["title"])),
        CommandDescriptor(
            name: "task_note",
            description:
                "Propose notes and/or steps for this task. They show with the AI accent until the user accepts them.",
            inputSchema: Schema.object(["text": ("string", "Markdown notes"), "steps": ("string[]", "Proposed steps")])),
        CommandDescriptor(
            name: "task_link", description: "Link a pull request (or other URL) to this task.",
            inputSchema: Schema.object(["url": ("string", "The URL")], required: ["url"])),
        CommandDescriptor(
            name: "task_estimate",
            description: "Propose an effort estimate for this task, for the user and Claude together: 30m, 2h, 1d.",
            inputSchema: Schema.object(["estimate": ("string", "Duration like 2h")], required: ["estimate"])),
        CommandDescriptor(
            name: "knowledge_propose",
            description:
                "Propose knowledge: a new page, a change of a page, or a memory entry (a decision or insight with its source). The user accepts or dismisses it.",
            inputSchema: Schema.object(
                [
                    "topic": ("string", "Topic title"), "kind": ("string", "page, change or memory"),
                    "title": ("string", "Page title or memory headline"),
                    "summary": ("string", "One line"), "text": ("string", "Markdown"),
                ], required: ["topic", "kind", "text"])),
        CommandDescriptor(
            name: "ask_user",
            description:
                "Ask the user a question. It shows in Needs you and as a notification. "
                + "For automations without a terminal the only way to ask.",
            inputSchema: Schema.object(["question": ("string", "The question")], required: ["question"])),
        CommandDescriptor(
            name: "plan_read",
            description:
                "The tasks of today or this week with their dates and estimates, plus the meetings of that period.",
            inputSchema: Schema.object(["range": ("string", "today or week")])),
        CommandDescriptor(
            name: "automation_state_get",
            description: "Read this automation's saved state (for example the last message seen).",
            inputSchema: Schema.object([:])),
        CommandDescriptor(
            name: "automation_state_set", description: "Save a value of this automation's state for its next run.",
            inputSchema: Schema.object(
                ["key": ("string", "Key"), "value": ("string", "Value")], required: ["key", "value"])),
    ]

    // swiftlint:enable line_length

    /// Commands after which the session works on another task: `session_link` and `task_start`.
    public static let linkingCommands: Set<String> = ["session_link", "task_start"]

    /// Runs a linking command and returns its text and the task the session now works on.
    public func callLinking(_ name: String, arguments: [String: JSONValue], scope: CommandScope) async throws
        -> (text: String, task: ItemID)
    {
        name == "task_start"
            ? try await taskStart(arguments, scope: scope) : try await sessionLink(arguments, scope: scope)
    }

    /// Runs a command and returns its text result.
    public func call(_ name: String, arguments: [String: JSONValue], scope: CommandScope) async throws -> String {
        guard let handler = Self.handlers[name] else { throw CommandError.unknownCommand(name) }
        return try await handler(self, arguments, scope)
    }

    private typealias Handler = @Sendable (CommandTable, [String: JSONValue], CommandScope) async throws -> String

    private static let handlers: [String: Handler] = [
        "context_index": { table, _, scope in try await table.contextIndex(scope) },
        "context_read": { table, arguments, scope in try await table.contextRead(arguments, scope: scope) },
        "knowledge_search": { table, arguments, _ in try await table.knowledgeSearch(arguments) },
        "mina_overview": { table, _, _ in await table.overview() },
        "task_find": { table, arguments, _ in try await table.taskFind(arguments) },
        "session_link": { table, arguments, scope in try await table.sessionLink(arguments, scope: scope).0 },
        "task_start": { table, arguments, scope in try await table.taskStart(arguments, scope: scope).0 },
        "task_add": { table, arguments, scope in try await table.taskAdd(arguments, scope: scope) },
        "task_note": { table, arguments, scope in try await table.taskNote(arguments, scope: scope) },
        "task_link": { table, arguments, scope in
            try await table.statusValue("pull-request", arguments.text("url"), "url", scope)
        },
        "task_estimate": { table, arguments, scope in try await table.taskEstimate(arguments, scope: scope) },
        "knowledge_propose": { table, arguments, scope in try await table.knowledgePropose(arguments, scope: scope) },
        "ask_user": { table, arguments, scope in try await table.askUser(arguments, scope: scope) },
        "plan_read": { table, arguments, _ in try await table.planRead(arguments) },
        "automation_state_get": { table, _, scope in try await table.automationGet(scope) },
        "automation_state_set": { table, arguments, scope in try await table.automationSet(arguments, scope: scope) },
    ]
}
