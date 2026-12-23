import Foundation
import MinaCore
import MinaStore

/// The plan, reading all of Mina and ticking tasks off (`specs/architecture.md` §6). A meeting note is never a to-do
/// here: it belongs to its meeting, as in the app (`PlanningRules.isToDo`).
extension CommandTable {
    // MARK: plan_read

    /// A period of whole days.
    struct Period {
        var start: Date
        var end: Date
        var isToday: Bool
    }

    static func period(_ arguments: [String: JSONValue], today: Date, calendar: Calendar) throws -> Period {
        if let from = arguments.text("from") {
            guard let value = DateValue(from), !value.hasTime else { throw CommandError.missing("from as YYYY-MM-DD") }
            let start = calendar.startOfDay(for: value.date(in: calendar))
            let days = arguments.text("days").flatMap(Int.init) ?? 1
            guard (1...31).contains(days) else { throw CommandError.missing("days from 1 to 31") }
            let end = calendar.date(byAdding: .day, value: days, to: start) ?? start
            return Period(start: start, end: end, isToday: start == today && days == 1)
        }
        let week = arguments.text("range") == "week"
        let end = calendar.date(byAdding: .day, value: week ? 7 : 1, to: today) ?? today
        return Period(start: today, end: end, isToday: !week)
    }

    func planRead(_ arguments: [String: JSONValue]) async throws -> String {
        let rules = PlanningRules()
        let calendar = rules.calendar
        let today = calendar.startOfDay(for: rules.now)
        let period = try Self.period(arguments, today: today, calendar: calendar)
        let snapshot = await store.current
        let open = snapshot.allTasks.filter { task in
            guard rules.isToDo(task) else { return false }
            if period.isToday { return rules.isInToday(task) }
            guard let date = rules.planningDate(task), date < period.end else { return false }
            // A plan from today on includes what is overdue; another period only its own days.
            return period.start == today || date >= period.start
        }
        .sorted { (rules.planningDate($0) ?? .distantFuture) < (rules.planningDate($1) ?? .distantFuture) }
        var lines = open.map { "- " + Self.line($0, in: snapshot, rules: rules) }
        if lines.isEmpty { lines.append("No open tasks in this period.") }
        let done = snapshot.allTasks.filter { task in
            guard task.meeting == nil, let date = task.done ?? (task.repeatRule == nil ? nil : task.lastDone) else {
                return false
            }
            return date >= period.start && date < period.end
        }
        if !done.isEmpty {
            lines.append("\nDone in this period:")
            lines += done.prefix(30).map { "- \($0.title) (\($0.id))" }
        }
        let events = await meetings(period.start, period.end).filter(\.isBusy)
        if !events.isEmpty {
            lines.append(
                "\nMeetings (a meeting's note is not a to-do: it belongs to the meeting and needs nothing once the "
                    + "meeting has started):")
            let multiDay = calendar.dateComponents([.day], from: period.start, to: period.end).day ?? 1 > 1
            lines += events.map { event in
                let time = event.start.formatted(date: multiDay ? .abbreviated : .omitted, time: .shortened)
                return "- \(time) \(event.title) — \(Self.noteText(snapshot.meetingNote(for: event)))"
            }
        }
        lines.append("\nPlanned: \(rules.plannedEffort(open).text)")
        return lines.joined(separator: "\n")
    }

    static func noteText(_ note: TaskItem?) -> String {
        guard let note else { return "no note" }
        let open = Step.parse(note.body).filter { !$0.isDone }.count
        var text = "note “\(note.title)” (\(note.id))"
        if note.isDone { text += ", minutes" }
        if open > 0 { text += ", \(open) open checklist item\(open == 1 ? "" : "s")" }
        return text
    }

    /// One task in a list for agents: id, title, list and what matters for planning. A meeting note says so.
    static func line(_ task: TaskItem, in snapshot: Snapshot, rules: PlanningRules) -> String {
        var parts = ["\(task.id) · \(task.title) · \(listName(of: task, in: snapshot))"]
        if let link = task.meeting {
            let when = link.at.formatted(date: .abbreviated, time: .shortened)
            parts.append(
                rules.isPastMeetingNote(task)
                    ? "meeting note of “\(link.title)” (\(when), past: nothing to do)"
                    : "meeting note of “\(link.title)” (\(when))")
        } else {
            if let start = task.start { parts.append("start \(start.text())") }
            if let due = task.due { parts.append("due \(due.text())") }
            if rules.isOverdue(task) { parts.append("overdue") }
        }
        if let estimate = task.estimate { parts.append("estimate \(estimate.text)") }
        if task.flagged { parts.append("flagged") }
        if let done = task.done { parts.append("done \(DateValue.moment(done).text())") }
        return parts.joined(separator: " · ")
    }

