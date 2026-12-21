import DesignSystem
import MinaCore
import SwiftUI

/// The day's meetings as a timeline (`specs/ux_design.md` §2.1): time, title, calendar colour, and whether a note
/// exists; a click opens or creates the note. Meetings are read-only and never look like tasks. Pure view.
public struct MeetingTimelineView: View {
    let events: [CalendarEvent]
    let calendarColors: [String: Color]
    let notes: Set<String>
    let now: Date
    let onOpenNote: (CalendarEvent) -> Void
    let refresh: Refresh?

    /// The button that reads the calendar again, with whether a read is under way.
    public struct Refresh {
        let isRefreshing: Bool
        let action: () -> Void

        public init(isRefreshing: Bool, action: @escaping () -> Void) {
            self.isRefreshing = isRefreshing
            self.action = action
        }
    }

    @Environment(\.minaPalette) private var palette

    /// - Parameter notes: ids (`CalendarEvent.id`) of the occurrences that have a note.
    public init(
        events: [CalendarEvent], calendarColors: [String: Color], notes: Set<String>, now: Date = Date(),
        refresh: Refresh? = nil, onOpenNote: @escaping (CalendarEvent) -> Void
    ) {
        self.events = events
        self.calendarColors = calendarColors
        self.notes = notes
        self.now = now
        self.onOpenNote = onOpenNote
        self.refresh = refresh
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Meetings").font(.headline)
                Spacer(minLength: 0)
                if let refresh { refreshButton(refresh) }
            }
            .padding(.bottom, 8)
            if events.isEmpty {
                Text("No meetings today.").foregroundStyle(palette.text2).font(.callout)
            }
            ForEach(events) { event in
                Button {
                    onOpenNote(event)
                } label: {
                    row(event)
                }
                .buttonStyle(.plain)
                .help(notes.contains(event.id) ? "Open the note of this meeting" : "Write a note for this meeting")
            }
        }
        // Leading, full width: in a scroll view a narrow stack would sit centred.
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func refreshButton(_ refresh: Refresh) -> some View {
        Button(action: refresh.action) {
            Group {
                if refresh.isRefreshing {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .frame(width: 22, height: 22)
            .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .disabled(refresh.isRefreshing)
        .help("Read the calendar again, with the latest changes from its servers (⌘R)")
        .accessibilityLabel("Refresh Calendar")
    }

    private func row(_ event: CalendarEvent) -> some View {
        let isNow = event.start <= now && now < event.end
        let isPast = event.end <= now
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .trailing, spacing: 1) {
                Text(
                    event.isAllDay
                        ? String(localized: "All day") : event.start.formatted(date: .omitted, time: .shortened))
                if !event.isAllDay {
                    Text(event.end.formatted(date: .omitted, time: .shortened)).foregroundStyle(palette.text2)
                }
            }
            .font(.caption.monospacedDigit())
            .frame(width: 52, alignment: .trailing)
            RoundedRectangle(cornerRadius: 2)
                .fill(calendarColors[event.calendarID] ?? palette.secondary)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .strikethrough(event.isDeclined)
                    .foregroundStyle(isPast || event.isDeclined ? palette.text2 : palette.text)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    if isNow { Text("Now").font(.caption.weight(.semibold)).foregroundStyle(palette.primary) }
                    if event.onlineMeetingURL != nil {
                        Image(systemName: "video.fill")
                            .font(.caption2)
                            .foregroundStyle(calendarColors[event.calendarID] ?? palette.secondary)
                            .help("Online meeting")
                            .accessibilityLabel("Online meeting")
                    }
                    Label(
                        notes.contains(event.id) ? "Note" : "Add note",
                        systemImage: notes.contains(event.id) ? "note.text" : "square.and.pencil"
                    )
                    .font(.caption)
                    .foregroundStyle(notes.contains(event.id) ? palette.primary : palette.text2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(isNow ? palette.tint : .clear, in: .rect(cornerRadius: 8))
        .contentShape(.rect)
    }
}

#Preview {
    let start = Calendar.current.date(bySettingHour: 9, minute: 30, second: 0, of: Date()) ?? Date()
    MeetingTimelineView(
        events: [
            CalendarEvent(
                externalID: "a", title: "Weekly sync", start: start, end: start.addingTimeInterval(1800),
                calendarID: "work"),
            CalendarEvent(
                externalID: "b", title: "Architecture review", start: start.addingTimeInterval(16_200),
                end: start.addingTimeInterval(19_800), calendarID: "work"),
        ],
        calendarColors: ["work": .orange], notes: ["a@\(Int(start.timeIntervalSince1970))"],
        refresh: .init(isRefreshing: false, action: {}), onOpenNote: { _ in }
    )
    .padding()
    .frame(width: 300)
}
