import DesignSystem
import MinaCore
import SwiftUI

/// One task in a list: checkbox, title, due date. Pure: data in, closures out.
public struct TaskRow: View {
    let task: TaskItem
    let listName: String?
    let status: String?
    let onToggle: () -> Void

    /// - Parameter status: the state of its session (`Running`, `Needs you`…), shown as a chip.
    public init(task: TaskItem, listName: String? = nil, status: String? = nil, onToggle: @escaping () -> Void) {
        self.task = task
        self.listName = listName
        self.status = status
        self.onToggle = onToggle
    }

    @Environment(\.minaPalette) private var palette

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Button(action: onToggle) {
                Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(task.isDone ? palette.primary : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .help(task.isDone ? "Mark as not done" : "Mark as done")
            .accessibilityLabel(task.isDone ? "Done" : "Not done")
            #if os(iOS)
                // Narrow screens: the title gets the whole width, state and dates go below it.
                VStack(alignment: .leading, spacing: 4) {
                    title
                    HStack(spacing: 8) {
                        meta
                        details
                    }
                }
                Spacer(minLength: 0)
            #else
                VStack(alignment: .leading, spacing: 2) {
                    title
                    details
                }
                Spacer(minLength: 8)
                meta
            #endif
        }
        .padding(.vertical, 3)
    }

    private var title: some View {
        Text(task.title)
            .strikethrough(task.isDone)
            .foregroundStyle(task.isDone ? .secondary : .primary)
    }

    @ViewBuilder private var details: some View {
        let details = [
            listName, stepSummary, task.estimate?.text, task.repeatRule.map { _ in String(localized: "repeats") },
        ].compactMap {
            $0
        }
        if !details.isEmpty {
            Text(details.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    /// State, flag and dates.
    @ViewBuilder private var meta: some View {
        if let status {
            StatusChip(status: status)
        }
        if task.flagged {
            Image(systemName: "flag.fill").font(.caption).foregroundStyle(palette.warning).help("Flagged")
                .accessibilityLabel("Flagged")
        }
        if let start = task.start, task.due == nil, !task.isDone {
            Text("Starts \(DueFormat.text(start))").font(.caption).foregroundStyle(.secondary)
        }
        if let due = task.due {
            Text(DueFormat.text(due))
                .font(.caption)
                .foregroundStyle(
                    DueFormat.isOverdue(due) && !task.isDone && task.meeting == nil ? palette.critical : Color.secondary
                )
        }
    }

    private var stepSummary: String? {
        let steps = task.steps
        guard !steps.isEmpty else { return nil }
        return String(localized: "\(steps.filter(\.isDone).count) of \(steps.count) steps")
    }
}

/// The state of a task's session as a chip. Running work moves a little (a spinner, a pulse), so it is recognisable
/// as work without being loud (specs/ux_design.md §6); SwiftUI's effects follow Reduce Motion.
struct StatusChip: View {
    let status: String
    @Environment(\.minaPalette) private var palette

    var body: some View {
        HStack(spacing: 4) {
            if status == SessionState.running.label || status == SessionState.claimed.label {
                ProgressView().controlSize(.mini)
            } else if status == SessionState.needsYou.label {
                Image(systemName: "exclamationmark.bubble.fill").symbolEffect(.pulse, options: .repeating)
            }
            Text(status)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(
            status == SessionState.needsYou.label ? palette.warning.opacity(0.22) : palette.primary.opacity(0.16),
            in: .capsule
        )
        .help("State of the task's Claude Code session")
        .animation(.easeInOut(duration: 0.2), value: status)
    }
}

/// Short, relative texts for due dates.
public enum DueFormat {
    public static func text(_ value: DateValue, now: Date = Date(), calendar: Calendar = .current) -> String {
        let date = value.date(in: calendar)
        let day = calendar.startOfDay(for: date)
        let today = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: today, to: day).day ?? 0
        let time = value.hasTime ? " " + date.formatted(date: .omitted, time: .shortened) : ""
        switch days {
        case 0: return String(localized: "Today") + time
        case 1: return String(localized: "Tomorrow") + time
        case -1: return String(localized: "Yesterday") + time
        default: return date.formatted(.dateTime.day().month(.abbreviated)) + time
        }
    }

    public static func isOverdue(_ value: DateValue, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        value.hasTime ? value.date(in: calendar) < now : value.date(in: calendar) < calendar.startOfDay(for: now)
    }
}

#Preview {
    VStack(alignment: .leading) {
        TaskRow(
            task: TaskItem(title: "Clean up feed tracking", due: .day(of: Date()), body: "- [x] a\n- [ ] b"),
            onToggle: {})
        TaskRow(
            task: TaskItem(title: "Flagged and overdue", due: .day(year: 2026, month: 1, day: 3), flagged: true),
            onToggle: {})
        TaskRow(task: TaskItem(title: "Done already", done: Date()), onToggle: {})
    }
    .padding()
    .frame(width: 420)
}
