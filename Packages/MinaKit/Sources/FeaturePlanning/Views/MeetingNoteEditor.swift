import DesignSystem
import MinaCore
import SwiftUI

/// The note of one meeting, for the floating window (`specs/ux_design.md` §2.1): title, time and Markdown with
/// checklists. Typing saves right away (through `onChange`). Pure view.
public struct MeetingNoteEditor: View {
    let note: TaskItem
    let onChange: (String) -> Void
    let onFinish: () -> Void

    @State private var text = ""
    @Environment(\.minaPalette) private var palette

    public init(note: TaskItem, onChange: @escaping (String) -> Void, onFinish: @escaping () -> Void) {
        self.note = note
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
            MarkdownEditor(text: $text)
                .padding(6)
                .background(palette.elevated, in: .rect(cornerRadius: 8))
                .onChange(of: text) { _, value in
                    if value != note.body { onChange(value) }
                }
            Text(verbatim: "Points as “- [ ] point”; tick them during the meeting.").font(.caption).foregroundStyle(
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
