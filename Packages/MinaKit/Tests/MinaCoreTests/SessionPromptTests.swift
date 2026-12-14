import Foundation
import MinaCore
import Testing

struct SessionPromptTests {
    /// A session started from a meeting gets its details: names, never e-mail addresses.
    @Test func aMeetingBringsItsDetailsWithoutAddresses() {
        let start = Date(timeIntervalSince1970: 1_797_000_000)
        let event = CalendarEvent(
            externalID: "e", title: "Architecture review", start: start, end: start.addingTimeInterval(3600),
            calendarID: "c", location: "Room Nord", notes: "Agenda:\n- Retry policy",
            attendees: [
                MeetingAttendee(name: "Alex Example", email: "alex@example.com", isOrganizer: true),
                MeetingAttendee(name: "Sam Sample", isMe: true),
            ])
        let text = SessionPrompt.meeting(event)
        #expect(text.hasPrefix("## Meeting: Architecture review"))
        #expect(text.contains("Where: Room Nord"))
        #expect(text.contains("Attendees: Alex Example (organizer), Sam Sample (me)"))
        #expect(text.contains("Invitation:\nAgenda:\n- Retry policy"))
        #expect(!text.contains("alex@example.com"))
    }
}
