import FeaturePlanning
import Foundation
import MinaCore

/// The week calendar: which week it shows, that week's meetings and planning by dragging tasks onto days.
extension AppModel {
    /// The shown days: all seven, or Monday to Friday with `workWeek` (weekend days by the locale's calendar).
    func weekDays(workWeek: Bool) -> [WeekDayPlan] {
        let days = WeekPlan().days(
            from: weekStart, events: calendarAccess == .granted ? weekEvents : nil, tasks: snapshot.allTasks)
        return workWeek ? days.filter { !Calendar.current.isDateInWeekend($0.date) } : days
    }

    /// Shows the week `offset` weeks from the one shown; 0 goes back to this week.
    func showWeek(_ offset: Int) {
        weekStart =
            offset == 0
            ? WeekPlan().weekStart(of: Date())
            : Calendar.current.date(byAdding: .weekOfYear, value: offset, to: weekStart) ?? weekStart
        Task { await refreshWeek() }
    }

    /// Reads the shown week's meetings from the calendar (only that week: the 21 days ahead don't cover past weeks).
    func refreshWeek() async {
        guard calendarAccess == .granted else {
            weekEvents = []
            return
        }
        let start = weekStart
        let end = Calendar.current.date(byAdding: .day, value: 7, to: start) ?? start
        let fetched = await calendarSource.events(from: start, to: end, calendarIDs: activeCalendarIDs)
        guard start == weekStart else { return }
        weekEvents = fetched.sorted { $0.start < $1.start }
        if let pending = pendingMeetingSelection, let meeting = weekEvents.first(where: { $0.externalID == pending }) {
            selectedMeetingID = meeting.id
            pendingMeetingSelection = nil
        }
    }

    /// Moves dropped tasks to a day (and a time when dropped on the grid); false when nothing was a task.
    func plan(_ ids: [ItemID], on day: Date, minute: Int?) -> Bool {
        let plan = WeekPlan()
        let tasks = ids.compactMap(snapshot.task)
        tasks.forEach { update(plan.moved($0, droppedOn: day, minute: minute)) }
        return !tasks.isEmpty
    }
}
