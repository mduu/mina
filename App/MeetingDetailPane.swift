import DesignSystem
import FeaturePlanning
import MinaCore
import SwiftUI

/// A meeting in the detail column, like a task (specs/ux_design.md §2.1): its details from the calendar and its
/// note, which can also go into the floating window (over a video call).
struct MeetingDetailPane: View {
    let model: AppModel
    let event: CalendarEvent
    @Environment(\.minaPalette) private var palette

    var body: some View {
        Group {
            if let note = model.meetingNote(for: event) {
                VStack(alignment: .leading, spacing: 0) {
                    MeetingNoteEditor(
                        note: note, event: event, detailsMaxHeight: 420,
                        onChange: { body in
                            var updated = note
                            updated.body = body
                            model.update(updated)
                        },
                        onFinish: { model.finishMeetingNote(note) })
                    openInWindow(note)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(event.title.isEmpty ? String(localized: "Meeting") : event.title)
                            .font(.title2.weight(.semibold))
                        MeetingDetailsView(event: event)
                        Button("Write a Note") { model.createMeetingNote(for: event) }
                            .help("Start this meeting's note, with points to tick during the meeting")
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.elevated)
        .id(event.id)
    }

    private func openInWindow(_ note: TaskItem) -> some View {
        Button {
            model.meetingNoteWindow.show(noteID: note.id, model: model)
        } label: {
            Label("Open in Window", systemImage: "macwindow.on.rectangle")
        }
        .help("Open the note in a small window that stays above other windows, also over a full-screen call")
        .padding([.horizontal, .bottom], 12)
    }
}
