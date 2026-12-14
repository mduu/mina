import DesignSystem
import FeatureSessions
import MinaCore
import SwiftUI

/// The session part of a task's detail (specs/ux_design.md §2): state, actions and the terminal.
struct SessionPane: View {
    let model: AppModel
    let task: TaskItem
    @Environment(\.minaPalette) private var palette
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @AppStorage(TerminalPreferences.externalTerminalKey) private var externalApp = ""

    var body: some View {
        let record = model.sessions.latest(of: task.id)
        VStack(spacing: 0) {
            if let status = model.snapshot.statuses[task.id] {
                AgentProposalsBar(model: model, status: status)
            }
            if let link = PullRequestLink.first(
                in: [task.source?.url, model.snapshot.statuses[task.id]?.pullRequest, task.title, task.body])
            {
                PullRequestBar(link: link)
                Divider()
            }
            HStack(spacing: 10) {
                Image(systemName: "terminal")
                    .symbolEffect(.variableColor.iterative, options: .repeating, isActive: record?.state == .running)
                if let record {
                    Text(record.state.label).font(.callout.weight(.semibold))
                        .foregroundStyle(record.state == .needsYou ? palette.warning : palette.text)
                    if model.remoteSessions.contains(record.id), record.state.isActive {
                        Label("Remote Control", systemImage: "iphone.radiowaves.left.and.right")
                            .font(.caption).foregroundStyle(palette.primary).lineLimit(1).fixedSize()
                            .help("Also open in the Claude app and on claude.ai/code under the task's name")
                    }
                    if let question = record.question, record.state == .needsYou {
                        Text(question).font(.callout).foregroundStyle(palette.text2).lineLimit(1)
                    }
                } else if linkedSession != nil {
                    Text("Session in a terminal").font(.callout.weight(.semibold)).lineLimit(1).fixedSize()
                        .help(
                            "A Claude Code session started outside Mina and linked to this task (/mina-link, /mina-start)"
                        )
                } else {
                    Text("No session yet").font(.callout).foregroundStyle(palette.text2)
                }
                Spacer()
                if record?.state.isActive != true, let linked = linkedSession {
                    Button("Resume in Mina") { model.resumeLinkedSession(linked, taskID: task.id) }
                        .help("Continue the linked session in Mina's terminal (close it in the other terminal first)")
                    Button("Open in \(externalTerminal.name)") { model.openLinkedSession(linked) }
                        .help("Continue the linked session in \(externalTerminal.name)")
                }
                actions(record)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(palette.elevated)
            let area = model.sessionArea(of: record)
            if let record, area == .window {
                VStack(spacing: 8) {
                    Text("The terminal is open in its own window.").font(.callout).foregroundStyle(
                        palette.term.opacity(0.8))
                    Button("Bring Back") { dismissWindow(id: "terminal", value: record.id) }
                        .help("Close the window and show the terminal here again")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.deep)
                .environment(\.colorScheme, .dark)
            } else if let record, area == .terminal {
                SessionTerminalView(store: model.terminals, id: record.id)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(palette.deep)
            } else if let record, area == .resume {
                VStack(spacing: 8) {
                    Text(
                        record.state == .limited
                            ? "The Claude limit was reached." : "This session ended when Mina quit."
                    )
                    .foregroundStyle(palette.term)
                    Button("Resume") { model.resumeSession(record) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.deep)
            }
        }
    }

    @ViewBuilder private func runningActions(_ record: SessionRecord) -> some View {
        if !model.detachedTerminals.contains(record.id) {
            Button {
                openWindow(id: "terminal", value: record.id)
            } label: {
                Image(systemName: "macwindow.on.rectangle")
            }
            .help("Open the terminal in its own window")
            .accessibilityLabel("Open in Window")
        }
        Button("Continue in \(externalTerminal.name)…") { model.continueExternally(record) }
            .help(
                "Resume this session in \(externalTerminal.name); it ends here. Choose the app in Settings › Sessions"
            )
        Menu {
            Button("Restart with This Conversation") { model.restartSession(record, keepConversation: true) }
                .disabled(record.agentSessionID == nil)
            Button("Restart Fresh") { model.restartSession(record, keepConversation: false) }
        } label: {
            Label("Restart", systemImage: "arrow.clockwise")
        }
        .fixedSize()
        .help("End this session and start it again: with this conversation, or fresh from the task and its contexts")
        Button("Stop", role: .destructive) { model.stopSession(record) }
            .help("End the session's process")
    }

    /// A session started outside Mina on this Mac and linked to the task.
    private var linkedSession: (session: String, directory: URL)? {
        guard let status = model.snapshot.statuses[task.id], status.external, status.hostID == model.host?.id,
            let session = status.session, let directory = status.directory
        else { return nil }
        return (session, URL(filePath: directory, directoryHint: .isDirectory))
    }

    private var externalTerminal: ExternalTerminal {
        externalApp.isEmpty ? .terminal : .named(externalApp)
    }

    @ViewBuilder private func actions(_ record: SessionRecord?) -> some View {
        if let record, record.state.isActive, model.terminals.isRunning(record.id) {
            runningActions(record)
        } else if model.startingSessions.contains(task.id) {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Preparing the worktree…").font(.callout).foregroundStyle(palette.text2)
            }
        } else {
            let remote = model.snapshot.remoteControl(of: task)
            Menu {
                Button(remote.value ? "Start without Remote Control" : "Start with Remote Control") {
                    model.startSession(for: task, remoteControl: !remote.value)
                }
                if let record, record.agentSessionID != nil {
                    Button("Resume Last Conversation") { model.resumeSession(record) }
                        .help("Continue the last session's conversation instead of starting a new one")
                }
            } label: {
                Label(remote.value ? "Start Session with Remote Control" : "Start Session", systemImage: "play.fill")
            } primaryAction: {
                model.startSession(for: task)
            }
            .fixedSize()
            .help(
                remote.value
                    ? Text(
                        """
                        Start Claude Code for this task, in a worktree of its working repository, with its context. \
                        Remote Control on (\(remote.origin.label)); the arrow starts it the other way.
                        """)
                    : Text(
                        """
                        Start Claude Code for this task, in a worktree of its working repository, with its context. \
                        Remote Control off (\(remote.origin.label)); the arrow starts it the other way.
                        """)
            )
        }
    }
}

/// The menu bar's list of running sessions (specs/session_host.md §2.1): each with Stop, and Stop All.
struct RunningSessionsMenu: View {
    let model: AppModel
    @Environment(\.minaPalette) private var palette

