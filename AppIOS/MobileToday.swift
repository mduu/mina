import DesignSystem
import FeaturePlanning
import FeatureTasks
import MinaCore
import SwiftUI

/// Today on iOS: planned against free time, the AI briefing, today's meetings (a tap opens the meeting: its details
/// and note) and the tasks of the day.
struct MobileToday: View {
    let model: MobileModel
    /// Opens a meeting by its `CalendarEvent.id`.
    let openMeeting: @MainActor (String) -> Void
    let openTask: @MainActor @Sendable (ItemID) -> Void
    @Environment(\.minaPalette) private var palette

    var body: some View {
        MobileTaskList(
            model: model, title: String(localized: "Today"),
            sections: TaskSectionBuilder(snapshot: model.snapshot).today(), addTo: nil
        ) {
            VStack(alignment: .leading, spacing: 14) {
                CapacityHeader(planned: model.plannedToday, freeMinutes: model.freeMinutesToday)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(palette.elevated, in: .capsule)
                if let run = model.briefingRun {
                    BriefingCard(run: run).transition(.opacity)
                }
                meetings
            }
            .padding(.horizontal, 4)
        }
    }

    @ViewBuilder private var meetings: some View {
        switch model.calendarAccess {
        case .granted:
            MeetingTimelineView(
                events: model.todayEvents, calendarColors: colors, notes: model.notedEventIDs,
                onOpenNote: { openMeeting($0.id) }
            )
            .padding(14)
            .background(palette.elevated, in: .rect(cornerRadius: 18, style: .continuous))
        case .notDetermined:
            Button {
                Task { await model.requestCalendarAccess() }
            } label: {
                Label("Show today's meetings", systemImage: "calendar.badge.plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(palette.elevated, in: .rect(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.plain)
            .foregroundStyle(palette.primary)
        case .denied:
            // Explorable: say why the meetings are missing and where to change it.
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            } label: {
                Label(
                    "Meetings need calendar access: allow it in Settings", systemImage: "calendar.badge.exclamationmark"
                )
                .font(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(palette.elevated, in: .rect(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.plain)
            .foregroundStyle(palette.text2)
        }
    }

    private var colors: [String: Color] {
        Dictionary(
            model.calendars.map { ($0.id, Color(hex: $0.colorHex) ?? .gray) }, uniquingKeysWith: { first, _ in first })
    }
}

/// The AI briefing: the agent's text with the AI accent, four lines until tapped.
struct BriefingCard: View {
    let run: AutomationRun
    @State private var expanded = false
    @Environment(\.minaPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Briefing", systemImage: "sparkles").font(.footnote.weight(.semibold))
                Spacer()
                Text(run.started, format: .dateTime.hour().minute()).font(.footnote).monospacedDigit()
            }
            .foregroundStyle(palette.text2)
            AgentText.text(run.result)
                .font(.callout)
                .foregroundStyle(palette.text)
                .lineLimit(expanded ? nil : 4)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(palette.elevated, in: .rect(cornerRadius: 12, style: .continuous))
        .aiAccent()
        .contentShape(.rect)
        .onTapGesture { withAnimation(.snappy) { expanded.toggle() } }
        .accessibilityHint(expanded ? "Shows less" : "Shows the whole briefing")
    }
}

/// Text an agent wrote, shown as Markdown: never as a localization key (which would put it into the string catalog
/// and interpret `%` sequences), plain if it is not valid Markdown.
enum AgentText {
    static func text(_ markdown: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if let attributed = try? AttributedString(markdown: markdown, options: options) { return Text(attributed) }
        return Text(verbatim: markdown)
    }
}
