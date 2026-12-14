import DesignSystem
import FeatureContext
import FeaturePlanning
import FeatureSessions
import MinaCore
import SwiftUI

/// A meeting in the detail column, like a task (specs/ux_design.md §2.1): its details from the calendar and its
/// note, which can also go into the floating window (over a video call), and a session on the note with the
/// meeting's details and a chosen context, in Mina's terminal or the external one.
struct MeetingDetailPane: View {
    let model: AppModel
    let event: CalendarEvent
    @Environment(\.minaPalette) private var palette
    @AppStorage(TerminalPreferences.externalTerminalKey) private var externalApp = ""
    /// One more context for the session, beyond what the note has.
    @State private var contextID: ItemID?

    var body: some View {
        Group {
            if let note = model.meetingNote(for: event) {
                let record = model.sessions.latest(of: note.id)
                if model.sessionArea(of: record) != nil {
                    VSplitView {
                        noteColumn(note)
                        SessionPane(model: model, task: note)
                            .frame(minHeight: 220, idealHeight: 380, maxHeight: .infinity)
                    }
                } else {
                    noteColumn(note)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(event.title.isEmpty ? String(localized: "Meeting") : event.title)
                            .font(.title2.weight(.semibold))
                        MeetingDetailsView(event: event)
                        Button("Write a Note") { model.createMeetingNote(for: event) }
                            .help("Start this meeting's note, with points to tick during the meeting")
                        sessionBar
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

    private func noteColumn(_ note: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            MeetingNoteEditor(
                note: note, event: event, detailsMaxHeight: 420,
                onChange: { body in
                    var updated = note
                    updated.body = body
                    model.update(updated)
                },
                onFinish: { model.finishMeetingNote(note) })
            HStack {
                openInWindow(note)
                Spacer()
                if model.sessions.latest(of: note.id)?.state.isActive != true { sessionBar }
            }
            .padding([.horizontal, .bottom], 12)
        }
    }

    private var externalTerminal: ExternalTerminal {
        externalApp.isEmpty ? .terminal : .named(externalApp)
    }

    /// A context to add and *Start Session* (the arrow: in the external terminal).
    private var sessionBar: some View {
        HStack(spacing: 8) {
            Picker("Context", selection: $contextID) {
                Text("No extra context").tag(ItemID?.none)
                ForEach(model.snapshot.contextChoices, id: \.id) { choice in
                    Text(choice.name).tag(ItemID?.some(choice.id))
                }
            }
            .labelsHidden()
            .fixedSize()
            .help("A context to add to this meeting's note for the session, beyond those it has")
            Menu {
                Button("Start in \(externalTerminal.name)") {
                    model.startMeetingSession(for: event, context: contextID, external: true)
                }
            } label: {
                Label("Start Session", systemImage: "play.fill")
            } primaryAction: {
                model.startMeetingSession(for: event, context: contextID, external: false)
            }
            .fixedSize()
            .help(
                """
                Start Claude Code with this meeting's note and details and the chosen context, in Mina; the arrow \
                opens it in \(externalTerminal.name)
                """)
        }
    }

    private func openInWindow(_ note: TaskItem) -> some View {
        Button {
            model.meetingNoteWindow.show(noteID: note.id, model: model)
        } label: {
            Label("Open in Window", systemImage: "macwindow.on.rectangle")
        }
        .help("Open the note in a small window that stays above other windows, also over a full-screen call")
    }
}
