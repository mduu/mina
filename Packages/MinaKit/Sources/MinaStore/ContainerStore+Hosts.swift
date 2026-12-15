import Foundation
import MinaCore

/// The state of a task on a host, as that host wrote it (`hosts/<id>/status/<task>.md`, `specs/file_formats.md` §9).
public struct HostStatus: Hashable, Sendable {
    public var taskID: ItemID
    public var hostID: String
    public var state: SessionState
    public var updated: Date
    public var session: String?
    /// The Remote Control session id, while the session is connected (`RemoteSession.url`).
    public var remoteSession: String?
    public var question: String?
    /// What agents added (the body): proposed steps and notes, shown with the AI accent.
    public var body: String = ""
    public var pullRequest: String?
    public var proposedEstimate: String?
    /// A Claude Code session started outside Mina and linked to the task (`/mina-link`, `/mina-start`): Mina does
    /// not run it, but can resume it in this folder.
    public var external = false
    public var directory: String?

    public init(
        taskID: ItemID, hostID: String, state: SessionState, updated: Date, session: String? = nil,
        question: String? = nil
    ) {
        self.taskID = taskID
        self.hostID = hostID
        self.state = state
        self.updated = updated
        self.session = session
        self.question = question
    }
}

/// A Mac running Mina, from its own `hosts/<id>/host.md` (`specs/file_formats.md` §9).
public struct HostInfo: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var lastSeen: Date?
    public var agents: [String]
    public var maxSessions: Int?
    public var mcp: [String]

    public init(
        id: String, name: String, lastSeen: Date? = nil, agents: [String] = [], maxSessions: Int? = nil,
        mcp: [String] = []
    ) {
        self.id = id
        self.name = name
        self.lastSeen = lastSeen
        self.agents = agents
        self.maxSessions = maxSessions
        self.mcp = mcp
    }

    /// Seen within the last 15 minutes (hosts write their file every few minutes, not every second).
    public func isOnline(now: Date = Date()) -> Bool {
        lastSeen.map { now.timeIntervalSince($0) < 15 * 60 } ?? false
    }
}

extension ContainerStore {

    /// Writes this host's file (`hosts/<id>/host.md`): name and last seen. Only this host writes it.
    public func writeHost(id: String, name: String, agents: [String] = []) throws {
        let file = layout.hostFile(id)
        var document =
            documents[file] ?? (try? MarkdownDocument(parsing: String(decoding: fileSystem.read(file), as: UTF8.self)))
            ?? MarkdownDocument()
        document.set("id", id)
        document.set("name", name)
        document.set("last-seen", plain: DateValue.moment(Self.now()).text())
        document.set("agents", strings: agents)
        try write(document, to: file)
    }

    /// Reads every host's `host.md`.
    func loadHosts(into next: inout Snapshot) throws {
        for folder in try fileSystem.contents(of: layout.hosts) where fileSystem.isDirectory(folder) {
            let id = folder.lastPathComponent
            let file = layout.hostFile(id)
            guard fileSystem.exists(file), let document = read(file, into: &next) else { continue }
            next.hosts.append(
                HostInfo(
                    id: id, name: document.string("name") ?? id,
                    lastSeen: document.string("last-seen").flatMap(DateValue.init)?.date(),
                    agents: document.strings("agents"),
                    maxSessions: document.int("max-sessions"), mcp: document.strings("mcp")))
        }
        next.hosts.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Writes the state of a task on this host. Only this host writes its folder; the body (agents' proposals) stays.
    public func writeStatus(hostID: String, record: SessionRecord, title: String? = nil) throws {
        let file = layout.statusFile(hostID, record.taskID)
        var document =
            documents[file] ?? (try? MarkdownDocument(parsing: String(decoding: fileSystem.read(file), as: UTF8.self)))
            ?? MarkdownDocument()
        document.set("task", record.taskID.rawValue)
        document.set("state", record.state.rawValue)
        document.set("updated", plain: DateValue.moment(record.updated).text())
        document.set("session", record.agentSessionID)
        document.set("remote-session", record.remoteSessionID)
        document.set("question", record.question)
        document.set("title", title)
        document.set("external", bool: nil)
        document.set("directory", nil)
        if !Self.onlyFreshened(document, from: documents[file], within: 60) { try write(document, to: file) }
        snapshot.statuses[record.taskID] = HostStatus(
            taskID: record.taskID, hostID: hostID, state: record.state, updated: record.updated,
            session: record.agentSessionID,
            question: record.question)
        snapshot.statuses[record.taskID]?.remoteSession = record.remoteSessionID
    }

    /// Links a Claude Code session started outside Mina to a task on this host: its status names the session and its
    /// folder, so Mina shows it with the task and can resume it.
    public func linkExternalSession(hostID: String, taskID: ItemID, session: String, directory: String, title: String?)
        throws
    {
        var record = SessionRecord(taskID: taskID, agentSessionID: session, directory: URL(filePath: directory))
        record.state = .running
        try writeStatus(hostID: hostID, record: record, title: title)
        let file = layout.statusFile(hostID, taskID)
        var document = documents[file] ?? MarkdownDocument()
        document.set("external", bool: true)
        document.set("directory", directory)
        try write(document, to: file)
        snapshot.statuses[taskID]?.external = true
        snapshot.statuses[taskID]?.directory = directory
    }

    /// Reads the status files of every host: the newest state per task wins.
    func loadStatuses(into next: inout Snapshot) throws {
        for host in try fileSystem.contents(of: layout.hosts) where fileSystem.isDirectory(host) {
            let hostID = host.lastPathComponent
            for file in try markdownFiles(in: layout.statusFolder(hostID)) {
                guard let document = read(file, into: &next), let taskID = document.string("task").flatMap(ItemID.init),
                    let state = document.string("state").flatMap(SessionState.init(rawValue:))
                else { continue }
                var status = HostStatus(
                    taskID: taskID, hostID: hostID, state: state,
                    updated: document.string("updated").flatMap(DateValue.init)?.date() ?? .distantPast,
                    session: document.string("session"), question: document.string("question"))
                status.body = document.body
                status.remoteSession = document.string("remote-session")
                status.pullRequest = document.string("pull-request")
                status.proposedEstimate = document.string("proposed-estimate")
                status.external = document.bool("external") ?? false
                status.directory = document.string("directory")
                if let existing = next.statuses[taskID], existing.updated > status.updated { continue }
                next.statuses[taskID] = status
            }
        }
    }
}

extension ContainerStore {
    /// Whether `document` differs from the one written only by an `updated` less than `seconds` newer: a session
    /// reports every tool it runs, and writing (and syncing through iCloud) its status each time would make every
    /// Mac reload; its state, question and session are written at once, its time at most once a minute.
    static func onlyFreshened(
        _ document: MarkdownDocument, from written: MarkdownDocument?, within seconds: TimeInterval
    )
        -> Bool
    {
        guard var written, let new = document.string("updated").flatMap(DateValue.init)?.date(),
            let old = written.string("updated").flatMap(DateValue.init)?.date(), new.timeIntervalSince(old) < seconds
        else { return false }
        written.set("updated", plain: document.string("updated"))
        return (try? written.serialized()) == (try? document.serialized())
    }
}
