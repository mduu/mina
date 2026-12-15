import DesignSystem
import MinaCore
import SwiftUI

/// The detail of one task: title, steps, notes, dates, reminders, estimate, repetition, list (specs/ux_design.md §2).
/// Pure: the task in, every change out through `onChange`; fields appear once set (explorable, ux_design §1).
public struct TaskDetailView<ContextSection: View>: View {
    let task: TaskItem
    let lists: [(ref: ListRef, title: String)]
    let currentList: ListRef?
    let onChange: (TaskItem) -> Void
    let onMove: (ListRef) -> Void
    let onDelete: () -> Void
    let contextSection: ContextSection
    /// What the task inherits for Remote Control (nil hides the setting).
    var remoteControlInherited: InheritedValue<Bool>?
    /// Which Mac picks the task up when it is marked to run (nil hides the line).
    var runTarget: RunTarget?
    /// Starting the task's session on its Mac, in place of the toggle (the iPhone; nil shows the toggle).
    var runControl: RunControl?

    @State private var title = ""
    @State private var notes = ""
    @State private var estimateText = ""
    @State private var tagsText = ""
    @FocusState private var focusedField: DetailField?
    @Environment(\.minaPalette) var palette

    private enum DetailField: Hashable {
        case estimate, tags
    }

    public init(
        task: TaskItem, lists: [(ref: ListRef, title: String)], currentList: ListRef?,
        onChange: @escaping (TaskItem) -> Void,
        onMove: @escaping (ListRef) -> Void, onDelete: @escaping () -> Void,
        @ViewBuilder contextSection: () -> ContextSection
    ) {
        self.contextSection = contextSection()
        self.task = task
        self.lists = lists
        self.currentList = currentList
        self.onChange = onChange
        self.onMove = onMove
        self.onDelete = onDelete
    }

