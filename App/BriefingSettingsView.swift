import DesignSystem
import FeaturePlanning
import MinaCore
import SwiftUI

/// The Briefing tab of the settings: what the briefing on *Today* shows on this Mac, and the AI note Claude adds in
/// the morning (the automation marked `briefing`).
struct BriefingSettingsView: View {
    let model: AppModel
    @AppStorage(BriefingSettings.shownKey) private var shown = true
    @AppStorage(BriefingSettings.startEarlyKey) private var startEarly = true
    @AppStorage(BriefingSettings.upcomingKey) private var upcoming = true
    @AppStorage(BriefingSettings.rewriteOnMeetingChangeKey) private var rewriteOnMeetingChange = true
    @State private var prompt = ""
    @Environment(\.minaPalette) private var palette

    var body: some View {
        Form {
            Section {
                Toggle("Show the briefing on Today", isOn: $shown)
                Toggle("Big tasks due this week, to start early", isOn: $startEarly).disabled(!shown)
                Toggle("What comes up in the next days, when today has room", isOn: $upcoming).disabled(!shown)
            } header: {
                Text("Briefing")
            } footer: {
                Text(
                    """
                    Mina writes the briefing itself from your tasks, meetings and sessions, and keeps it up to date \
                    with every change. These settings are for this Mac.
                    """
                )
                .font(.caption).foregroundStyle(.secondary)
            }
            note
        }
        .formStyle(.grouped)
        .onAppear { prompt = model.briefingAutomation?.prompt ?? BriefingNote.prompt }
        // Changed elsewhere (its automation, another Mac): show it, unless there are unsaved edits here.
        .onChange(of: model.briefingAutomation?.prompt) { old, new in
            if let new, prompt == old ?? BriefingNote.prompt { prompt = new }
        }
    }

    @ViewBuilder private var note: some View {
        let automation = model.briefingAutomation
        Section {
            Toggle(
                "Add a note from Claude every weekday morning",
                isOn: Binding(get: { automation?.enabled ?? false }, set: { model.setBriefingNote(on: $0) }))
            if let automation, automation.enabled {
                if model.hostLine(model.snapshot.effectiveContexts(of: automation)).host == nil {
                    Label(
                        "No Mac writes the note yet: its contexts must name a Mac and allow running. Show Runs to add one.",
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.callout)
                    .foregroundStyle(palette.warning)
                }
                if let minutes = model.briefingNoteMinutes {
                    DatePicker(
                        "At",
                        selection: Binding(
                            get: { Self.date(minutes: minutes) },
                            set: { model.setBriefingNote(minutes: Self.minutes(of: $0)) }),
                        displayedComponents: .hourAndMinute)
                } else {
                    LabeledContent("At", value: automation.schedule.summary)
                }
                Toggle("Write it again when today's meetings change", isOn: $rewriteOnMeetingChange)
                    .help(
                        "When a meeting later today is added, moved, declined or cancelled, Claude writes the note again"
                    )
                VStack(alignment: .leading, spacing: 4) {
                    Text("Prompt").font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: $prompt)
                        .font(.callout)
                        .frame(minHeight: 70)
                    HStack {
                        Spacer()
                        Button("Save Prompt") { model.setBriefingNote(prompt: prompt) }
                            .disabled(prompt == automation.prompt)
                    }
                }
                HStack {
                    Button("Write It Now") { model.runAutomation(automation) }
                        .disabled(model.isRunning(automation.id))
                        .help("Claude writes today's note now")
                    Button("Show Runs") {
                        model.selection = .automations
                        model.selectedAutomationID = automation.id
                    }
                    .help("Opens the note's automation with its runs, contexts and schedule")
                }
            }
        } header: {
            Text("Note from Claude")
        } footer: {
            Text(
                """
                A few sentences on what matters most, written by Claude Code on a Mac its context allows, shown in \
                the briefing with the AI accent. It uses your Claude usage once a day, and again each time today's \
                meetings change, if that is on.
                """
            )
            .font(.caption).foregroundStyle(.secondary)
        }
    }

    private static func date(minutes: Int) -> Date {
        Calendar.current.date(
            bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }

    private static func minutes(of date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}
