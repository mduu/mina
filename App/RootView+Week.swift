import DesignSystem
import FeaturePlanning
import MinaCore
import SwiftUI

/// The week calendar in the content column, with its own header for the days shown and the week.
extension RootView {
    var weekContent: some View {
        VStack(spacing: 0) {
            weekControls
            WeekCalendarView(
                days: model.weekDays(workWeek: showsWorkWeek), calendarColors: calendarColors,
                selection: model.selectedTaskID, selectedMeeting: model.selectedMeetingID,
                actions: WeekCalendarActions(
                    select: { model.selectedTaskID = $0 }, openMeeting: { model.selectedMeetingID = $0.id },
                    drop: { model.plan($0, on: $1, minute: $2) })
            )
        }
        .background(palette.surface)
        .navigationTitle(weekTitle)
        .navigationSplitViewColumnWidth(min: 700, ideal: 1000)
        .task(id: model.calendarAccess) { await model.refreshWeek() }
    }

    /// The calendar's own header: which days it shows and which week.
    private var weekControls: some View {
        HStack {
            Picker("Days", selection: $showsWorkWeek) {
                Text("Work Week").tag(true)
                Text("Full Week").tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Show Monday to Friday, or the whole week")
            Spacer()
            HStack(spacing: 4) {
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
            .labelStyle(.iconOnly)
            .buttonStyle(.bordered)
            .fixedSize()
            Button {
                model.syncCalendar()
            } label: {
                Label("Refresh Calendar", systemImage: "arrow.clockwise")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.bordered)
            .disabled(model.isRefreshingCalendar || model.calendarAccess != .granted)
            .help("Read the calendar again, with the latest changes from its servers (⌘R)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// "Week 51 · 14–20 Dec".
    private var weekTitle: String {
        let calendar = Calendar.current
        let end = calendar.date(byAdding: .day, value: 6, to: model.weekStart) ?? model.weekStart
        let week = calendar.component(.weekOfYear, from: model.weekStart)
        let range = (model.weekStart..<end).formatted(.interval.day().month(.abbreviated))
        return String(localized: "Week \(week) · \(range)")
    }
}
