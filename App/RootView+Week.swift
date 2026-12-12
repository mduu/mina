import DesignSystem
import FeaturePlanning
import MinaCore
import SwiftUI

/// The week calendar in the content column, with the week navigation in the toolbar.
extension RootView {
    var weekContent: some View {
        WeekCalendarView(
            days: model.weekDays, calendarColors: calendarColors, selection: model.selectedTaskID,
            actions: WeekCalendarActions(
                select: { model.selectedTaskID = $0 }, openMeeting: { model.openMeetingNote(for: $0) },
                drop: { model.plan($0, on: $1, minute: $2) })
        )
        .navigationTitle(weekTitle)
        .navigationSplitViewColumnWidth(min: 700, ideal: 1000)
        .toolbar {
            ControlGroup {
                Button {
                    model.showWeek(-1)
                } label: {
                    Label("Previous Week", systemImage: "chevron.left")
                }
                .help("Previous week")
                Button("This Week") { model.showWeek(0) }
                    .help("Back to this week")
                Button {
                    model.showWeek(1)
                } label: {
                    Label("Next Week", systemImage: "chevron.right")
                }
                .help("Next week")
            }
        }
        .task(id: model.calendarAccess) { await model.refreshWeek() }
    }

    /// "Week 51 · 14–20 Dec".
    private var weekTitle: String {
        let calendar = Calendar.current
        let end = calendar.date(byAdding: .day, value: 6, to: model.weekStart) ?? model.weekStart
        let week = calendar.component(.weekOfYear, from: model.weekStart)
        let range = (model.weekStart..<end).formatted(.interval.day().month(.abbreviated))
        return "Week \(week) · \(range)"
    }
}
