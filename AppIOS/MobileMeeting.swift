import DesignSystem
import FeaturePlanning
import MinaCore
import SwiftUI

/// A meeting on the iPhone, like on the Mac's detail column: its details from the calendar (time, location, the link
/// to join, who is invited, the invitation) and its note, opened or started below.
struct MobileMeeting: View {
    let model: MobileModel
    let event: CalendarEvent
    let openNote: @MainActor @Sendable (ItemID) -> Void
    @Environment(\.minaPalette) private var palette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                MeetingDetailsView(event: event)
                    .padding(14)
                    .background(palette.elevated, in: .rect(cornerRadius: 16, style: .continuous))
                Button {
                    model.openMeetingNote(for: event, open: openNote)
                } label: {
                    Label(
                        model.meetingNote(for: event) == nil ? "Write a Note" : "Open the Note",
                        systemImage: "square.and.pencil"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.primary)
            }
            .padding(16)
        }
        .minaPage()
        .navigationTitle(event.title.isEmpty ? String(localized: "Meeting") : event.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
