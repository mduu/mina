import DesignSystem
import MinaCore
import SwiftUI

/// A meeting in the week calendar, in its calendar's colour: a tinted block with a bar in the full colour, a camera
/// when it takes place online, dimmed once it is over and struck through when declined. Tasks are blocks with an
/// outline instead, so the two never look alike. Pure view.
struct MeetingBlock: View {
    let event: CalendarEvent
    let color: Color
    let isSelected: Bool
    let now: Date
    /// All-day meetings sit in one line above the grid, without a time.
    var compact = false

    @Environment(\.minaPalette) private var palette
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 0) {
            Rectangle().fill(color).frame(width: 4)
            content
                .padding(.horizontal, 5)
                .padding(.vertical, compact ? 2 : 4)
                .frame(maxWidth: .infinity, maxHeight: compact ? nil : .infinity, alignment: .topLeading)
        }
        .background(color.opacity(colorScheme == .dark ? 0.34 : 0.22))
        .clipShape(.rect(cornerRadius: 5))
        .overlay {
            if isSelected { RoundedRectangle(cornerRadius: 5).stroke(color, lineWidth: 2) }
        }
        .opacity(event.end <= now || event.isDeclined ? 0.7 : 1)
    }

    @ViewBuilder private var content: some View {
        let online = event.onlineMeetingURL != nil
        if compact {
            HStack(spacing: 4) {
                title
                if online { camera }
            }
        } else {
            VStack(alignment: .leading, spacing: 1) {
                title
                let time = Text(event.start.formatted(date: .omitted, time: .shortened))
                // The camera gives way first when a narrow column has no room for both.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) {
                        time
                        if online { camera }
                    }
                    time
                }
                .font(.caption2)
                .foregroundStyle(palette.text2)
                .lineLimit(1)
            }
        }
    }

    private var title: some View {
        Text(event.title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(palette.text)
            .strikethrough(event.isDeclined)
            .lineLimit(compact ? 1 : 2)
    }

    private var camera: some View {
        Image(systemName: "video.fill")
            .font(.caption2)
            .foregroundStyle(color)
            .help("Online meeting")
            .accessibilityLabel("Online meeting")
    }
}

#Preview {
    let now = Date()
    let teams = "Join: https://teams.microsoft.com/l/meetup-join/demo"
    VStack(spacing: 8) {
        MeetingBlock(
            event: CalendarEvent(
                externalID: "a", title: "Architecture review", start: now, end: now.addingTimeInterval(3600),
                calendarID: "w", notes: teams),
            color: .orange, isSelected: false, now: now
        )
        .frame(width: 150, height: 60)
        MeetingBlock(
            event: CalendarEvent(
                externalID: "b", title: "Dentist", start: now, end: now.addingTimeInterval(1800), calendarID: "h"),
            color: .blue, isSelected: true, now: now
        )
        .frame(width: 150, height: 40)
        MeetingBlock(
            event: CalendarEvent(
                externalID: "c", title: "Company offsite", start: now, end: now, isAllDay: true, calendarID: "w"),
            color: .green, isSelected: false, now: now, compact: true
        )
        .frame(width: 150)
    }
    .padding()
}
