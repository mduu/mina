import Foundation
import MinaCore
import OSLog
import Observation
import Platform

/// How a session's process is started: what the terminal runs (`specs/architecture.md` §5).
public struct SessionLaunch: Sendable, Equatable {
    public var executable: String
    public var arguments: [String]
    public var environment: [String: String]
    public var directory: URL
}

/// Sessions Mina started, their states from Claude Code's hooks, and their persistence across launches
/// (`specs/session_host.md` §2). One observer for all sessions: hook logs are watched with FSEvents, no polling.
@MainActor @Observable
public final class SessionHub {
    public private(set) var sessions: [SessionRecord] = []
    /// Called after a session's state changed (status files, notifications).
    @ObservationIgnored public var onChange: ((SessionRecord, _ previous: SessionState?) -> Void)?

    @ObservationIgnored private let storage: URL
    @ObservationIgnored private var watcher: DirectoryWatcher?
    @ObservationIgnored private var readOffsets: [UUID: UInt64] = [:]
    @ObservationIgnored private let logger = Logger(subsystem: "com.marcduerst.mina", category: "sessions")

    public init(
        storage: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Mina/sessions", directoryHint: .isDirectory)
    ) {
        self.storage = storage
        try? FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        sessions = loadRegistry()
        // Sessions that were active when Mina quit have no process any more: they can be resumed.
        sessions = sessions.map { record in
            var record = record
            if record.state.isActive { record.state = .idle }
            return record
        }
        // Their logs are history: the registry holds the state they led to. Reading them again would move a session
        // without a process back to running or needs-you.
        for record in sessions {
            let size = (try? FileManager.default.attributesOfItem(atPath: log(for: record.id).path)[.size]) as? NSNumber
            readOffsets[record.id] = size?.uint64Value ?? 0
        }
        watcher = DirectoryWatcher(url: logs) { [weak self] _ in
            Task { @MainActor in self?.readLogs() }
        }
    }

    private var logs: URL { storage.appending(path: "hooks", directoryHint: .isDirectory) }
    private var registry: URL { storage.appending(path: "sessions.json") }

    public func log(for id: UUID) -> URL { logs.appending(path: "\(id.uuidString).jsonl") }

    public func sessions(of taskID: ItemID) -> [SessionRecord] { sessions.filter { $0.taskID == taskID } }

    /// The newest session of a task.
    public func latest(of taskID: ItemID) -> SessionRecord? { sessions(of: taskID).max { $0.started < $1.started } }

    public var active: [SessionRecord] { sessions.filter(\.state.isActive) }

    public var needingYou: [SessionRecord] { sessions.filter { $0.state == .needsYou } }

    /// What a new session needs.
    public struct Request: Sendable {
        public var taskID: ItemID
        public var directory: URL
        public var worktree: URL?
        public var prompt: String
        public var claude: String
        public var extraArguments: [String]
        /// Claude Code's session id to resume instead of starting fresh.
        public var resume: String?

        public init(
            taskID: ItemID, directory: URL, worktree: URL? = nil, prompt: String, claude: String,
            extraArguments: [String] = [],
            resume: String? = nil
        ) {
            self.taskID = taskID
            self.directory = directory
            self.worktree = worktree
            self.prompt = prompt
            self.claude = claude
            self.extraArguments = extraArguments
            self.resume = resume
        }
    }

    /// Registers a new session and returns how to start it: Claude Code with Mina's hooks and the opening prompt.
    public func begin(_ request: Request) throws -> (SessionRecord, SessionLaunch) {
        let record = SessionRecord(
            taskID: request.taskID, directory: request.directory, worktree: request.worktree, state: .claimed)
        let settings = storage.appending(path: "settings-\(record.id.uuidString).json")
        try Data(HookSettings.json(log: log(for: record.id)).utf8).write(to: settings, options: .atomic)
        var arguments = ["--settings", settings.path] + request.extraArguments
        if let resume = request.resume {
            arguments += ["--resume", resume]
        } else if !request.prompt.isEmpty {
            // `--mcp-config` takes several values: without `--` it swallows the prompt.
            arguments += ["--", request.prompt]
        }
        // Only the additions: the terminal starts from a cleaned environment (no inherited CLAUDECODE, TMUX, TERM).
        var environment: [String: String] = [:]
        environment["MINA_SESSION_ID"] = record.id.uuidString
        environment["MINA_TASK_ID"] = request.taskID.rawValue
        sessions.append(record)
        saveRegistry()
        onChange?(record, nil)
        let launch = SessionLaunch(
            executable: request.claude, arguments: arguments, environment: environment, directory: request.directory)
        return (record, launch)
    }

    /// The terminal process ended.
    public func ended(_ id: UUID, exitCode: Int32) {
        update(id) { record in
            if record.state != .limited { record.state = exitCode == 0 || record.state == .done ? .done : .failed }
        }
    }

    /// Marks a session stopped by the user.
    public func stopped(_ id: UUID) {
        update(id) { $0.state = .done }
    }

    /// Forgets a session (its worktree stays; cleanup follows its own rules).
    public func remove(_ id: UUID) {
        sessions.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: log(for: id))
        try? FileManager.default.removeItem(at: storage.appending(path: "settings-\(id.uuidString).json"))
        saveRegistry()
    }

    /// Reads new lines of every log and applies them (called by the watcher, and once at start).
    public func readLogs() {
        for record in sessions {
            let file = log(for: record.id)
            guard let handle = try? FileHandle(forReadingFrom: file) else { continue }
            defer { try? handle.close() }
            let offset = readOffsets[record.id] ?? 0
            try? handle.seek(toOffset: offset)
            let data = handle.readDataToEndOfFile()
            guard !data.isEmpty else { continue }
            let text = String(decoding: data, as: UTF8.self)
            // Only complete lines; a partial last line is read next time.
            guard let lastNewline = text.lastIndex(of: "\n") else { continue }
            let complete = text[..<lastNewline]
            readOffsets[record.id] = offset + UInt64(complete.utf8.count + 1)
            let events = complete.split(separator: "\n").compactMap { HookEvent(logLine: String($0)) }
            guard !events.isEmpty else { continue }
            update(record.id) { record in
                for event in events { record = SessionStateMachine.apply(event, to: record) }
            }
        }
    }

    private func update(_ id: UUID, _ change: (inout SessionRecord) -> Void) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        let previous = sessions[index].state
        var record = sessions[index]
        change(&record)
        guard record != sessions[index] else { return }
        sessions[index] = record
        saveRegistry()
        onChange?(record, previous)
    }

    private func loadRegistry() -> [SessionRecord] {
        guard let data = try? Data(contentsOf: registry) else { return [] }
        do {
            return try JSONDecoder().decode([SessionRecord].self, from: data)
        } catch {
            logger.error("Session registry unreadable: \(String(describing: error), privacy: .public)")
            return []
        }
    }

    private func saveRegistry() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(sessions).write(to: registry, options: .atomic)
        } catch {
            logger.error("Session registry not saved: \(String(describing: error), privacy: .public)")
        }
    }
}
