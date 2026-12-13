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
            MarkdownEditor(text: $text)
                .padding(6)
                .background(palette.elevated, in: .rect(cornerRadius: 8))
                .onChange(of: text) { _, value in
                    if value != note.body { onChange(value) }
                }
            Text(String(localized: "Points as “- [ ] point”; tick them during the meeting.")).font(.caption)
                .foregroundStyle(
                    palette.text2)
        }
        .padding(12)
        .onAppear { text = note.body }
        .onChange(of: note.id) { text = note.body }
    }
}

#Preview {
    MeetingNoteEditor(
        note: TaskItem(
            title: "Weekly sync", meeting: MeetingLink(event: "a", at: Date(), title: "Weekly sync", series: true),
            body: "- [ ] Release plan\n- [ ] Hiring"),
        onChange: { _ in }, onFinish: {}
    )
    .frame(width: 360, height: 300)
}
