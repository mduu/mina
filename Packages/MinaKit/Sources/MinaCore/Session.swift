import Foundation

/// The state of a session or run (`specs/file_formats.md` §9, `specs/session_host.md` §3.1).
public enum SessionState: String, Sendable, Codable, CaseIterable {
    case claimed
    case running
    /// A question or an approval is open, or Claude finished its turn and waits for your reply.
    case needsYou = "needs-you"
    /// Started but has not worked yet, or ended when Mina quit and can be resumed.
    case idle
    case done
    case failed
    /// The Claude usage limit was reached; not a failure.
    case limited

    /// Whether a process may still be running.
    public var isActive: Bool { [.claimed, .running, .needsYou, .idle].contains(self) }

    public var label: String {
        switch self {
        case .claimed: String(localized: "Starting", comment: "Session state")
        case .running: String(localized: "Running", comment: "Session state")
        case .needsYou: String(localized: "Needs you", comment: "Session state")
        case .idle: String(localized: "Waiting", comment: "Session state")
        case .done: String(localized: "Done", comment: "Session state: finished")
        case .failed: String(localized: "Failed", comment: "Session state")
        case .limited: String(localized: "Limit reached", comment: "Session state: the Claude usage limit was reached")
        }
    }
}

/// A session Mina started for a task (`specs/projectidea.md` §5.4: every session has a task).
public struct SessionRecord: Identifiable, Hashable, Sendable, Codable {
    /// Mina's id of the session (also names its hook log).
    public var id: UUID
    public var taskID: ItemID
    /// Claude Code's session id, from the first hook event (for `--resume`).
    public var agentSessionID: String?
    /// The Remote Control session id, while the session is connected (see `remoteURL`).
    public var remoteSessionID: String?
    /// Where the session runs: a worktree, or the folder chosen when there is no repository.
    public var directory: URL
    /// The worktree Mina made for it, if any.
    public var worktree: URL?
    public var state: SessionState
    public var question: String?
    /// The first prompt typed into the session (a quick session's task takes its title from it).
    public var firstPrompt: String?
    public var started: Date
    public var updated: Date

    public init(
        id: UUID = UUID(), taskID: ItemID, agentSessionID: String? = nil, directory: URL, worktree: URL? = nil,
        state: SessionState = .claimed, question: String? = nil, started: Date = Date(), updated: Date = Date()
    ) {
        self.id = id
        self.taskID = taskID
        self.agentSessionID = agentSessionID
        self.directory = directory
        self.worktree = worktree
        self.state = state
        self.question = question
        self.started = started
        self.updated = updated
    }
}

/// The title of a quick session's task: the first line of its first prompt, at most 60 characters.
public enum QuickSession {
    public static let placeholderTitle = "Quick session"

    public static func title(fromPrompt prompt: String) -> String? {
        let line =
            prompt.split(whereSeparator: \.isNewline).first.map {
                $0.trimmingCharacters(in: .whitespaces)
            } ?? ""
        guard !line.isEmpty else { return nil }
        guard line.count > 60 else { return line }
        let cut = line.prefix(60)
        let word = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return word.trimmingCharacters(in: .whitespaces) + "…"
    }
}

/// The link that opens a Remote Control session on claude.ai or in the Claude app (`claude.ai/code/<id>`).
public enum RemoteSession {
    public static func url(_ id: String?) -> URL? {
        guard let id, !id.isEmpty, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }) else {
            return nil
        }
        return URL(string: "https://claude.ai/code/\(id)")
    }
}

extension ItemID: Codable {
    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let id = ItemID(text) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Invalid id \(text)"))
        }
        self = id
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// One event Claude Code reports through its hooks (`specs/architecture.md` §5.2), as `mina hook` logs it.
public struct HookEvent: Hashable, Sendable {
    public var name: String
    public var agentSessionID: String?
    /// The Remote Control session id `mina hook` found in its environment.
    public var remoteSessionID: String?
    public var message: String?
    /// What was typed (`UserPromptSubmit`).
    public var prompt: String?
    public var date: Date

    public init(
        name: String, agentSessionID: String? = nil, message: String? = nil, prompt: String? = nil, date: Date = Date()
    ) {
        self.name = name
        self.agentSessionID = agentSessionID
        self.message = message
        self.prompt = prompt
        self.date = date
    }

    /// Reads one line of a hook log: Claude Code's hook JSON as is, or wrapped as `{"date": …, "event": {…}}`
    /// (`mina hook`). Raw lines carry no date; `fallbackDate` is used.
    public init?(logLine: String, fallbackDate: Date = Date()) {
        guard let data = logLine.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        let event = object["event"] as? [String: Any] ?? object
        guard let name = event["hook_event_name"] as? String else { return nil }
        self.name = name
        agentSessionID = event["session_id"] as? String
        remoteSessionID = object["remote"] as? String
        message = event["message"] as? String
        prompt = event["prompt"] as? String
        date = (object["date"] as? Double).map(Date.init(timeIntervalSince1970:)) ?? fallbackDate
    }
}

