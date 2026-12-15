import AppKit
import DesignSystem
import FeatureSessions
import MinaCore
import SwiftUI

/// What Mina does for a task, on top of its detail (specs/ux_design.md §2): start its Claude Code session (in Mina or
/// in a terminal, with or without Remote Control, or resume the last conversation), continue a session linked from
/// a terminal, and review its pull request in Sylvra or on GitHub. Once the session runs, its state shows here and
/// its controls sit above the terminal.
struct TaskActionBar: View {
    let model: AppModel
    let task: TaskItem
    @Environment(\.minaPalette) private var palette
    @AppStorage(TerminalPreferences.externalTerminalKey) private var externalApp = ""

    var body: some View {
        let record = model.sessions.latest(of: task.id)
        let link = PullRequestLink.first(
            in: [task.source?.url, model.snapshot.statuses[task.id]?.pullRequest, task.title, task.body])
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                session(record)
                Spacer(minLength: 8)
                if let link { pullRequest(link) }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) { session(record) }
                if let link { HStack(spacing: 10) { pullRequest(link) } }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [palette.primary.opacity(0.10), palette.tint.opacity(0.04)], startPoint: .leading,
                endPoint: .trailing),
            // Not under the toolbar: the window's title bar keeps its own colour.
            ignoresSafeAreaEdges: []
        )
        .overlay(alignment: .bottom) { Divider() }
    }

    // MARK: The session

    @ViewBuilder private func session(_ record: SessionRecord?) -> some View {
        if let record, record.state.isActive, model.terminals.isRunning(record.id) {
            state(record)
        } else if model.startingSessions.contains(task.id) {
            ProgressView().controlSize(.small)
            Text("Preparing the worktree…").font(.callout).foregroundStyle(palette.text2)
        } else {
            start(record)
            if let linked = model.linkedSession(of: task) {
                Button("Resume in Mina") { model.resumeLinkedSession(linked, taskID: task.id) }
                    .help("Continue the linked session in Mina's terminal (close it in the other terminal first)")
                Button("Open in \(externalTerminal.name)") { model.openLinkedSession(linked) }
                    .help("Continue the linked session in \(externalTerminal.name)")
            }
        }
    }

    private func state(_ record: SessionRecord) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "terminal")
                .symbolEffect(.variableColor.iterative, options: .repeating, isActive: record.state == .running)
                .foregroundStyle(record.state == .needsYou ? palette.warning : palette.primary)
            Text(record.state.label)
                .font(.callout.weight(.semibold))
                .foregroundStyle(record.state == .needsYou ? palette.warning : palette.text)
            if let question = record.question, record.state == .needsYou {
                Text(question).font(.callout).foregroundStyle(palette.text2).lineLimit(1)
            }
        }
    }

    private func start(_ record: SessionRecord?) -> some View {
        let remote = model.snapshot.remoteControl(of: task)
        return HStack(spacing: 4) {
            Button {
                model.startSession(for: task)
            } label: {
                Label(remote.value ? "Start Session with Remote Control" : "Start Session", systemImage: "play.fill")
                    .font(.body.weight(.semibold))
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .help(
                remote.value
                    ? Text(
                        """
                        Start Claude Code for this task, in a worktree of its working repository, with its context. \
                        Remote Control on (\(remote.origin.label)).
                        """)
                    : Text(
                        """
                        Start Claude Code for this task, in a worktree of its working repository, with its context. \
                        Remote Control off (\(remote.origin.label)).
                        """)
            )
            Menu {
                Button(remote.value ? "Start without Remote Control" : "Start with Remote Control") {
                    model.startSession(for: task, remoteControl: !remote.value)
                }
                Button("Start in \(externalTerminal.name)") { model.startSession(for: task, external: true) }
                if let record, record.agentSessionID != nil {
                    Divider()
                    Button("Resume Last Conversation") { model.resumeSession(record) }
                }
            } label: {
                Image(systemName: "chevron.down")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .controlSize(.large)
            .fixedSize()
            .help("Other ways to start: with or without Remote Control, in a terminal, or resume the last conversation")
            .accessibilityLabel("More Ways to Start")
        }
    }

    // MARK: The pull request

    @ViewBuilder private func pullRequest(_ link: PullRequestLink) -> some View {
        Label("\(link.repository) #\(link.number)", systemImage: "arrow.triangle.pull")
            .font(.callout)
            .foregroundStyle(palette.text2)
            .lineLimit(1)
        if let sylvra = Sylvra.app {
            Button {
                NSWorkspace.shared.open(
                    [link.url], withApplicationAt: sylvra, configuration: NSWorkspace.OpenConfiguration())
            } label: {
                Label("Review in Sylvra", systemImage: "eye")
            }
            .controlSize(.large)
            .help("Open this pull request in Sylvra to review it")
        }
        Button {
            NSWorkspace.shared.open(link.url)
        } label: {
            Label("Open on GitHub", systemImage: "safari")
        }
        .controlSize(.large)
        .help("Open the pull request in the browser")
    }

    private var externalTerminal: ExternalTerminal {
        externalApp.isEmpty ? .terminal : .named(externalApp)
    }
}

extension AppModel {
    /// A session started outside Mina on this Mac and linked to the task.
    func linkedSession(of task: TaskItem) -> (session: String, directory: URL)? {
        guard let status = snapshot.statuses[task.id], status.external, status.hostID == host?.id,
            let session = status.session, let directory = status.directory
        else { return nil }
        return (session, URL(filePath: directory, directoryHint: .isDirectory))
    }
}