    var body: some View {
        let active = model.sessions.active
        let runs = model.activeAutomationRuns
        if !active.isEmpty || !runs.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Running").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Button("Stop All") { model.stopAllWork() }.font(.caption)
                        .help("Stop every session and automation run on this Mac")
                }
                ForEach(active) { record in
                    RunningRow(
                        title: model.snapshot.task(record.taskID)?.title ?? String(localized: "Session"),
                        started: record.started,
                        color: record.state == .needsYou ? palette.warning : palette.primary, help: "Stop this session",
                        open: {
                            model.reveal(record.taskID)
                            NSApp.activate()
                        }, stop: { model.stopSession(record) })
                }
                ForEach(runs, id: \.run.id) { automation, run in
                    RunningRow(
                        title: automation.title, started: run.started, color: palette.secondary,
                        help: "Stop this automation run",
                        open: {
                            model.selection = .automations
                            model.selectedAutomationID = automation.id
                            NSApp.activate()
                        }, stop: { model.stopAutomation(automation) })
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Divider()
        }
    }
}

/// One running session or automation run in the menu bar: open it, or stop it.
private struct RunningRow: View {
    let title: String
    let started: Date
    let color: Color
    let help: LocalizedStringKey
    let open: () -> Void
    let stop: () -> Void

    var body: some View {
        HStack {
            Circle().fill(color).frame(width: 7, height: 7)
            Button(title, action: open).buttonStyle(.plain).lineLimit(1)
            Spacer()
            Text(started, style: .relative).font(.caption).foregroundStyle(.secondary)
            Button(action: stop) { Image(systemName: "stop.circle") }
                .buttonStyle(.plain).help(help)
        }
    }
}
