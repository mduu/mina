import DesignSystem
import MinaCore
import SwiftUI

/// The sections of the task detail, shown in one column or, when wide, in two (notes left, fields right).
extension TaskDetailView {
    /// From this width on the detail shows two columns.
    static var twoColumnWidth: CGFloat { 820 }

    // MARK: Sections

    @ViewBuilder var headerSection: some View {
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
    }

    @ViewBuilder var runSection: some View {
        if let runControl {
            RunControlSection(control: runControl, isMarked: task.run) { value in change { $0.run = value } }
        }
    }

    /// The notes grow with their text: long notes are read at once, the form scrolls as a whole.
    func notesSection(minHeight: CGFloat) -> some View {
        Section("Notes") {
            MarkdownEditor(text: $notes, grows: true, minHeight: minHeight)
                .onChange(of: notes) { _, value in
                    if value != task.body { change { $0.body = value } }
                }
            Text(String(localized: "Markdown. Lines like “- [ ] step” are steps; click the box to tick one."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder var whenSection: some View {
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
    }

    @ViewBuilder var contextSectionView: some View {
        if !(contextSection is EmptyView) {
            Section("Context") { contextSection }
        }
    }

    @ViewBuilder var detailsSection: some View {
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
    }

    @ViewBuilder var deleteSection: some View {
        Section {
            Button("Delete Task", role: .destructive, action: onDelete)
        }
    }
}
