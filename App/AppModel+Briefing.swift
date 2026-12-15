import FeaturePlanning
import Foundation
import MinaCore

/// The briefing on top of *Today* (`specs/ux_design.md` §2.1): Mina works it out itself, on every change; the AI
/// note of the morning is the result of the one automation marked `briefing`, set up in the settings.
extension AppModel {
    /// The briefing with the parts the settings turn on (passed in, so the view redraws when they change).
    func dayBriefing(startEarly: Bool, upcoming: Bool) -> DayBriefing {
        DayBriefingBuilder.today(
            snapshot: snapshot, events: calendarAccess == .granted ? todayEvents : [], freeMinutes: freeMinutesToday,
            startEarly: startEarly, upcoming: upcoming)
    }

    /// Today's AI note, if the note automation wrote one.
    var briefingNote: DayBriefingView.Note? { DayBriefingView.Note(run: briefingRun) }

    /// The automation that writes the AI note.
    var briefingAutomation: Automation? { snapshot.automations.first(where: \.briefing) }

    /// Writing the AI note again from *Today*, when the note is turned on: runs its automation now.
    var briefingNoteRewrite: DayBriefingView.NoteRewrite? {
        guard let automation = briefingAutomation, automation.enabled else { return nil }
        return DayBriefingView.NoteRewrite(isRunning: isRunning(automation.id)) { [weak self] in
            self?.runAutomation(automation)
        }
    }

    /// Opens a task of the briefing: on *Today* if it is there, else in its list.
    func openBriefingTask(_ id: ItemID) {
        if let task = snapshot.task(id), PlanningRules().isInToday(task) {
            selection = .today
            selectedTaskID = id
        } else {
            reveal(id)
        }
    }

    func openBriefingMeeting(_ eventID: String) {
        selection = .today
        selectedMeetingID = eventID
    }

    // MARK: The AI note

    /// Turns the AI note on (creating its automation the first time: weekdays at 7:30) or off.
    func setBriefingNote(on: Bool) {
        if var automation = briefingAutomation {
            automation.enabled = on
            update(automation)
        } else if on, !creatingBriefingNote {
            // Until the new automation is in the snapshot, a second click must not add another.
            creatingBriefingNote = true
            perform { store in
                defer { Task { @MainActor in self.creatingBriefingNote = false } }
                _ = try await store.addAutomation(
                    title: String(localized: "Daily briefing note"), prompt: BriefingNote.prompt,
                    schedule: Schedule(days: [1, 2, 3, 4, 5], at: (7, 30)), briefing: true)
                await MainActor.run { self.scheduleAutomations() }
            }
        }
    }

    /// The time of day the note is written, in minutes (its first time); nil if its schedule has none, as a custom
    /// cron expression.
    var briefingNoteMinutes: Int? { briefingAutomation?.schedule.spec?.times.first }

    func setBriefingNote(minutes: Int) {
        guard var automation = briefingAutomation else { return }
        let days = automation.schedule.spec?.days ?? [1, 2, 3, 4, 5]
        automation.schedule = Schedule(spec: ScheduleSpec(days: days, times: [minutes]))
        update(automation)
    }

    func setBriefingNote(prompt: String) {
        guard var automation = briefingAutomation, automation.prompt != prompt else { return }
        automation.prompt = prompt
        update(automation)
    }

    /// The briefing automation of before: its prompt asked for the whole briefing, which Mina now writes itself.
    /// A prompt still the old template becomes the note's; one the user changed stays.
    func adoptBriefingAutomation() {
        guard var automation = briefingAutomation, BriefingNote.isLegacyTemplate(automation.prompt),
            !adoptedAutomations.contains(automation.id)
        else { return }
        adoptedAutomations.insert(automation.id)
        automation.prompt = BriefingNote.prompt
        update(automation)
    }
}
