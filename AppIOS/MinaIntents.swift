import AppIntents
import FeatureTasks
import Foundation
import MinaCore

/// Siri and Shortcuts: capture a task, open Today, the meeting note of now and what waits for you. They go through
/// the app's one model, like a tap would; the iPhone still only writes tasks (product rules 2 and 3).
struct AddTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Task"
    static let description = IntentDescription(
        "Adds a task to Mina. Plain-word dates, “!” and #tags work as in the capture field.")

    @Parameter(title: "Task", requestValueDialog: "What's the task?")
    var text: String

    @Parameter(title: "List", description: "The Inbox when empty.")
    var list: ListEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$text) to \(\.$list)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = MobileModel.shared
        await model.start()
        let target = list?.ref ?? .inbox
        let entry = QuickEntry.parse(text).resolved(in: model.quickEntryChoices)
        guard model.quickAdd(text, to: target) else {
            throw IntentError.nothingToAdd
        }
        await model.waitForWrites()
        let destination = model.title(of: entry.list ?? target)
        return .result(dialog: "Added “\(entry.title)” to \(destination).")
    }
}

struct OpenTodayIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Today"
    static let description = IntentDescription("Shows today's meetings, tasks and briefing.")
    static let supportedModes: IntentModes = .foreground

    @MainActor
    func perform() async throws -> some IntentResult {
        MobileModel.shared.routeRequest = .today
        return .result()
    }
}

struct OpenNeedsYouIntent: AppIntent {
    static let title: LocalizedStringResource = "Show What Needs Me"
    static let description = IntentDescription("Shows the sessions and runs, those waiting for you first.")
    static let supportedModes: IntentModes = .foreground

    @MainActor
    func perform() async throws -> some IntentResult {
        MobileModel.shared.routeRequest = .runs
        return .result()
    }
}

struct OpenMeetingNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Meeting Note"
    static let description = IntentDescription(
        "Opens the note of the meeting that is on now, or of the next one today; writes it first if there is none.")
    static let supportedModes: IntentModes = .foreground

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = MobileModel.shared
        await model.start()
        guard let event = model.currentOrNextMeeting else {
            return .result(dialog: "No more meetings today.")
        }
        model.openMeetingNote(for: event) { model.routeRequest = .task($0) }
        await model.waitForWrites()
        return .result(dialog: "\(event.title)")
    }
}

enum IntentError: Error, CustomLocalizedStringResourceConvertible {
    case nothingToAdd

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .nothingToAdd: "There is no task title in that."
        }
    }
}

/// A list to add to, for Siri and Shortcuts.
struct ListEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "List"
    static let defaultQuery = ListQuery()

    /// `inbox` or the list's id.
    let id: String
    let title: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }

    var ref: ListRef { ItemID(id).map(ListRef.list) ?? .inbox }

    init(ref: ListRef, title: String) {
        switch ref {
        case .inbox: id = "inbox"
        case .list(let listID): id = listID.rawValue
        }
        self.title = title
    }
}

struct ListQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [ListEntity] {
        await all().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [ListEntity] {
        await all().filter { $0.title.localizedCaseInsensitiveContains(string) }
    }

    @MainActor
    func suggestedEntities() async throws -> [ListEntity] {
        await all()
    }

    @MainActor
    private func all() async -> [ListEntity] {
        let model = MobileModel.shared
        await model.start()
        return model.listChoices.map { ListEntity(ref: $0.ref, title: $0.title) }
    }
}

/// The phrases Siri knows without setting up a shortcut.
struct MinaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddTaskIntent(),
            phrases: [
                "Add a task in \(.applicationName)", "New task in \(.applicationName)",
                "Add a task to \(\.$list) in \(.applicationName)",
            ],
            shortTitle: "Add Task", systemImageName: "plus.circle")
        AppShortcut(
            intent: OpenMeetingNoteIntent(),
            phrases: ["Open my meeting note in \(.applicationName)", "Meeting note in \(.applicationName)"],
            shortTitle: "Meeting Note", systemImageName: "square.and.pencil")
        AppShortcut(
            intent: OpenTodayIntent(),
            phrases: ["Show today in \(.applicationName)", "What's on today in \(.applicationName)"],
            shortTitle: "Today", systemImageName: "sun.max")
        AppShortcut(
            intent: OpenNeedsYouIntent(),
            phrases: ["What needs me in \(.applicationName)"],
            shortTitle: "Needs You", systemImageName: "exclamationmark.bubble")
    }
}
