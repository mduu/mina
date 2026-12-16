import DesignSystem
import MinaCore
import SwiftUI

/// The note of one meeting, for the floating window (`specs/ux_design.md` §2.1): title, time and Markdown with
/// checklists, with the meeting's details from the calendar above it. Typing saves right away (through
/// `onChange`). Pure view.
public struct MeetingNoteEditor: View {
    let note: TaskItem
    let event: CalendarEvent?
    var detailsMaxHeight: CGFloat = 260
    let onChange: (String) -> Void
    let onFinish: () -> Void

    @State private var text = ""
    @State private var newPoint = ""
    @AppStorage("meetingNote.showsDetails") private var showsDetails = true
    @Environment(\.minaPalette) private var palette

    /// - Parameter event: the meeting as the calendar has it (nil when it is not loaded, e.g. far in the past).
    public init(
        note: TaskItem, event: CalendarEvent? = nil, detailsMaxHeight: CGFloat = 260,
        onChange: @escaping (String) -> Void, onFinish: @escaping () -> Void
    ) {
        self.note = note
        self.event = event
        self.detailsMaxHeight = detailsMaxHeight
        self.onChange = onChange
        self.onFinish = onFinish
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(note.meeting?.title ?? note.title).font(.headline).lineLimit(1)
                    if let at = note.meeting?.at {
                        Text(
                            note.due?.hasTime == false
                                ? at.formatted(date: .abbreviated, time: .omitted)
                                : at.formatted(date: .abbreviated, time: .shortened)
                        ).font(.caption).foregroundStyle(
                            palette.text2)
                    }
                }
                Spacer()
                Button(note.meeting?.series == true ? "Meeting Done" : "Done", action: onFinish)
                    .help(
                        note.meeting?.series == true
                            ? "Keep this as the minutes of the meeting; open points move to the next one"
                            : "Keep this as the minutes of the meeting")
            }
            if let event {
                DisclosureGroup("Details", isExpanded: $showsDetails) {
                    ScrollView {
                        MeetingDetailsView(event: event).padding(.vertical, 4)
                    }
                    .frame(maxHeight: detailsMaxHeight)
                }
                .help("Location, link, attendees and the invitation, from your calendar")
            }
            pointsList
            MarkdownEditor(text: $text)
                .padding(6)
                .background(palette.elevated, in: .rect(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8).strokeBorder(palette.text2.opacity(0.35))
                }
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Notes to prepare or keep during the meeting …")
                            .foregroundStyle(palette.text2)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .allowsHitTesting(false)
                    }
                }
                .onChange(of: text) { _, value in
                    if value != note.body { onChange(value) }
                }
            Text(String(localized: "Markdown. Lines like “- [ ] point” are points; tick them above.")).font(.caption)
                .foregroundStyle(palette.text2)
        }
        .padding(12)
        .onAppear { text = note.body }
        .onChange(of: note.id) { text = note.body }
    }

    /// The points of the note as checkboxes, open ones first and ticked ones below them, and a field for a new one.
    private var pointsList: some View {
        let steps = Step.parse(text)
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(MeetingPoints.ordered(steps), id: \.line) { step in
                Toggle(
                    isOn: Binding(
                        get: { step.isDone },
                        set: { value in text = Step.setting(value, line: step.line, in: text) })
                ) {
                    Text(inlineMarkdown: step.text).strikethrough(step.isDone)
                        .foregroundStyle(step.isDone ? palette.text2 : palette.text)
                }
                .checkboxToggle()
            }
            HStack(spacing: 6) {
                Image(systemName: "plus.circle").foregroundStyle(palette.text2)
                TextField("Add a point", text: $newPoint)
                    .textFieldStyle(.plain)
                    .onSubmit(addPoint)
            }
            .help("Adds a point to tick off; it is written as “- [ ] point” into the notes")
        }
        .animation(.default, value: steps)
    }

    private func addPoint() {
        let point = newPoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !point.isEmpty else { return }
        text = MeetingPoints.adding(point, to: text)
        newPoint = ""
    }
}

/// Points of a meeting note: `- [ ]` lines of its Markdown.
public enum MeetingPoints {
    /// Open points first, ticked ones after them, each group in the order of the notes.
    public static func ordered(_ steps: [Step]) -> [Step] {
        steps.filter { !$0.isDone } + steps.filter(\.isDone)
    }

    /// The notes with a new open point after the last point, or at the end when there is none yet.
    public static func adding(_ point: String, to body: String) -> String {
        var lines = body.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if let last = Step.parse(body).last {
            lines.insert("- [ ] " + point, at: last.line + 1)
            return lines.joined(separator: "\n")
        }
        let trimmed = body.trimmingCharacters(in: .newlines)
        return trimmed.isEmpty ? "- [ ] \(point)\n" : trimmed + "\n\n- [ ] \(point)\n"
    }
}

#Preview {
    MeetingNoteEditor(
        note: TaskItem(
            title: "Weekly sync", meeting: MeetingLink(event: "a", at: Date(), title: "Weekly sync", series: true),
            body: "- [ ] **Release** plan\n- [ ] Hiring"),
        onChange: { _ in }, onFinish: {}
    )
    .frame(width: 360, height: 300)
}
