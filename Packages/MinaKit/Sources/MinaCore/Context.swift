import Foundation

/// A named context (`specs/file_formats.md` §6): what a session should know, work on and run on.
public struct ContextItem: Identifiable, Hashable, Sendable {
    public var id: ItemID
    public var name: String
    /// The host its tasks run on.
    public var host: String?
    /// The context and its lists stay on its host.
    public var local: Bool
    public var run: RunSettings
    public var repositories: [RepositoryRef]
    /// Knowledge topic ids.
    public var knowledge: [ItemID]
    /// Paths of documents on the context's host; only referenced.
    public var documents: [String]
    /// Notes given to every session of the context.
    public var body: String

    public init(
        id: ItemID = .random(), name: String, host: String? = nil, local: Bool = false,
        run: RunSettings = RunSettings(),
        repositories: [RepositoryRef] = [], knowledge: [ItemID] = [], documents: [String] = [], body: String = ""
    ) {
        self.id = id
        self.name = name
        self.host = host
        self.local = local
        self.run = run
        self.repositories = repositories
        self.knowledge = knowledge
        self.documents = documents
        self.body = body
    }

    /// The repository sessions get their worktree from.
    public var workingRepository: RepositoryRef? { repositories.first(where: \.working) }
}

/// What tasks of a context may do when they run.
public struct RunSettings: Hashable, Sendable {
    public var allowed: Bool
    /// Allowed tools in Claude Code's permission rule syntax.
    public var tools: [String]
    /// MCP servers by the names the host lists.
    public var mcp: [String]
    public var limitMinutes: Int?

    public init(allowed: Bool = false, tools: [String] = [], mcp: [String] = [], limitMinutes: Int? = nil) {
        self.allowed = allowed
        self.tools = tools
        self.mcp = mcp
        self.limitMinutes = limitMinutes
    }
}

/// A repository of a context: on GitHub (each host maps it to its own clone) or a local path.
public struct RepositoryRef: Hashable, Sendable, Identifiable {
    public var github: String?
    public var path: String?
    public var working: Bool

    public init(github: String? = nil, path: String? = nil, working: Bool = false) {
        self.github = github
        self.path = path
        self.working = working
    }

    public var id: String { github.map { "gh:" + $0 } ?? "path:" + (path ?? "") }

    /// `owner/repo` or the folder name.
    public var displayName: String {
        github ?? path.map { ($0 as NSString).lastPathComponent } ?? "?"
    }
}

/// Where an effective context comes from (`specs/projectidea.md` §5.2: settings → group → list → task).
public enum ContextOrigin: Int, Hashable, Sendable, Comparable {
    case personal, group, list, task

    public var label: String {
        switch self {
        case .personal: String(localized: "from Settings", comment: "Origin of an inherited setting")
        case .group: String(localized: "from group", comment: "Origin of an inherited context")
        case .list: String(localized: "from list", comment: "Origin of an inherited context")
        case .task: String(localized: "own", comment: "Origin of a context: set on the task itself")
        }
    }

    public static func < (lhs: ContextOrigin, rhs: ContextOrigin) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Context ids added and removed at one level of the inheritance.
public struct ContextChoice: Hashable, Sendable {
    public var added: [ItemID]
    public var removed: [ItemID]

    public init(added: [ItemID] = [], removed: [ItemID] = []) {
        self.added = added
        self.removed = removed
    }

    public var isEmpty: Bool { added.isEmpty && removed.isEmpty }

    /// Adds a context at this level: undoes a removal here, else adds it.
    public func adding(_ id: ItemID) -> ContextChoice {
        var choice = self
        if choice.removed.contains(id) {
            choice.removed.removeAll { $0 == id }
        } else if !choice.added.contains(id) {
            choice.added.append(id)
        }
        return choice
    }

    /// Removes a context at this level: drops its own addition, else records the removal of an inherited one.
    public func removing(_ id: ItemID) -> ContextChoice {
        var choice = self
        if choice.added.contains(id) {
            choice.added.removeAll { $0 == id }
        } else if !choice.removed.contains(id) {
            choice.removed.append(id)
        }
        return choice
    }
}

/// Resolves the effective contexts of a task through settings → group → list → task.
public enum ContextResolver {
    public struct Effective: Hashable, Sendable {
        public var id: ItemID
        public var origin: ContextOrigin

        public init(id: ItemID, origin: ContextOrigin) {
            self.id = id
            self.origin = origin
        }
    }

    /// The contexts in effect, in order, each with the level it comes from. A level removes inherited ones.
    public static func resolve(personal: [ItemID], group: ContextChoice?, list: ContextChoice?, task: ContextChoice?)
        -> [Effective]
    {
        var result: [Effective] = personal.map { Effective(id: $0, origin: .personal) }
        for (choice, origin) in [(group, ContextOrigin.group), (list, .list), (task, .task)] {
            guard let choice else { continue }
            result.removeAll { choice.removed.contains($0.id) }
            for id in choice.added where !result.contains(where: { $0.id == id }) {
                result.append(Effective(id: id, origin: origin))
            }
        }
        return result
    }

    /// The host of a set of effective contexts: the lowest level that names one wins. `conflict` lists the hosts
    /// when contexts on that same level name different ones (the user is asked which applies).
    public static func host(of effective: [Effective], contexts: [ItemID: ContextItem]) -> (
        host: String?, conflict: [String]
    ) {
        for origin in [ContextOrigin.task, .list, .group, .personal] {
            let hosts = Set(effective.filter { $0.origin == origin }.compactMap { contexts[$0.id]?.host })
            if hosts.count == 1 { return (hosts.first, []) }
            if hosts.count > 1 { return (nil, hosts.sorted()) }
        }
        return (nil, [])
    }

    /// The host that picks up a task marked to run (product rule 4): the effective host, `allowed` when one of the
    /// contexts naming it allows running. Nil when no context names a host or contexts disagree.
    public static func runHost(of effective: [Effective], contexts: [ItemID: ContextItem]) -> (
        host: String, allowed: Bool
    )? {
        guard let host = host(of: effective, contexts: contexts).host else { return nil }
        let allowed = effective.contains { contexts[$0.id]?.host == host && contexts[$0.id]?.run.allowed == true }
        return (host, allowed)
    }
}
