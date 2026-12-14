import DesignSystem
import MinaCore
import SwiftUI

/// One automation in the list: what it is called, when it runs and how its last run went.
public struct AutomationRow: Identifiable, Hashable, Sendable {
    public var id: ItemID
    public var title: String
    /// The trigger's summary (`Schedule.summary`).
    public var schedule: String
    public var next: Date?
    public var lastState: SessionState?
    public var lastRun: Date?
    public var enabled: Bool
    public var isRunning: Bool
    /// Results not read yet.
    public var unread: Int

    public init(
        id: ItemID, title: String, schedule: String, next: Date? = nil, lastState: SessionState? = nil,
        lastRun: Date? = nil, enabled: Bool = true, isRunning: Bool = false, unread: Int = 0
    ) {
        self.unread = unread
        self.id = id
        self.title = title
        self.schedule = schedule
        self.next = next
        self.lastState = lastState
        self.lastRun = lastRun
        self.enabled = enabled
        self.isRunning = isRunning
    }
}

/// Every automation with its trigger, next run and last result (`specs/projectidea.md` §5.4). Pure: data in, closures out.
public struct AutomationListView: View {
    let automations: [AutomationRow]
    @Binding var selection: ItemID?
    let onNew: () -> Void

    @Environment(\.minaPalette) private var palette

    public init(automations: [AutomationRow], selection: Binding<ItemID?>, onNew: @escaping () -> Void) {
        self.automations = automations
        _selection = selection
        self.onNew = onNew
    }

    public var body: some View {
        List(selection: $selection) {
            if !automations.isEmpty {
                Section {
                    ForEach(automations) { row in
                        AutomationRowView(row: row).tag(row.id)
                    }
                }
                Section {
                    Button(action: onNew) {
                        Label("New Automation", systemImage: "plus.circle")
                            .foregroundStyle(palette.text2)
                    }
                    .buttonStyle(.plain)
                    .help("Create an automation that runs a task on a schedule")
                }
            }
        }
        .overlay {
            if automations.isEmpty {
                ContentUnavailableView {
                    Label("No Automations", systemImage: "clock.arrow.2.circlepath")
                } description: {
                    Text("An automation runs a task when its trigger fires — for example every weekday at 8:00.")
                } actions: {
                    Button("New Automation", action: onNew)
                }
            }
        }
    }
}

/// A row of the automation list. Pure.
struct AutomationRowView: View {
    let row: AutomationRow

    @Environment(\.minaPalette) private var palette

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                // Hierarchical styles so a selected row reads light on the accent selection.
                Text(row.title).foregroundStyle(row.enabled ? .primary : .secondary)
                Text(row.schedule).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                TimelineView(.everyMinute) { context in
                    Text(AutomationFormat.nextRun(row.next, now: context.date, enabled: row.enabled))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            if row.unread > 0 {
                Text(row.unread == 1 ? String(localized: "New") : String(localized: "\(row.unread) new"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.onPrimary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(palette.primary, in: .capsule)
                    .help("Results you have not looked at yet")
            }
            if row.isRunning {
                ProgressView()
                    .controlSize(.small)
                    .help("Running now")
            } else if let state = row.lastState {
                RunStateChip(state: state)
                    .help(lastRunHelp(state))
            }
        }
        .padding(.vertical, 2)
    }

    private func lastRunHelp(_ state: SessionState) -> String {
        guard let lastRun = row.lastRun else { return String(localized: "Last result: \(state.label)") }
        let date = lastRun.formatted(date: .abbreviated, time: .shortened)
        return String(localized: "Last run \(date): \(state.label)")
    }
}

#Preview("Automations") {
    @Previewable @State var selection: ItemID?
    AutomationListView(automations: AutomationFixtures.rows, selection: $selection, onNew: {})
        .frame(width: 320, height: 360)
}

#Preview("Empty") {
    @Previewable @State var selection: ItemID?
    AutomationListView(automations: [], selection: $selection, onNew: {})
        .frame(width: 320, height: 360)
}
