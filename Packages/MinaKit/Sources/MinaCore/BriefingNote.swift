import Foundation

/// The note from Claude in the briefing: the prompt of the automation marked `briefing`, and the template of before,
/// whose prompt asked for the whole briefing (`specs/file_formats.md` §8).
public enum BriefingNote {
    public static let prompt = """
        Write a short note for my day, at most three sentences: what matters most today and why, what I should start \
        now to be ready in time, and anything unusual in the calendar. Use plan_read. Mina already lists the meetings \
        and tasks: don't repeat them as a list. Plain text, no greeting.

        """

    /// The template's prompt before the briefing was Mina's own.
    static let legacyPrompt = """
        Write my briefing for today in at most 12 lines: use plan_read (today, and on Mondays the week). \
        What matters most, what should start now to be ready in time, which meetings have no note yet, \
        and whether the planned work fits the free time. Plain Markdown, no greeting.
        """

    /// Whether `prompt` is still the old template, as written or after a task's title was put in front of it (an
    /// automation that ran a task); a prompt the user changed is not.
    public static func isLegacyTemplate(_ prompt: String) -> Bool {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if text == legacyPrompt { return true }
        guard text.hasSuffix("\n\n" + legacyPrompt) else { return false }
        let title = text.dropLast(legacyPrompt.count + 2)
        return !title.isEmpty && !title.contains("\n")
    }
}