/// How hook events move a session's state; pure, so it is tested without Claude Code.
public enum SessionStateMachine {
    public static func apply(_ event: HookEvent, to record: SessionRecord) -> SessionRecord {
        var record = carryingIDs(of: event, into: record)
        switch event.name {
        case "SessionStart":
            record.state = .idle
        case "UserPromptSubmit", "PreToolUse", "PostToolUse":
            record.state = .running
            record.question = nil
            if record.firstPrompt == nil, event.name == "UserPromptSubmit", let prompt = event.prompt {
                record.firstPrompt = prompt
            }
        case "Notification":
            if let message = event.message, isLimit(message) {
                record.state = .limited
                record.question = message
            } else {
                record.state = .needsYou
                record.question = event.message
            }
        case "Stop":
            // Claude finished its turn: the next step is yours (its answer, often a question, is in the terminal).
            if record.state != .limited {
                if record.state != .needsYou { record.question = nil }
                record.state = .needsYou
            }
        case "SessionEnd":
            record.state = record.state == .limited ? .limited : .done
        default:
            break
        }
        return record
    }

    /// The ids an event reports (Claude Code's session, the Remote Control session) and its time.
    private static func carryingIDs(of event: HookEvent, into record: SessionRecord) -> SessionRecord {
        var record = record
        record.updated = event.date
        if let id = event.agentSessionID { record.agentSessionID = id }
        if let remote = event.remoteSessionID { record.remoteSessionID = remote }
        return record
    }

    /// A message saying the usage limit was reached (to verify against Claude Code's wording, session_host §3.1).
    static func isLimit(_ message: String) -> Bool {
        let lower = message.lowercased()
        return lower.contains("usage limit") || lower.contains("limit reached") || lower.contains("rate limit")
    }
}

/// The Claude Code settings Mina passes to a session (`--settings`): hooks that report to `mina hook`.
public enum HookSettings {
    public static let events = ["SessionStart", "UserPromptSubmit", "PreToolUse", "Notification", "Stop", "SessionEnd"]

    /// The settings JSON: every event appends its JSON, as one line, to the session's log. A plain shell command, so
    /// no helper binary has to ship for it; the app reads the log (`specs/architecture.md` §5.2).
    public static func json(log: URL) -> String {
        let path = "'" + log.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let command = "{ tr -d '\\n'; printf '\\n'; } >> " + path
        var hooks: [String: Any] = [:]
        for event in events {
            hooks[event] = [["hooks": [["type": "command", "command": command]]]]
        }
        let data =
            (try? JSONSerialization.data(
                withJSONObject: ["hooks": hooks], options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]))
            ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}

/// The opening prompt of a session from its task (`specs/projectidea.md` §5.3: the context is fetched on demand).
public enum SessionPrompt {
    public static func make(task: TaskItem, contexts: [ContextItem], topics: [KnowledgeTopic]) -> String {
        make(heading: "# Task: \(task.title)", text: task.body, contexts: contexts, topics: topics)
    }

    /// The meeting a session is started from: title, time, place, who takes part (names only) and the invitation,
    /// so the agent can help prepare it or follow up on it.
    public static func meeting(_ event: CalendarEvent, calendar: Calendar = .current) -> String {
        var lines = ["## Meeting: \(event.title.isEmpty ? "Meeting" : event.title)"]
        let when =
            event.isAllDay
            ? event.start.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
            : event.start.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute()) + "–"
                + event.end.formatted(.dateTime.hour().minute())
        lines.append("When: \(when)")
        if let location = event.location, !location.isEmpty { lines.append("Where: \(location)") }
        let people = event.attendees.map { $0.name + ($0.isOrganizer ? " (organizer)" : "") + ($0.isMe ? " (me)" : "") }
        if !people.isEmpty { lines.append("Attendees: " + people.joined(separator: ", ")) }
        if let notes = event.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            lines.append("Invitation:\n" + notes)
        }
        return lines.joined(separator: "\n")
    }

    /// An automation's prompt with its contexts.
    public static func make(automation: Automation, contexts: [ContextItem], topics: [KnowledgeTopic]) -> String {
        make(heading: "# Automation: \(automation.title)", text: automation.prompt, contexts: contexts, topics: topics)
    }

    private static func make(heading: String, text: String, contexts: [ContextItem], topics: [KnowledgeTopic])
        -> String
    {
        var parts = [heading]
        let notes = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notes.isEmpty { parts.append(notes) }
        for context in contexts {
            var lines = ["## Context: \(context.name)"]
            let body = context.body.trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty { lines.append(body) }
            let repositories = context.repositories.map {
                "- " + $0.displayName + ($0.working ? " (working repository)" : "")
            }
            if !repositories.isEmpty { lines.append("Repositories:\n" + repositories.joined(separator: "\n")) }
            let contextTopics = topics.filter { context.knowledge.contains($0.id) }
            for topic in contextTopics {
                lines.append("Knowledge topic \"\(topic.title)\" — page index:\n" + topic.index)
            }
            if !context.documents.isEmpty {
                lines.append("Documents:\n" + context.documents.map { "- " + $0 }.joined(separator: "\n"))
            }
            parts.append(lines.joined(separator: "\n\n"))
        }
        return parts.joined(separator: "\n\n")
    }
}