    static func listName(of task: TaskItem, in snapshot: Snapshot) -> String {
        if case .list(let id) = snapshot.listRef(of: task.id), let list = snapshot.list(id) { return list.title }
        return "Inbox"
    }

    // MARK: Tasks

    func taskRead(_ arguments: [String: JSONValue], scope: CommandScope) async throws -> String {
        let snapshot = await store.current
        let task = try await resolveTask(arguments, scope: scope, in: snapshot)
        guard scope.readsAll || task.id == scope.taskID else {
            throw CommandError.notInScope("task “\(task.title)”: this session reads only its own task")
        }
        let rules = PlanningRules()
        var lines = ["# \(task.title)", Self.line(task, in: snapshot, rules: rules)]
        if let rule = task.repeatRule { lines.append("Repeats every \(rule.everyText)") }
        if !task.tags.isEmpty { lines.append("Tags: \(task.tags.joined(separator: ", "))") }
        let contexts = snapshot.effectiveContexts(of: task).compactMap { snapshot.context($0.id)?.name }
        if !contexts.isEmpty { lines.append("Contexts: \(contexts.joined(separator: ", "))") }
        if let url = task.source?.url { lines.append("Source: \(url)") }
        if let status = snapshot.statuses[task.id] {
            lines.append("Session: \(status.state.rawValue) on \(status.hostID)")
            if let question = status.question { lines.append("Open question: \(question)") }
            if let pullRequest = status.pullRequest { lines.append("Pull request: \(pullRequest)") }
            if !status.body.isEmpty { lines.append("\nProposed by agents (not accepted yet):\n\(status.body)") }
        }
        if !task.body.isEmpty { lines.append("\n\(task.body)") }
        return lines.joined(separator: "\n")
    }

    func taskList(_ arguments: [String: JSONValue], scope: CommandScope) async throws -> String {
        guard scope.readsAll else {
            throw CommandError.notInScope("task_list: this session reads only its own task (task_read)")
        }
        let snapshot = await store.current
        let rules = PlanningRules()
        var tasks: [TaskItem]
        if let name = arguments.text("list") {
            tasks = snapshot.tasks(in: try Self.list(name, in: snapshot))
        } else {
            tasks = ([ListRef.inbox] + snapshot.lists.map { .list($0.id) }).flatMap(snapshot.tasks(in:))
        }
        tasks = try Self.filter(tasks, state: arguments.text("state") ?? "open", rules: rules)
        if let name = arguments.text("context") {
            let context = try Self.context(name, in: snapshot)
            tasks = tasks.filter { snapshot.effectiveContexts(of: $0).contains { $0.id == context.id } }
        }
        if let query = arguments.text("query") {
            let words = query.lowercased().split(whereSeparator: \.isWhitespace)
            tasks = tasks.filter { task in
                let text = (task.title + " " + task.body).lowercased()
                return words.allSatisfy { text.contains($0) }
            }
        }
        guard !tasks.isEmpty else { return "No tasks match." }
        let limit = min(max(arguments.text("limit").flatMap(Int.init) ?? 50, 1), 200)
        var lines = tasks.prefix(limit).map { Self.line($0, in: snapshot, rules: rules) }
        if tasks.count > limit {
            lines.append("… and \(tasks.count - limit) more (narrow with list, context or query, or raise limit).")
        }
        return lines.joined(separator: "\n")
    }

    private static func filter(_ tasks: [TaskItem], state: String, rules: PlanningRules) throws -> [TaskItem] {
        switch state {
        case "open": tasks.filter(rules.isToDo)
        case "notes": tasks.filter { $0.meeting != nil }
        case "done": tasks.filter(\.isDone)
        case "all": tasks
        default: throw CommandError.missing("state open, notes, done or all")
        }
    }