    public var body: some View {
        Form {
            Section {
                HStack(alignment: .firstTextBaseline) {
                    Button {
                        change { $0 = $0.isDone ? reopened($0) : $0.completing(at: Date()) }
                    } label: {
                        Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle").font(.title2)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(task.isDone ? Color.accentColor : .secondary)
                    .help(task.isDone ? "Mark as not done" : "Mark as done")
                    TextField("Title", text: $title, prompt: Text("Title"), axis: .vertical)
                        .labelsHidden()
                        .font(.title2.weight(.semibold))
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onSubmit(commitTitle)
                }
                if !task.steps.isEmpty {
                    ForEach(task.steps, id: \.line) { step in
                        Toggle(
                            isOn: Binding(
                                get: { step.isDone },
                                set: { value in change { $0.body = Step.setting(value, line: step.line, in: $0.body) } }
                            )
                        ) {
                            Text(step.text).strikethrough(step.isDone).foregroundStyle(
                                step.isDone ? .secondary : .primary)
                        }
                        .checkboxToggle()
                    }
                }
            }

            if let runControl {
                RunControlSection(control: runControl, isMarked: task.run) { value in change { $0.run = value } }
            }

            Section("Notes") {
                MarkdownEditor(text: $notes)
                    .frame(minHeight: 120)
                    .onChange(of: notes) { _, value in
                        if value != task.body { change { $0.body = value } }
                    }
                Text(String(localized: "Markdown. Lines like “- [ ] step” are steps; click the box to tick one.")).font(
                    .caption
                )
                .foregroundStyle(
                    .secondary)
            }

            Section("When") {
                dateRow(
                    "Start", addHelp: "When you want to see the task", removeHelp: "Remove the start date",
                    value: task.start
                ) { value in change { $0.start = value } }
                dateRow(
                    "Due", addHelp: "When it must be done", removeHelp: "Remove the due date", value: task.due
                ) { value in change { $0.due = value } }
                remindersRow
                repeatRow
            }

            if !(contextSection is EmptyView) {
                Section("Context") { contextSection }
            }

            Section("Details") {
                Toggle("Flagged", isOn: Binding(get: { task.flagged }, set: { value in change { $0.flagged = value } }))
                if runControl == nil { runToggle }
                if let remoteControlInherited {
                    InheritedBoolPicker(
                        "Remote Control", value: task.remoteControl, inherited: remoteControlInherited,
                        help:
                            "Start this task's sessions with Claude Code's Remote Control, to follow them in the Claude app",
                        onChange: { value in change { $0.remoteControl = value } })
                }
                LabeledContent("Estimate") {
                    TextField("e.g. 2h", text: $estimateText)
                        .multilineTextAlignment(.trailing)
                        .focused($focusedField, equals: .estimate)
                        .onSubmit(commitEstimate)
                        .help("How long it takes, for you and Claude together: 30m, 2h, 1d (8 hours)")
                }
                LabeledContent("Tags") {
                    TextField("comma separated", text: $tagsText)
                        .multilineTextAlignment(.trailing)
                        .focused($focusedField, equals: .tags)
                        .onSubmit(commitTags)
                }
                Picker("List", selection: Binding(get: { currentList ?? .inbox }, set: onMove)) {
                    ForEach(lists, id: \.ref) { item in Text(item.title).tag(item.ref) }
                }
            }

            Section {
                Button("Delete Task", role: .destructive, action: onDelete)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: syncFields)
        .onChange(of: task) { old, new in
            if old.id != new.id || title == old.title { title = new.title }
            if old.id != new.id || notes == old.body { notes = new.body }
            if old.id != new.id { syncFields() }
        }
        .onDisappear {
            commitTitle()
            commitEstimate()
            commitTags()
        }
        // Estimate and tags are kept when the field is left, not only on Return.
        .onChange(of: focusedField) { previous, _ in
            if previous == .estimate { commitEstimate() }
            if previous == .tags { commitTags() }
        }
    }

    // MARK: Rows

    private func dateRow(
        _ label: LocalizedStringKey, addHelp: LocalizedStringKey, removeHelp: LocalizedStringKey, value: DateValue?,
        set: @escaping (DateValue?) -> Void
    ) -> some View {
        LabeledContent(label) {
            if let value {
                HStack {
                    DatePicker(
                        label,
                        selection: Binding(
                            get: { value.date() }, set: { set(value.hasTime ? .moment($0) : .day(of: $0)) }),
                        displayedComponents: value.hasTime ? [.date, .hourAndMinute] : [.date]
                    )
                    .labelsHidden()
                    DateChoiceButton(
                        selected: value.date(),
                        onPick: { day in
                            set(value.hasTime ? .moment(DatePick.day(day, at: value.date())) : .day(of: day))
                        },
                        label: { Image(systemName: "calendar") }
                    )
                    .buttonStyle(.borderless)
                    .help("Pick the day in a calendar")
                    Toggle(
                        "Time",
                        isOn: Binding(
                            get: { value.hasTime },
                            set: {
                                set($0 ? .moment(value.date().addingTimeInterval(9 * 3600)) : .day(of: value.date()))
                            })
                    )
                    .checkboxToggle()
                    .help("Set a time of day")
                    Button {
                        set(nil)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help(removeHelp)
                }
            } else {
                DateChoiceButton(
                    selected: nil, onPick: { set(.day(of: $0)) },
                    label: {
                        HStack(spacing: 4) {
                            Text("Add")
                            Image(systemName: "calendar")
                        }
                    }
                )
                .fixedSize()
                .help(addHelp)
            }
        }
    }

    // MARK: Helpers

    func change(_ edit: (inout TaskItem) -> Void) {
        var updated = task
        edit(&updated)
        if updated != task { onChange(updated) }
    }

    private func reopened(_ task: TaskItem) -> TaskItem {
        var task = task
        task.done = nil
        return task
    }

    private func commitTitle() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != task.title else { return }
        change { $0.title = trimmed }
    }

    private func commitEstimate() {
        let estimate = Self.estimate(from: estimateText, current: task.estimate)
        estimateText = estimate?.text ?? ""
        if estimate != task.estimate { change { $0.estimate = estimate } }
    }

    private func commitTags() {
        let tags = tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if tags != task.tags { change { $0.tags = tags } }
    }

    /// The estimate typed: empty clears it, text that is not an effort keeps the current one (it never erases it).
    static func estimate(from text: String, current: Effort?) -> Effort? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }
        return Effort(trimmed) ?? current
    }

    private func syncFields() {
        title = task.title
        notes = task.body
        estimateText = task.estimate?.text ?? ""
        tagsText = task.tags.joined(separator: ", ")
    }

