import Foundation
import MinaCore
import Platform

/// The one core (`AGENTS.md`): reads, indexes and writes the container's files. The app, the helper, the CLI and
/// the MCP server all go through it. Every write keeps unknown frontmatter keys and the body untouched.
public actor ContainerStore {
    public let layout: ContainerLayout
    let fileSystem: any FileSystem
    var snapshot = Snapshot()
    var documents: [URL: MarkdownDocument] = [:]
    var contextFiles: [ItemID: URL] = [:]
    var groupFiles: [ItemID: URL] = [:]
    var automationFiles: [ItemID: URL] = [:]

    public init(layout: ContainerLayout, fileSystem: any FileSystem = CoordinatedFileSystem()) {
        self.layout = layout
        self.fileSystem = fileSystem
    }

    /// The last snapshot built by `load()` or a write.
    public var current: Snapshot { snapshot }

    // MARK: Reading

    /// Creates `mina.md` and the inbox if they are missing (a new container).
    public func prepare() throws {
        if !fileSystem.exists(layout.settingsFile) {
            var settings = MarkdownDocument()
            settings.set("format", int: 1)
            settings.set("theme", "terracotta")
            settings.set("done-retention-months", int: 4)
            try write(settings, to: layout.settingsFile)
        }
        try fileSystem.createDirectory(layout.inbox)
        try fileSystem.createDirectory(layout.lists)
    }

    /// Reads every group, list and task into a new snapshot.
    @discardableResult
    public func load() throws -> Snapshot {
        var next = Snapshot()
        documents = [:]
        if fileSystem.exists(layout.settingsFile) {
            if let settings = read(layout.settingsFile, into: &next) {
                next.theme = settings.string("theme")
                next.personalContexts = settings.strings("contexts").compactMap(ItemID.init)
                next.remoteControl = settings.bool("remote-control")
                next.runRetentionDays = Self.runRetention(in: settings)
            } else {
                // Unreadable settings: keep every run rather than delete by a default the user may have changed.
                next.runRetentionDays = 0
            }
        }
        try loadContextsAndKnowledge(into: &next)
        try loadStatuses(into: &next)
        try loadHosts(into: &next)
        try loadAutomations(into: &next)
        try loadProposals(into: &next)
        for file in try markdownFiles(in: layout.groups) {
            if let document = read(file, into: &next), let group = GroupCodec.decode(document) {
                // A copy in the Finder or an iCloud conflict copy repeats the id; the first file wins.
                guard !next.groups.contains(where: { $0.id == group.id }) else {
                    next.problems[file] = String(localized: "Another group has the same id \(group.id.rawValue).")
                    continue
                }
                next.groups.append(group)
                groupFiles[group.id] = file
            }
        }
        next.groups.sort { ($0.order ?? "~", $0.title) < ($1.order ?? "~", $1.title) }
        next.tasks[.inbox] = loadTasks(in: layout.inbox, into: &next)
        for folder in try fileSystem.contents(of: layout.lists) where fileSystem.isDirectory(folder) {
            let name = folder.lastPathComponent
            let settings = layout.listSettings(name)
            guard fileSystem.exists(settings), let document = read(settings, into: &next) else { continue }
            guard let list = ListCodec.decode(document, folder: name) else {
                next.problems[settings] = String(localized: "The list has no valid id.")
                continue
            }
            guard !next.lists.contains(where: { $0.id == list.id }) else {
                next.problems[settings] = String(localized: "Another list has the same id \(list.id.rawValue).")
                continue
            }
            next.lists.append(list)
            next.tasks[.list(list.id)] = loadTasks(in: folder, into: &next)
        }
        next.lists.sort { ($0.order ?? "~", $0.title) < ($1.order ?? "~", $1.title) }
        snapshot = next
        return next
    }

    private func loadTasks(in folder: URL, into next: inout Snapshot) -> [TaskItem] {
        let files = (try? markdownFiles(in: folder)) ?? []
        var tasks: [TaskItem] = []
        for file in files where file.lastPathComponent != "_list.md" {
            guard let document = read(file, into: &next) else { continue }
            if let task = TaskCodec.decode(document) {
                if next.taskFiles[task.id] != nil {
                    next.problems[file] = String(localized: "Another file has the same id \(task.id.rawValue).")
                    continue
                }
                tasks.append(task)
                next.taskFiles[task.id] = file
            } else {
                next.problems[file] = String(localized: "The task has no valid id or title.")
            }
        }
        return tasks.sortedForList()
    }

    func read(_ file: URL, into next: inout Snapshot) -> MarkdownDocument? {
        do {
            let data = try fileSystem.read(file)
            let document = try MarkdownDocument(parsing: String(decoding: data, as: UTF8.self))
            documents[file] = document
            return document
        } catch {
            next.problems[file] = String(describing: error)
            return nil
        }
    }

    func markdownFiles(in folder: URL) throws -> [URL] {
        try fileSystem.contents(of: folder).filter { $0.pathExtension == "md" && !fileSystem.isDirectory($0) }
    }

    // MARK: Tasks

    /// Adds a task at the end of the open tasks of `list`.
    @discardableResult
    public func addTask(title: String, to list: ListRef, configure: (inout TaskItem) -> Void = { _ in }) throws
        -> TaskItem
    {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw StoreError.invalidTitle }
        let lastOrder = snapshot.tasks(in: list).filter { !$0.isDone }.compactMap(\.order).max()
        var task = TaskItem(title: title, created: Self.now(), order: FractionalIndex.between(lastOrder, nil))
        configure(&task)
        let file = try folder(for: list).appending(path: Slug.fileName(title: title, id: task.id))
        try write(TaskCodec.encode(task), to: file)
        snapshot.taskFiles[task.id] = file
        snapshot.tasks[list, default: []] = (snapshot.tasks(in: list) + [task]).sortedForList()
        return task
    }

    /// Writes the task's fields into its file; unknown keys and untouched parts stay as they are.
    public func update(_ task: TaskItem) throws {
        guard let file = snapshot.taskFiles[task.id], let list = snapshot.listRef(of: task.id) else {
            throw StoreError.notFound(task.id)
        }
        let existing = documents[file] ?? MarkdownDocument()
        try write(TaskCodec.encode(task, into: existing), to: file)
        snapshot.tasks[list] = snapshot.tasks(in: list).map { $0.id == task.id ? task : $0 }.sortedForList()
    }

    /// Ticks a task off (a recurring one moves to its next date) or reopens it.
    public func setDone(_ id: ItemID, _ isDone: Bool) throws {
        guard var task = snapshot.task(id) else { throw StoreError.notFound(id) }
        if isDone {
            task = task.completing(at: Self.now())
        } else {
            task.done = nil
        }
        try update(task)
    }

    /// Ticks or unticks a step; only that checkbox in the body changes.
    public func setStep(_ id: ItemID, line: Int, done: Bool) throws {
        guard var task = snapshot.task(id) else { throw StoreError.notFound(id) }
        task.body = Step.setting(done, line: line, in: task.body)
        try update(task)
    }

    /// Deletes the task's file.
    public func delete(_ id: ItemID) throws {
        guard let file = snapshot.taskFiles[id], let list = snapshot.listRef(of: id) else {
            throw StoreError.notFound(id)
        }
        try fileSystem.remove(file)
        documents[file] = nil
        snapshot.taskFiles[id] = nil
        snapshot.tasks[list] = snapshot.tasks(in: list).filter { $0.id != id }
    }

    /// Moves a task to another list: the file moves to that folder under the same name.
    public func move(_ id: ItemID, to target: ListRef) throws {
        guard var task = snapshot.task(id), let file = snapshot.taskFiles[id], let source = snapshot.listRef(of: id)
        else {
            throw StoreError.notFound(id)
        }
        guard source != target else { return }
        let lastOrder = snapshot.tasks(in: target).filter { !$0.isDone }.compactMap(\.order).max()
        task.order = FractionalIndex.between(lastOrder, nil)
        let destination = try folder(for: target).appending(path: file.lastPathComponent)
        try write(TaskCodec.encode(task, into: documents[file] ?? MarkdownDocument()), to: destination)
        try fileSystem.remove(file)
        documents[file] = nil
        snapshot.taskFiles[id] = destination
        snapshot.tasks[source] = snapshot.tasks(in: source).filter { $0.id != id }
        snapshot.tasks[target, default: []] = (snapshot.tasks(in: target) + [task]).sortedForList()
    }

    // MARK: Meeting notes

    /// Creates the note of a meeting (`specs/file_formats.md` §4.2): a task linked to the occurrence, due at its start.
    @discardableResult
    public func addMeetingNote(for event: CalendarEvent, series: Bool, in list: ListRef) throws -> TaskItem {
        try addTask(title: event.title.isEmpty ? "Meeting" : event.title, to: list) { task in
            // An all-day meeting is due that day, not at midnight (which made it overdue all day).
            task.due = event.isAllDay ? .day(of: event.start) : .moment(event.start)
            task.meeting = MeetingLink(event: event.externalID, at: event.start, title: event.title, series: series)
        }
    }

    /// Ticks off a meeting note. A one-off note becomes the meeting's minutes. A series note writes the minutes of
    /// this occurrence as a new done task, then moves to `nextOccurrence` keeping only its open checklist items.
    public func completeMeetingNote(_ id: ItemID, nextOccurrence: Date?) throws {
        guard var note = snapshot.task(id), let link = note.meeting, let list = snapshot.listRef(of: id) else {
            throw StoreError.notFound(id)
        }
        guard link.series, let next = nextOccurrence else {
            try setDone(id, true)
            return
        }
        let now = Self.now()
        try addTask(title: note.title, to: list) { minutes in
            minutes.body = note.body
            minutes.due = note.due
            minutes.meeting = MeetingLink(event: link.event, at: link.at, title: link.title, series: false)
            minutes.done = now
        }
        note.meeting?.at = next
        note.due = note.due?.hasTime == false ? .day(of: next) : .moment(next)
        note.body = Self.keepingOpenItems(note.body)
        try update(note)
    }

    /// The body with ticked checklist items removed; everything else stays.
    static func keepingOpenItems(_ body: String) -> String {
        let doneLines = Set(Step.parse(body).filter(\.isDone).map(\.line))
        return body.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
            .filter { !doneLines.contains($0.offset) }.map { String($0.element) }.joined(separator: "\n")
    }

    // MARK: Lists and groups

    /// Adds a list; its folder name comes from the title and is never renamed.
    @discardableResult
    public func addList(title: String, group: ItemID? = nil) throws -> TaskList {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw StoreError.invalidTitle }
        var folder = Slug.make(title)
        let existing = Set(snapshot.lists.map(\.folder))
        if existing.contains(folder) || fileSystem.exists(layout.listFolder(folder)) {
            folder += "-" + String(ItemID.random().rawValue.prefix(4))
        }
        let lastOrder = snapshot.lists.filter { $0.group == group }.compactMap(\.order).max()
        let list = TaskList(title: title, group: group, order: FractionalIndex.between(lastOrder, nil), folder: folder)
        try write(ListCodec.encode(list), to: layout.listSettings(folder))
        snapshot.lists.append(list)
        snapshot.tasks[.list(list.id)] = []
        return list
    }

    /// Writes a list's settings (title, group, order, description).
    public func update(_ list: TaskList) throws {
        let file = layout.listSettings(list.folder)
        try write(ListCodec.encode(list, into: documents[file] ?? MarkdownDocument()), to: file)
        snapshot.lists = snapshot.lists.map { $0.id == list.id ? list : $0 }
    }
    // MARK: Settings

    // MARK: Helpers

    private func folder(for list: ListRef) throws -> URL {
        switch list {
        case .inbox:
            return layout.inbox
        case .list(let id):
            guard let list = snapshot.list(id) else { throw StoreError.notFound(id) }
            return layout.listFolder(list.folder)
        }
    }

    func write(_ document: MarkdownDocument, to file: URL) throws {
        let text = try document.serialized()
        // Unchanged: no write, so neither iCloud nor the file watchers of other Macs (or this one) react.
        if let written = documents[file], (try? written.serialized()) == text, fileSystem.exists(file) { return }
        try fileSystem.write(Data(text.utf8), to: file)
        documents[file] = document
    }

    /// Now, to whole seconds: the files store seconds, so values read back compare equal.
    static func now() -> Date {
        Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
    }
}
