import DesignSystem
import MinaCore
import SwiftUI

/// One line of the Sessions overview: a session or automation run, wherever it runs.
public struct SessionOverviewRow: Identifiable, Hashable, Sendable {
    public enum Place: Hashable, Sendable {
        /// In Mina's terminal on this Mac.
        case mina
        /// Started by Mina in the external terminal.
        case externalTerminal
        /// Started outside Mina and linked to its task.
        case linked
        /// On another Mac (its name).
        case otherHost(String)
        /// An automation run, on this Mac or another (its name; nil: this Mac).
        case automation(String?)
    }

    public var id: String
    public var title: String
    /// The task to show (nil for an automation run).
    public var taskID: ItemID?
    public var automationID: ItemID?
    public var state: SessionState
    /// Said instead of the state when Mina cannot know it (a session linked from a terminal).
    public var stateText: String?
    public var place: Place
    public var since: Date
    /// Mina can stop it from here (its own sessions and this Mac's runs).
    public var canStop: Bool

    public init(
        id: String, title: String, taskID: ItemID? = nil, automationID: ItemID? = nil, state: SessionState,
        stateText: String? = nil, place: Place, since: Date, canStop: Bool = false
    ) {
        self.stateText = stateText
        self.id = id
        self.title = title
        self.taskID = taskID
        self.automationID = automationID
        self.state = state
        self.place = place
        self.since = since
        self.canStop = canStop
    }
}

/// Every session and automation run Mina knows of (`specs/ux_design.md` §2): running ones first, then what ended in
/// the last day, each with its task, state, place and time. Pure: rows in, actions out.
public struct SessionsOverviewView: View {
    let active: [SessionOverviewRow]
    let recent: [SessionOverviewRow]
    let onOpen: (SessionOverviewRow) -> Void
    let onStop: (SessionOverviewRow) -> Void

    @Environment(\.minaPalette) private var palette

    public init(
        active: [SessionOverviewRow], recent: [SessionOverviewRow], onOpen: @escaping (SessionOverviewRow) -> Void,
        onStop: @escaping (SessionOverviewRow) -> Void
    ) {
        self.active = active
        self.recent = recent
        self.onOpen = onOpen
        self.onStop = onStop
    }

    public var body: some View {
        if active.isEmpty && recent.isEmpty {
            ContentUnavailableView(
                "No sessions", systemImage: "terminal",
                description: Text(
                    """
                    Sessions and automation runs show up here, in Mina, in a terminal or on another Mac. Start one \
                    from a task, or with Quick Session.
                    """))
        } else {
            List {
                if !active.isEmpty {
                    Section("Running") { ForEach(active) { line($0) } }
                }
                if !recent.isEmpty {
                    Section("Ended today") { ForEach(recent) { line($0) } }
                }
            }
        }
    }

    private func line(_ row: SessionOverviewRow) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol(row.place))
                .foregroundStyle(palette.text2)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title).foregroundStyle(palette.text).lineLimit(1)
                HStack(spacing: 6) {
                    Text(row.stateText ?? row.state.label)
                        .foregroundStyle(row.state == .needsYou ? palette.warning : palette.text2)
                    Text("·")
                    Text(placeName(row.place))
                    Text("·")
                    TimelineView(.everyMinute) { _ in
                        Text(row.since, format: .relative(presentation: .named, unitsStyle: .abbreviated))
                    }
                }
                .font(.caption)
                .foregroundStyle(palette.text2)
            }
            Spacer()
            if row.taskID != nil || row.automationID != nil {
                Button("Open") { onOpen(row) }
                    .controlSize(.small)
                    .help(row.taskID != nil ? "Show the task with its session" : "Show the automation with its run")
            }
            if row.canStop {
                Button("Stop", role: .destructive) { onStop(row) }
                    .controlSize(.small)
                    .help("End this session or run")
            }
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
        .onTapGesture(count: 2) { onOpen(row) }
    }

    private func symbol(_ place: SessionOverviewRow.Place) -> String {
        switch place {
        case .mina: "terminal"
        case .externalTerminal, .linked: "macwindow"
        case .otherHost: "desktopcomputer"
        case .automation: "clock.arrow.2.circlepath"
        }
    }

    private func placeName(_ place: SessionOverviewRow.Place) -> String {
        switch place {
        case .mina: String(localized: "In Mina")
        case .externalTerminal: String(localized: "External terminal")
        case .linked: String(localized: "Linked from a terminal")
        case .otherHost(let name): String(localized: "On \(name)")
        case .automation(nil): String(localized: "Automation")
        case .automation(let name?): String(localized: "Automation on \(name)")
        }
    }
}

#Preview {
    let now = Date()
    SessionsOverviewView(
        active: [
            SessionOverviewRow(
                id: "a", title: "Cap refund retries at three", taskID: .random(), state: .running, place: .mina,
                since: now.addingTimeInterval(-600), canStop: true),
            SessionOverviewRow(
                id: "b", title: "Why is checkout slow", taskID: .random(), state: .needsYou, place: .linked,
                since: now.addingTimeInterval(-120)),
            SessionOverviewRow(
                id: "c", title: "Alerts channel", automationID: .random(), state: .running,
                place: .automation("Work MacBook"), since: now.addingTimeInterval(-30)),
        ],
        recent: [
            SessionOverviewRow(
                id: "d", title: "Explain the provider timeouts", taskID: .random(), state: .done,
                place: .otherHost("Home Mac"), since: now.addingTimeInterval(-7200))
        ], onOpen: { _ in }, onStop: { _ in }
    )
    .frame(width: 520, height: 400)
}
