import Foundation

/// What connects Claude Code sessions started outside Mina to it (`specs/architecture.md` §6): Mina's MCP server
/// (`mina mcp`) in the user's Claude Code configuration, and three skills that use it. Pure: the arguments and files;
/// the app runs and writes them when the user asks.
public enum ClaudeConnection {
    public static let serverName = "mina"

    /// `claude mcp add` for Mina's server, for every project of the user. The server reads this data folder and acts
    /// as this host.
    public static func addArguments(cli: URL, dataRoot: URL, hostID: String) -> [String] {
        [
            // --env takes any number of values: another option must follow it, or the name is read as one.
            "mcp", "add", "--env", "MINA_HOST_ID=\(hostID)", "--scope", "user", "--transport", "stdio", serverName,
            "--", cli.path, "mcp", "--data-root=\(dataRoot.path)",
        ]
    }

    public static var removeArguments: [String] { ["mcp", "remove", "--scope", "user", serverName] }

    /// Whether Claude Code's user configuration (`~/.claude.json`) has Mina's server.
    public static func isRegistered(configuration: Data?) -> Bool {
        guard let configuration,
            let object = try? JSONSerialization.jsonObject(with: configuration) as? [String: Any],
            let servers = object["mcpServers"] as? [String: Any]
        else { return false }
        return servers[serverName] != nil
    }

    /// The skills, by folder name under `~/.claude/skills/`.
    public static let skills: [(name: String, text: String)] = [
        ("mina-start", start), ("mina-link", link), ("mina-task", task),
    ]

    // Skills are prose read by Claude; their lines are kept whole.
    // swiftlint:disable line_length
    static let start = """
        ---
        name: mina-start
        description: Start a Mina task for what this Claude Code session is about, with a Mina context and list if named, and link the session to it, so Mina shows the session with the task and its context is at hand. Use when the user runs /mina-start or asks to track this session in Mina.
        argument-hint: "[what this is about] [context: name] [list: name]"
        allowed-tools: mcp__mina__task_start mcp__mina__mina_overview mcp__mina__context_index mcp__mina__context_read
        ---
        Link this session to a new task in Mina.

        Arguments: $ARGUMENTS

        1. Work out a short task title (imperative, at most 8 words) from the arguments, else from the conversation so far. A context or list the user named (for example "context: Checkout") goes into `context` and `list`; when a name is unclear, call `mina_overview` and pick the matching one, or ask.
        2. Call `task_start` with the title, the context and list if any, and as `notes` one or two sentences on what this session is about.
        3. The result contains the task and its context (notes, repositories, knowledge index). Use it from now on; read more with `context_index` and `context_read` when you need it.
        4. Confirm in one line: the task's title and context.
        """

    static let link = """
        ---
        name: mina-link
        description: Link this Claude Code session to an existing Mina task, found by its id or words of its title, so Mina shows the session with the task and its context is at hand. Use when the user runs /mina-link or says this session belongs to a Mina task.
        argument-hint: "[task id or words of its title]"
        allowed-tools: mcp__mina__session_link mcp__mina__task_find mcp__mina__context_index mcp__mina__context_read
        ---
        Link this session to a task in Mina.

        Task: $ARGUMENTS

        1. Call `session_link` with the task's id or words of its title. If no task or several match, call `task_find` with fewer words, show the user the candidates (title and list) and let them pick, then link the chosen id.
        2. The result contains the task and its context. Use it from now on; read more with `context_index` and `context_read` when you need it.
        3. Confirm in one line: which task.
        """

    static let task = """
        ---
        name: mina-task
        description: Turn a conclusion, finding or follow-up of this Claude Code session into a new task in Mina, with the conclusion and its sources in the task's notes and a Mina context and list if named. Use when the user runs /mina-task or asks to keep something from this session as a Mina task.
        argument-hint: "[what to keep] [context: name] [list: name]"
        allowed-tools: mcp__mina__task_add mcp__mina__mina_overview
        ---
        Add a task to Mina from this session.

        What to keep: $ARGUMENTS

        1. Find what the user means: the conclusion, finding or follow-up from the conversation (the arguments say which; without them, the latest conclusion).
        2. Title: what to do, imperative, at most 10 words.
        3. Notes (Markdown): the conclusion in a few sentences, the key facts and decisions, links and file paths it rests on, and a last line "From a Claude Code session in <this folder>". Steps the user will tick go as `- [ ] step` lines.
        4. A context or list the user named goes into `context` and `list`; when a name is unclear, call `mina_overview` and pick, or ask. Without a list the task goes into this session's task's list, else the Inbox.
        5. Call `task_add` and confirm in one line with the task's title and where it went.
        """
    // swiftlint:enable line_length
}
