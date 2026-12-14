import DesignSystem
import MinaCore
import SwiftUI

/// The detail of one automation: title, trigger, prompt, contexts (they say which Mac runs it), run now or stop, and
/// its runs (`specs/projectidea.md` §5.4). Pure: the automation in, every change out through `onChange`.
public struct AutomationDetailView<ContextSection: View>: View {
    let automation: Automation
    let runs: [AutomationRun]
    let isRunning: Bool
    /// Why no Mac runs it as its contexts stand, if so.
    let hostWarning: String?
    let contextSection: ContextSection
    let onChange: (Automation) -> Void
    let onRunNow: () -> Void
    let onStop: () -> Void
    let onContinue: (AutomationRun) -> Void
    let onDelete: () -> Void

    @Environment(\.minaPalette) var palette
    @State private var title = ""
    @State private var prompt = ""
    @FocusState private var promptFocused: Bool

    public init(
        automation: Automation, runs: [AutomationRun], isRunning: Bool, hostWarning: String? = nil,
        onChange: @escaping (Automation) -> Void, onRunNow: @escaping () -> Void, onStop: @escaping () -> Void,
        onContinue: @escaping (AutomationRun) -> Void, onDelete: @escaping () -> Void,
        @ViewBuilder contextSection: () -> ContextSection
    ) {
        self.automation = automation
        self.runs = runs
        self.isRunning = isRunning
        self.hostWarning = hostWarning
        self.contextSection = contextSection()
        self.onChange = onChange
        self.onRunNow = onRunNow
        self.onStop = onStop
        self.onContinue = onContinue
        self.onDelete = onDelete
    }

    public var body: some View {
        Form {
            Section {
                TextField("Title", text: $title, prompt: Text("Title"))
                    .labelsHidden()
                    .font(.title2.weight(.semibold))
                    .textFieldStyle(.plain)
                    .onSubmit(commitTitle)
                Toggle("Enabled", isOn: binding(\.enabled))
                    .help("Turned off, the automation keeps its runs but does not run on its schedule")
            }
            promptSection
            Section {
                contextSection
                if let hostWarning {
                    Label(hostWarning, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(palette.warning)
                        .font(.callout)
                }
            } header: {
                Text("Contexts")
            } footer: {
                Text("A context that names a Mac and allows running there decides where the automation runs.")
                    .font(.caption)
                    .foregroundStyle(palette.text2)
            }
            triggerSection
            runSection
            runsSection
            Section {
                Button("Delete Automation", role: .destructive, action: onDelete)
                    .help("Delete the automation; its past runs stay")
            }
        }
        .formStyle(.grouped)
        .onAppear {
            title = automation.title
            prompt = automation.prompt
        }
        .onChange(of: automation) { old, new in
            if old.id != new.id || title == old.title { title = new.title }
            if old.id != new.id || prompt == old.prompt { prompt = new.prompt }
        }
        .onChange(of: promptFocused) { _, focused in if !focused { commitPrompt() } }
        .onDisappear {
            commitTitle()
            commitPrompt()
        }
    }

    private var promptSection: some View {
        Section {
            TextEditor(text: $prompt)
                .font(.body)
                .frame(minHeight: 120)
                .focused($promptFocused)
                .overlay(alignment: .topLeading) {
                    if prompt.isEmpty {
                        Text("What should the agent do each time? For example: Check the alerts channel …")
                            .foregroundStyle(palette.text2)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
                .help("The prompt the agent gets each run, together with the contexts below")
        } header: {
            Text("Prompt")
        }
    }

    private var runSection: some View {
        Section("Run") {
            Toggle("Shows on Today as the briefing", isOn: binding(\.briefing))
                .help("The latest result of this automation shows on top of Today")
            HStack {
                TimelineView(.everyMinute) { context in
                    Text(
                        AutomationFormat.nextRun(
                            automation.schedule.next(after: context.date), now: context.date,
                            enabled: automation.enabled)
                    )
                    .foregroundStyle(palette.text2)
                }
                Spacer()
                if isRunning {
                    Button("Stop", role: .destructive, action: onStop)
                        .help("Stop the running run")
                } else {
                    Button("Run Now", action: onRunNow)
                        .help("Run the automation now, outside the schedule")
                }
            }
        }
    }

    private var runsSection: some View {
        Section("Runs") {
            if runs.isEmpty {
                Text("No runs yet. Run Now starts the first one.")
                    .font(.caption)
                    .foregroundStyle(palette.text2)
            }
            ForEach(AutomationFormat.newestFirst(runs)) { run in
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 8) {
                        RunResultText(run: run)
                        Button("Continue as Session") { onContinue(run) }
                            .disabled(run.session == nil)
                            .help(
                                run.session == nil
                                    ? "This run has no Claude Code session to resume"
                                    : "Resume the run as an interactive session to ask follow-up questions")
                    }
                    .padding(.vertical, 4)
                } label: {
                    RunSummaryLine(run: run)
                }
            }
        }
    }

    // MARK: Helpers

    func binding<Value>(_ keyPath: WritableKeyPath<Automation, Value>) -> Binding<Value> {
        Binding(get: { automation[keyPath: keyPath] }, set: { value in change { $0[keyPath: keyPath] = value } })
    }

    func change(_ edit: (inout Automation) -> Void) {
        var updated = automation
        edit(&updated)
        if updated != automation { onChange(updated) }
    }

    private func commitPrompt() {
        guard prompt != automation.prompt else { return }
        // A prompt of its own replaces the task an older automation ran.
        change {
            $0.prompt = prompt
            $0.task = nil
        }
    }

    private func commitTitle() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != automation.title else { return }
        change { $0.title = trimmed }
    }
}

#Preview("Daily") {
    AutomationDetailView(
        automation: AutomationFixtures.morning,
        runs: [AutomationFixtures.failedRun, AutomationFixtures.doneRun], isRunning: false, onChange: { _ in },
        onRunNow: {}, onStop: {}, onContinue: { _ in }, onDelete: {},
        contextSection: { Text("Work · own") }
    )
    .frame(width: 480, height: 900)
}

#Preview("Repeating, running") {
    AutomationDetailView(
        automation: AutomationFixtures.alerts, runs: [AutomationFixtures.runningRun], isRunning: true,
        onChange: { _ in }, onRunNow: {}, onStop: {}, onContinue: { _ in }, onDelete: {},
        contextSection: { Text("Ops · own") }
    )
    .frame(width: 480, height: 800)
}

#Preview("No runs, no Mac") {
    AutomationDetailView(
        automation: AutomationFixtures.alerts, runs: [], isRunning: false,
        hostWarning: "No Mac runs it: add a context that names a host", onChange: { _ in }, onRunNow: {},
        onStop: {}, onContinue: { _ in }, onDelete: {},
        contextSection: { EmptyView() }
    )
    .frame(width: 480, height: 720)
}
