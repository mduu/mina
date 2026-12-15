import Foundation
import MinaCore
import Yams

/// Automations and their runs (`specs/file_formats.md` §8, §9).
enum AutomationCodec {
    static func decode(_ document: MarkdownDocument) -> Automation? {
        guard let id = document.string("id").flatMap(ItemID.init),
            let trigger = document.frontmatter["trigger"]?.mapping,
            let schedule = schedule(in: trigger)
        else { return nil }
        return Automation(
            id: id, title: document.string("title") ?? "Automation", prompt: Self.prompt(of: document.body),
            contexts: ContextChoice(
                added: document.strings("contexts").compactMap(ItemID.init),
                removed: document.strings("contexts-removed").compactMap(ItemID.init)),
            task: document.string("task").flatMap(ItemID.init), schedule: schedule,
            enabled: document.bool("enabled") ?? true, briefing: document.bool("briefing") ?? false)
    }

    /// `trigger.cron` (one expression or a list), else the earlier `trigger.schedule` (days, at or every/from/until).
    static func schedule(in trigger: Node.Mapping) -> Schedule? {
        if let node = trigger["cron"] {
            let texts = node.sequence?.compactMap(\.string) ?? node.string.map { [$0] } ?? []
            let crons = texts.compactMap { try? CronExpression($0) }
            return crons.isEmpty || crons.count != texts.count ? nil : Schedule(crons: crons)
        }
        guard let legacy = trigger["schedule"]?.mapping else { return nil }
        let days =
            legacy["days"]?.sequence?.compactMap { node in
                node.string.flatMap { RepeatRule.weekdayNames.firstIndex(of: $0.lowercased()) }.map { $0 + 1 }
            } ?? []
        return Schedule(
            days: days, at: legacy["at"]?.string.flatMap(clock),
            everyMinutes: legacy["every"]?.string.flatMap(Effort.init)?.minutes,
            from: legacy["from"]?.string.flatMap(clock) ?? (8, 0),
            until: legacy["until"]?.string.flatMap(clock) ?? (18, 0))
    }

    static func encode(_ automation: Automation, into document: MarkdownDocument = MarkdownDocument())
        -> MarkdownDocument
    {
        var document = document
        document.set("id", automation.id.rawValue)
        document.set("title", automation.title)
        document.set("contexts", strings: automation.contexts.added.map(\.rawValue))
        document.set("contexts-removed", strings: automation.contexts.removed.map(\.rawValue))
        document.set("task", automation.task?.rawValue)
        if decode(document)?.schedule != automation.schedule {
            let texts = automation.schedule.crons.map { Node.scalar($0.description.represented()) }
            let cron: Node = texts.count == 1 ? texts[0] : .sequence(Node.Sequence(texts))
            // Other trigger keys (later trigger kinds) stay; the earlier schedule form is replaced.
            var trigger = document.frontmatter["trigger"]?.mapping ?? Node.Mapping([])
            trigger["schedule"] = nil
            trigger["cron"] = cron
            document.frontmatter["trigger"] = .mapping(trigger)
        }
        document.set("enabled", bool: automation.enabled)
        document.set("briefing", bool: automation.briefing ? true : nil)
        document.body =
            automation.prompt.isEmpty || automation.prompt.hasSuffix("\n")
            ? automation.prompt : automation.prompt + "\n"
        return document
    }

    /// The body without the line break that ends the file, so the prompt reads back as it was written.
    static func prompt(of body: String) -> String {
        var text = Substring(body)
        while text.last == "\n" { text = text.dropLast() }
        return String(text)
    }

    static func clock(_ text: String) -> (hour: Int, minute: Int)? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
        return (parts[0], parts[1])
    }
}

extension ContainerStore {
    /// Reads only automations and runs: the helper's cheap check every minute, without reading every task.
    public func loadAutomationsOnly() throws -> Snapshot {
        var next = Snapshot()
        if fileSystem.exists(layout.settingsFile) {
            // Unreadable settings: keep every run rather than delete by a default the user may have changed.
            next.runRetentionDays = read(layout.settingsFile, into: &next).map { Self.runRetention(in: $0) } ?? 0
        }
        try loadAutomations(into: &next)
        return next
    }

    func loadAutomations(into next: inout Snapshot) throws {
        for file in try markdownFiles(in: layout.automations) {
            guard let document = read(file, into: &next) else { continue }
            if let automation = AutomationCodec.decode(document) {
                next.automations.append(automation)
                automationFiles[automation.id] = file
            } else {
                next.problems[file] = String(localized: "The automation has no valid id or schedule.")
            }
        }
        next.automations.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        for host in try fileSystem.contents(of: layout.hosts) where fileSystem.isDirectory(host) {
            for file in try markdownFiles(in: host.appending(path: "runs", directoryHint: .isDirectory)) {
                guard let document = read(file, into: &next),
                    var run = Self.decodeRun(document, id: file.deletingPathExtension().lastPathComponent)
                else { continue }
                run.host = host.lastPathComponent
                next.runs.append(run)
            }
        }
        next.runs.sort { $0.started > $1.started }
    }

