import FeaturePlanning
import Foundation
import MinaCore

/// The briefing on top of *Today* (`specs/ux_design.md` §2.1): Mina works it out itself, on every change; the AI
/// note of the morning is the result of the one automation marked `briefing`, set up in the settings.
extension AppModel {
    var dayBriefing: DayBriefing {
        var builder = DayBriefingBuilder(
            snapshot: snapshot, events: calendarAccess == .granted ? todayEvents : [], freeMinutes: freeMinutesToday)
        builder.includesStartEarly = BriefingSettings.isOn(BriefingSettings.startEarlyKey)
        builder.includesUpcoming = BriefingSettings.isOn(BriefingSettings.upcomingKey)
        return builder.build()
    }

    /// Today's AI note, if the note automation wrote one.
    var briefingNote: DayBriefingView.Note? {
        guard let run = briefingRun else { return nil }
        let text = run.result.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : DayBriefingView.Note(text: text, written: run.finished ?? run.started)
    }

    /// The automation that writes the AI note.
    var briefingAutomation: Automation? { snapshot.automations.first(where: \.briefing) }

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

    static let briefingNotePrompt = """
        Write a short note for my day, at most three sentences: what matters most today and why, what I should start \
        now to be ready in time, and anything unusual in the calendar. Use plan_read. Mina already lists the meetings \
        and tasks: don't repeat them as a list. Plain text, no greeting.

        """

    /// Turns the AI note on (creating its automation the first time: weekdays at 7:30) or off.
    func setBriefingNote(on: Bool) {
        if var automation = briefingAutomation {
            automation.enabled = on
            update(automation)
        } else if on {
            perform { store in
                _ = try await store.addAutomation(
                    title: String(localized: "Daily briefing note"), prompt: Self.briefingNotePrompt,
                    schedule: Schedule(days: [1, 2, 3, 4, 5], at: (7, 30)), briefing: true)
                await MainActor.run { self.scheduleAutomations() }
            }
        }
    }

    /// The time of day the note is written, in minutes; nil if its schedule is not a plain daily time.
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
        guard var automation = briefingAutomation,
            automation.prompt.hasPrefix("Write my briefing for today in at most 12 lines")
        else { return }
        automation.prompt = Self.briefingNotePrompt
        update(automation)
    }
}