    static func describe(_ reminder: Reminder) -> String {
        switch reminder {
        case .at(let date): return DueFormat.text(date)
        case .fromDue(0): return String(localized: "At the due date")
        case .fromStart(0): return String(localized: "At the start")
        case .fromDue(let seconds): return String(localized: "\(Effort.textForOffset(seconds)) before due")
        case .fromStart(let seconds): return String(localized: "\(Effort.textForOffset(seconds)) before the start")
        }
    }
}

extension TaskDetailView {
    private var remindersRow: some View {
        LabeledContent("Reminders") {
            VStack(alignment: .trailing, spacing: 4) {
                ForEach(Array(task.reminders.enumerated()), id: \.offset) { index, reminder in
                    HStack {
                        Text(Self.describe(reminder)).foregroundStyle(.secondary)
                        Button {
                            change { $0.reminders.remove(at: index) }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("Remove the reminder")
                    }
                }
                Menu("Add") {
                    Button("At the due date") { change { $0.reminders.append(.fromDue(0)) } }.disabled(task.due == nil)
                    Button("1 hour before due") { change { $0.reminders.append(.fromDue(-3600)) } }.disabled(
                        task.due == nil)
                    Button("1 day before due") { change { $0.reminders.append(.fromDue(-86_400)) } }.disabled(
                        task.due == nil)
                    Button("At the start") { change { $0.reminders.append(.fromStart(0)) } }.disabled(task.start == nil)
                    Button("Tomorrow at 9:00") {
                        let date =
                            Calendar.current.date(
                                bySettingHour: 9, minute: 0, second: 0, of: Date().addingTimeInterval(86_400)) ?? Date()
                        change { $0.reminders.append(.at(.moment(date))) }
                    }
                }
                .fixedSize()
            }
        }
    }

    private var repeatRow: some View {
        LabeledContent("Repeat") {
            HStack {
                Picker(
                    "Repeat",
                    selection: Binding(
                        get: { task.repeatRule?.unit },
                        set: { unit in
                            change {
                                $0.repeatRule = unit.map { RepeatRule(unit: $0, from: task.repeatRule?.from ?? .due) }
                            }
                        })
                ) {
                    Text("Never").tag(RepeatRule.Unit?.none)
                    Text("Daily").tag(RepeatRule.Unit?.some(.day))
                    Text("Weekly").tag(RepeatRule.Unit?.some(.week))
                    Text("Monthly").tag(RepeatRule.Unit?.some(.month))
                    Text("Yearly").tag(RepeatRule.Unit?.some(.year))
                }
                .labelsHidden()
                .fixedSize()
                if let rule = task.repeatRule {
                    Picker(
                        "From",
                        selection: Binding(
                            get: { rule.from }, set: { anchor in change { $0.repeatRule?.from = anchor } })
                    ) {
                        Text("from due date").tag(RepeatRule.Anchor.due)
                        Text("from completion").tag(RepeatRule.Anchor.done)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
        }
    }
}

extension TaskDetailView where ContextSection == EmptyView {
    /// A detail without the context section (previews, tests).
    public init(
        task: TaskItem, lists: [(ref: ListRef, title: String)], currentList: ListRef?,
        onChange: @escaping (TaskItem) -> Void,
        onMove: @escaping (ListRef) -> Void, onDelete: @escaping () -> Void
    ) {
        self.init(
            task: task, lists: lists, currentList: currentList, onChange: onChange, onMove: onMove, onDelete: onDelete,
            contextSection: { EmptyView() })
    }
}

extension Effort {
    /// `1 day`, `2 hours`, `30 minutes` for reminder offsets (calendar days of 24 hours).
    static func textForOffset(_ seconds: Int) -> String {
        let value = abs(seconds)
        if value % 86_400 == 0 { return String(localized: "\(value / 86_400) days") }
        if value % 3600 == 0 { return String(localized: "\(value / 3600) hours") }
        return String(localized: "\(value / 60) minutes")
    }
}

#Preview {
    TaskDetailView(
        task: TaskItem(
            title: "Clean up old tracking events", due: .day(of: Date()), flagged: true, reminders: [.fromDue(-86_400)],
            estimate: Effort(minutes: 120), body: "Check who reads them.\n\n- [x] Review\n- [ ] Open the PR"),
        lists: [(.inbox, "Inbox")], currentList: .inbox, onChange: { _ in }, onMove: { _ in }, onDelete: {}
    )
    .frame(width: 420, height: 720)
}
