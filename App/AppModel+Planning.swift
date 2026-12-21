import AppKit
import FeatureLists
import FeaturePlanning
import Foundation
import MinaCore
import Platform

/// Calendar, notifications and meeting notes (specs/architecture.md §15).
extension AppModel {
    // MARK: Calendar

    /// Settings of this device: which calendars are mine, and their group.
    static let myCalendarsKey = CalendarChoice.myCalendarsKey
    static let calendarGroupsKey = "calendarGroups"

    func startPlanning() async {
        calendarAccess = await calendarSource.authorizationStatus()
        if calendarAccess == .granted { await refreshCalendar() }
        calendarTask = Task { [weak self] in
            guard let self else { return }
            for await _ in calendarSource.changes() { await self.refreshCalendar() }
        }
        watchCalendarTriggers()
        (scheduler as? UserNotificationScheduler)?.onAction = { [weak self] action, taskID in
            self?.handleNotification(action, taskID: taskID)
        }
        _ = await scheduler.requestAuthorization()
        rescheduleNotifications()
    }

    func requestCalendarAccess() async {
        calendarAccess = await calendarSource.requestAccess()
        await refreshCalendar()
    }

    func refreshCalendar() async {
        calendars = await calendarSource.calendars()
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: 21, to: start) ?? start
        let previous = events
        events = await calendarSource.events(from: start, to: end, calendarIDs: activeCalendarIDs)
            .sorted { $0.start < $1.start }
        if calendarRead { meetingsRead(previous: previous) }
        calendarRead = calendarAccess == .granted
        await refreshWeek()
        rescheduleNotifications()
    }

    /// *Refresh Calendar*: asks the calendar's servers for changes and reads the calendar again.
    func syncCalendar() {
        guard calendarAccess == .granted, !isRefreshingCalendar else { return }
        isRefreshingCalendar = true
        Task {
            // Long enough to see that something happened, also when the read is instant.
            async let shown: Void? = try? Task.sleep(for: .milliseconds(600))
            await refreshCalendarSources(throttled: false)
            _ = await shown
            isRefreshingCalendar = false
        }
    }

    /// Accounts such as Exchange fetch changes on their own schedule; asking them makes a deleted meeting go now.
    /// What they fetch later arrives as a change of the calendar database.
    func refreshCalendarSources(throttled: Bool) async {
        guard calendarAccess == .granted else { return }
        let now = Date()
        if throttled, let last = lastCalendarSourcesRefresh, now.timeIntervalSince(last) < 60 { return }
        lastCalendarSourcesRefresh = now
        await calendarSource.refreshSources()
        await refreshCalendar()
    }

    /// Events instead of polling: Mina becomes active, the Mac wakes, a new day begins.
    private func watchCalendarTriggers() {
        calendarTriggers.forEach { $0.cancel() }
        let triggers = [
            CalendarTrigger(center: .default, name: NSApplication.didBecomeActiveNotification, throttled: true),
            CalendarTrigger(center: NSWorkspace.shared.notificationCenter, name: NSWorkspace.didWakeNotification),
            CalendarTrigger(center: .default, name: .NSCalendarDayChanged),
        ]
        calendarTriggers = triggers.map { trigger in
            Task { [weak self] in
                for await _ in trigger.center.notifications(named: trigger.name) {
                    await self?.refreshCalendarSources(throttled: trigger.throttled)
                }
            }
        }
    }

    // MARK: The note from Claude after a calendar change

    /// Today's meetings changed: the note from Claude is written again a little later, so that a few changes in a row
    /// give one run.
    private func meetingsRead(previous: [CalendarEvent]) {
        guard BriefingNoteTrigger.meetingsChanged(from: previous, to: events, now: Date()) else { return }
        briefingRewriteTask?.cancel()
        briefingRewriteTask = Task { [weak self] in
            try? await Task.sleep(for: BriefingNoteTrigger.delay)
            guard !Task.isCancelled else { return }
            self?.rewriteBriefingNoteIfDue()
        }
    }

    private func rewriteBriefingNoteIfDue() {
        guard let automation = briefingAutomation else { return }
        // A run under way may have read the calendar before the change: try again after it.
        if isRunning(automation.id) {
            briefingRewriteTask = Task { [weak self] in
                try? await Task.sleep(for: BriefingNoteTrigger.delay)
                guard !Task.isCancelled else { return }
                self?.rewriteBriefingNoteIfDue()
            }
            return
        }
        let enabled =
            UserDefaults.standard.object(forKey: BriefingSettings.rewriteOnMeetingChangeKey) as? Bool ?? true
        let written = briefingRun.map { $0.finished ?? $0.started }
        guard
            BriefingNoteTrigger.shouldRewrite(
                enabled: enabled, automationEnabled: automation.enabled, noteWritten: written, now: Date())
        else { return }
        runAutomation(automation, byHand: false)
    }

    static func loadMyCalendarIDs() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: myCalendarsKey) ?? [])
    }

    static func loadCalendarGroups() -> [String: ItemID] {
        (UserDefaults.standard.dictionary(forKey: calendarGroupsKey) as? [String: String] ?? [:]).compactMapValues(
            ItemID.init)
    }

    /// The calendars that count as mine: those the user picked, or, until they pick, every one that is not a
    /// subscription (not stored, so calendars added later still count until the user picks).
    var activeCalendarIDs: Set<String> {
        guard myCalendarIDs.isEmpty, !UserDefaults.standard.bool(forKey: CalendarChoice.chosenKey) else {
            return myCalendarIDs
        }
        return Set(calendars.filter { !$0.isSubscribed }.map(\.id))
    }

    func setCalendar(_ id: String, mine: Bool) {
        var ids = activeCalendarIDs
        if mine { ids.insert(id) } else { ids.remove(id) }
        UserDefaults.standard.set(true, forKey: CalendarChoice.chosenKey)
        myCalendarIDs = ids
        Task { await refreshCalendar() }
    }

    func setCalendar(_ id: String, group: ItemID?) {
        var groups = calendarGroups
        groups[id] = group
        calendarGroups = groups
    }

    /// Today's meetings of my calendars.
    var todayEvents: [CalendarEvent] {
        events.filter { Calendar.current.isDateInToday($0.start) }
    }

    /// Free minutes between today's meetings, nil without calendar access.
    var freeMinutesToday: Int? {
        calendarAccess == .granted ? DayCapacity().freeMinutes(on: Date(), events: todayEvents, now: Date()) : nil
    }

    /// The current meeting, or else the next one today.
    var currentOrNextMeeting: CalendarEvent? {
        let now = Date()
        return todayEvents.first { $0.isBusy && $0.end > now }
    }

    // MARK: Meeting notes

    /// The note linked to this occurrence: its own note, or the open note of its series.
    func meetingNote(for event: CalendarEvent) -> TaskItem? {
        snapshot.meetingNote(for: event)
    }

    var notedEventIDs: Set<String> {
        Set(todayEvents.filter { meetingNote(for: $0) != nil }.map(\.id))
    }

    /// Opens the floating note window of a meeting, writing the note first if it has none.
    func openMeetingNote(for event: CalendarEvent) {
        createMeetingNote(for: event) { [weak self] note in
            guard let self else { return }
            self.meetingNoteWindow.show(noteID: note.id, model: self)
        }
    }

    /// Writes a meeting's note if it has none yet, then hands it on.
    func createMeetingNote(for event: CalendarEvent, then: @escaping @MainActor (TaskItem) -> Void = { _ in }) {
        if let note = meetingNote(for: event) {
            then(note)
            return
        }
        let target = meetingList(for: event)
        let recurring = events.filter { $0.externalID == event.externalID }.count > 1
        perform { store in
            let note = try await store.addMeetingNote(for: event, series: recurring, in: target)
            await MainActor.run { then(note) }
        }
    }

    /// Starts a session for a meeting: on its note (written first if there is none), with the meeting's details in
    /// the prompt and, if chosen, one more context added to the note.
    func startMeetingSession(for event: CalendarEvent, context: ItemID?, external: Bool) {
        let details = SessionPrompt.meeting(event)
        createMeetingNote(for: event) { [weak self] note in
            guard let self else { return }
            var task = note
            if let context, !snapshot.effectiveContexts(of: note).contains(where: { $0.id == context }) {
                task.contexts = task.contexts.adding(context)
                update(task)
            }
            startSession(for: task, extraPrompt: details, external: external, reveal: false)
        }
    }

    /// The selected meeting, from the loaded days and the shown week.
    var selectedMeeting: CalendarEvent? {
        guard let id = selectedMeetingID else { return nil }
        return (events + weekEvents).first { $0.id == id }
    }

    /// A list called "Meetings" in the calendar's group, else the Inbox.
    private func meetingList(for event: CalendarEvent) -> ListRef {
        let group = calendarGroups[event.calendarID]
        let candidates = snapshot.lists.filter { $0.title.localizedCaseInsensitiveContains("meeting") }
        if let list = candidates.first(where: { $0.group == group }) ?? candidates.first { return .list(list.id) }
        return .inbox
    }

    /// The calendar's occurrence a note belongs to, from the loaded days and the shown week.
    func event(for note: TaskItem) -> CalendarEvent? {
        guard let link = note.meeting else { return nil }
        return (events + weekEvents).first { link.matches($0) }
    }

    /// Ticks off a meeting note; a series note moves to the next occurrence.
    func finishMeetingNote(_ note: TaskItem) {
        guard let link = note.meeting else { return toggle(note) }
        let next = events.first { $0.externalID == link.event && $0.start > link.at.addingTimeInterval(60) }?.start
        perform { try await $0.completeMeetingNote(note.id, nextOccurrence: next) }
    }

    // MARK: Notifications

    func rescheduleNotifications() {
        // All loaded meetings (21 days), not only today's: a meeting tomorrow morning needs its reminder even when
        // Mina does not plan again overnight; the planner keeps the nearest ones.
        let meetings = events.compactMap { event in meetingNote(for: event).map { (event, $0.id) } }
        let planned = NotificationPlanner.plan(tasks: snapshot.allTasks, meetingsWithNotes: meetings)
        let scheduler = scheduler
        Task { await scheduler.replaceAll(with: planned) }
    }

    private func handleNotification(_ action: NotificationAction, taskID: ItemID?) {
        guard let taskID, let task = snapshot.task(taskID) else { return }
        switch action {
        case .done:
            // Done, not a toggle: the task may already be done on another device.
            if !task.isDone {
                perform { try await $0.setDone(taskID, true) }
                Task { await cleanUpWorktrees(only: taskID, done: taskID) }
            }
        case .snooze:
            var snoozed = task
            snoozed.reminders.append(.at(.moment(Date().addingTimeInterval(3600))))
            update(snoozed)
        case .open:
            if task.meeting != nil {
                meetingNoteWindow.show(noteID: task.id, model: self)
            } else {
                reveal(task.id)
            }
        }
    }
}

/// A system event after which Mina asks the calendar's servers for changes; `throttled`: at most once a minute.
private struct CalendarTrigger {
    let center: NotificationCenter
    let name: Notification.Name
    var throttled = false
}
