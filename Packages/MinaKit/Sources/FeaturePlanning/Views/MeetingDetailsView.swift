import DesignSystem
import MinaCore
import SwiftUI

/// What the calendar says about a meeting, to prepare for it (`specs/ux_design.md` §2.1): time, location, the
/// link to join, who is invited with their answers, and the invitation's text. Read-only. Pure view.
public struct MeetingDetailsView: View {
    let event: CalendarEvent
    @State private var showsAllAttendees = false
    @Environment(\.minaPalette) private var palette

    /// Attendees shown before *Show all*.
    private let attendeePreview = 6

    public init(event: CalendarEvent) {
        self.event = event
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            row("clock") { Text(timeText) }
            if let location = event.location, !location.isEmpty, !isLink(location) {
                row("mappin.and.ellipse") { Text(location).textSelection(.enabled) }
            }
            if let join = event.joinURL {
                row("video") {
                    Link(joinTitle(join), destination: join)
                        .help(join.absoluteString)
                }
            }
            if !event.attendees.isEmpty { attendees }
            if let text = event.invitationText {
                row("text.alignleft") {
                    Text(text)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .font(.callout)
        .foregroundStyle(palette.text)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ symbol: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(palette.text2).frame(width: 16)
            content()
        }
    }

    private var timeText: String {
        if event.isAllDay {
            return String(localized: "\(event.start.formatted(date: .complete, time: .omitted)) · All day")
        }
        let day = event.start.formatted(date: .complete, time: .omitted)
        let range = (event.start..<event.end).formatted(.interval.hour().minute())
        return "\(day) · \(range)"
    }

    private func isLink(_ text: String) -> Bool {
        text.hasPrefix("http://") || text.hasPrefix("https://")
    }

    private func joinTitle(_ url: URL) -> String {
        let host = url.host()?.lowercased() ?? ""
        if host.contains("teams") { return String(localized: "Join Teams meeting") }
        if host.contains("zoom") { return String(localized: "Join Zoom meeting") }
        if host.contains("meet.google") { return String(localized: "Join Google Meet") }
        return String(localized: "Open meeting link")
    }

    private var attendees: some View {
        let accepted = event.attendees.filter { $0.response == .accepted }.count
        let shown = showsAllAttendees ? event.attendees : Array(event.attendees.prefix(attendeePreview))
        return row("person.2") {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(event.attendees.count) invited · \(accepted) accepted").foregroundStyle(palette.text2)
                ForEach(Array(shown.enumerated()), id: \.offset) { _, attendee in
                    HStack(spacing: 6) {
                        Image(systemName: symbol(attendee.response))
                            .foregroundStyle(color(attendee.response))
                            .help(label(attendee.response))
                        Text(attendee.isMe ? String(localized: "\(attendee.name) (me)") : attendee.name).lineLimit(1)
                        if attendee.isOrganizer {
                            Text("Organizer").font(.caption).foregroundStyle(palette.text2)
                        }
                    }
                    .help(attendee.email ?? attendee.name)
                }
                if event.attendees.count > attendeePreview {
                    Button(showsAllAttendees ? "Show fewer" : "Show all \(event.attendees.count)") {
                        showsAllAttendees.toggle()
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    private func symbol(_ response: MeetingAttendee.Response) -> String {
        switch response {
        case .accepted: "checkmark.circle.fill"
        case .declined: "xmark.circle.fill"
        case .tentative: "questionmark.circle.fill"
        case .pending: "circle"
        }
    }

    private func color(_ response: MeetingAttendee.Response) -> Color {
        switch response {
        case .accepted: palette.primary
        case .declined: palette.critical
        case .tentative: palette.warning
        case .pending: palette.text2
        }
    }

    private func label(_ response: MeetingAttendee.Response) -> String {
        switch response {
        case .accepted: String(localized: "Accepted")
        case .declined: String(localized: "Declined")
        case .tentative: String(localized: "Maybe", comment: "Meeting answer: tentative")
        case .pending: String(localized: "No answer yet")
        }
    }
}

#Preview {
    MeetingDetailsView(
        event: CalendarEvent(
            externalID: "a", title: "Architecture review", start: Date(), end: Date().addingTimeInterval(5400),
            calendarID: "work", location: "Room Nord",
            notes: "Walk through the retry design.\n____________\nJoin: https://teams.microsoft.com/l/meetup-join/demo",
            attendees: [
                MeetingAttendee(name: "Alex Example", response: .accepted, isOrganizer: true),
                MeetingAttendee(name: "Sam Sample", response: .tentative),
                MeetingAttendee(name: "Robin Placeholder", response: .declined),
            ])
    )
    .padding()
    .frame(width: 380)
}