    static func decodeRun(_ document: MarkdownDocument, id: String) -> AutomationRun? {
        guard let automation = document.string("automation").flatMap(ItemID.init),
            let started = document.string("started").flatMap(DateValue.init)?.date()
        else { return nil }
        var run = AutomationRun(
            id: id, automation: automation, task: document.string("task").flatMap(ItemID.init), started: started,
            finished: document.string("finished").flatMap(DateValue.init)?.date(),
            state: document.string("state").flatMap(SessionState.init(rawValue:)) ?? .failed,
            session: document.string("session"),
            result: document.body, pid: document.string("pid").flatMap { Int32($0) })
        run.directory = document.string("directory")
        return run
    }

    @discardableResult
    public func addAutomation(
        title: String, prompt: String = "", contexts: ContextChoice = ContextChoice(), schedule: Schedule,
        briefing: Bool = false
    ) throws -> Automation {
        let automation = Automation(
            title: title, prompt: prompt, contexts: contexts, schedule: schedule, briefing: briefing)
        let file = layout.automations.appending(path: Slug.fileName(title: title, id: automation.id))
        try write(AutomationCodec.encode(automation), to: file)
        automationFiles[automation.id] = file
        snapshot.automations.append(automation)
        return automation
    }

    public func update(_ automation: Automation) throws {
        guard let file = automationFiles[automation.id] else { throw StoreError.notFound(automation.id) }
        try write(AutomationCodec.encode(automation, into: documents[file] ?? MarkdownDocument()), to: file)
        snapshot.automations = snapshot.automations.map { $0.id == automation.id ? automation : $0 }
    }

    public func deleteAutomation(_ id: ItemID) throws {
        guard let file = automationFiles[id] else { throw StoreError.notFound(id) }
        try fileSystem.remove(file)
        automationFiles[id] = nil
        snapshot.automations.removeAll { $0.id == id }
    }

    /// Deletes runs of this host (only this host writes, and so deletes, its runs).
    public func deleteRuns(_ ids: [String], hostID: String) throws {
        // The app and the helper may both tidy up: a run already gone is no error; the others are still tried.
        var failure: Error?
        for id in ids {
            let file = layout.hostFolder(hostID).appending(path: "runs/\(id).md")
            do {
                if fileSystem.exists(file) { try fileSystem.remove(file) }
            } catch {
                if fileSystem.exists(file) { failure = error }
            }
        }
        snapshot.runs.removeAll { run in
            run.host == hostID && ids.contains(run.id)
                && !fileSystem.exists(layout.hostFolder(hostID).appending(path: "runs/\(run.id).md"))
        }
        if let failure { throw failure }
    }

    /// Writes a run's file on this host (only this host writes its runs).
    public func writeRun(_ run: AutomationRun, hostID: String) throws {
        let file = layout.hostFolder(hostID).appending(path: "runs/\(run.id).md")
        var document = MarkdownDocument()
        document.set("automation", run.automation.rawValue)
        document.set("task", run.task?.rawValue)
        document.set("started", plain: DateValue.moment(run.started).text())
        document.set("finished", plain: run.finished.map { DateValue.moment($0).text() })
        document.set("state", run.state.rawValue)
        document.set("session", run.session)
        document.set("pid", plain: run.state == .running ? run.pid.map(String.init) : nil)
        document.set("directory", run.directory)
        document.body = run.result.isEmpty || run.result.hasSuffix("\n") ? run.result : run.result + "\n"
        try write(document, to: file)
        var stored = run
        stored.host = hostID
        snapshot.runs.removeAll { $0.id == run.id }
        snapshot.runs.insert(stored, at: 0)
    }
}

extension ContainerStore {
    /// Sets how long each host keeps its automation runs (`0`: keep them).
    public func setRunRetention(days: Int) throws {
        var settings = try settingsToWrite()
        settings.set("run-retention-days", int: max(0, days))
        try write(settings, to: layout.settingsFile)
        snapshot.runRetentionDays = max(0, days)
    }

    static func runRetention(in settings: MarkdownDocument) -> Int {
        // Missing: the default. Set but not a number ("90d"): keep every run rather than guess.
        guard settings.string("run-retention-days") != nil else { return Snapshot.defaultRunRetentionDays }
        return settings.int("run-retention-days").map { max(0, $0) } ?? 0
    }
}