    /// Ticks a task off, or reopens it. A session Mina started for a task may do so only for that task.
    func taskDone(_ arguments: [String: JSONValue], scope: CommandScope) async throws -> String {
        let snapshot = await store.current
        let task = try await resolveTask(arguments, scope: scope, in: snapshot)
        guard scope.readsAll || task.id == scope.taskID else {
            throw CommandError.notInScope("task “\(task.title)”: this session may tick off only its own task")
        }
        if arguments.flag("reopen") {
            guard task.isDone else { return "“\(task.title)” is open already." }
            try await store.setDone(task.id, false)
            return "Reopened: “\(task.title)” (\(task.id))."
        }
        guard !task.isDone else { return "“\(task.title)” is done already." }
        if let link = task.meeting {
            guard !link.series else {
                throw CommandError.notInScope(
                    "the note of a recurring meeting: the user ticks it off in Mina, which moves it to the next meeting"
                )
            }
            try await store.completeMeetingNote(task.id, nextOccurrence: nil)
            return "Done: “\(task.title)” is now the minutes of its meeting."
        }
        try await store.setDone(task.id, true)
        if let next = await store.current.task(task.id), !next.isDone {
            let date = (next.due ?? next.start)?.text() ?? "its next date"
            return "Done for this time: “\(task.title)” repeats, next \(date)."
        }
        return "Done: “\(task.title)” (\(task.id)). The user sees it in Completed and can reopen it."
    }

    /// The task named by `task` (an id or words of its title), else the session's own.
    private func resolveTask(_ arguments: [String: JSONValue], scope: CommandScope, in snapshot: Snapshot)
        async throws -> TaskItem
    {
        if let reference = arguments.text("task") { return try Self.task(reference, in: snapshot) }
        return try await scopedTask(scope)
    }

    // MARK: Automations

    func automationList(_ scope: CommandScope) async throws -> String {
        guard scope.readsAll else { throw CommandError.notInScope("automation_list") }
        let snapshot = await store.current
        guard !snapshot.automations.isEmpty else { return "No automations." }
        return snapshot.automations.map { automation in
            var parts = ["\(automation.id) · \(automation.title)", automation.enabled ? "on" : "off"]
            parts.append("schedule \(automation.schedule.crons.map(\.description).joined(separator: ", "))")
            if automation.briefing { parts.append("writes the note of the briefing") }
            if let run = Self.runs(of: automation, in: snapshot).first {
                parts.append("last run \(DateValue.moment(run.started).text()) \(run.state.rawValue)")
            }
            return parts.joined(separator: " · ")
        }
        .joined(separator: "\n")
    }

    func automationRead(_ arguments: [String: JSONValue], scope: CommandScope) async throws -> String {
        guard scope.readsAll else { throw CommandError.notInScope("automation_read") }
        guard let reference = arguments.text("automation") else { throw CommandError.missing("automation") }
        let snapshot = await store.current
        let hits = snapshot.automations.filter {
            $0.id.rawValue == reference || $0.title.localizedCaseInsensitiveContains(reference)
        }
        let exact = hits.first {
            $0.id.rawValue == reference || $0.title.caseInsensitiveCompare(reference) == .orderedSame
        }
        guard let automation = exact ?? (hits.count == 1 ? hits.first : nil) else {
            throw CommandError.notFound("one automation “\(reference)” (automation_list lists them)")
        }
        var lines = ["# \(automation.title)", automation.enabled ? "On" : "Off"]
        lines.append("Schedule: \(automation.schedule.crons.map(\.description).joined(separator: ", "))")
        let contexts = snapshot.effectiveContexts(of: automation).compactMap { snapshot.context($0.id)?.name }
        if !contexts.isEmpty { lines.append("Contexts: \(contexts.joined(separator: ", "))") }
        lines.append("\nPrompt:\n\(automation.prompt)")
        let runs = Self.runs(of: automation, in: snapshot).prefix(5)
        lines.append(runs.isEmpty ? "\nNo runs yet." : "\nLast runs, newest first:")
        for run in runs {
            lines.append("\n## \(DateValue.moment(run.started).text()) · \(run.state.rawValue)")
            if !run.result.isEmpty { lines.append(String(run.result.prefix(2000))) }
        }
        return lines.joined(separator: "\n")
    }

    private static func runs(of automation: Automation, in snapshot: Snapshot) -> [AutomationRun] {
        snapshot.runs.filter { $0.automation == automation.id }.sorted { $0.started > $1.started }
    }
}

extension Dictionary where Key == String, Value == JSONValue {
    /// A yes/no argument, sent as a JSON boolean or as the text "true".
    func flag(_ key: String) -> Bool {
        if case .bool(let value) = self[key] { return value }
        return text(key)?.lowercased() == "true"
    }
}
