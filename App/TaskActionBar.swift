import AppKit
import DesignSystem
import FeatureSessions
import MinaCore
import SwiftUI

/// What Mina does for a task, on top of its detail (specs/ux_design.md §2): start its Claude Code session (in Mina or
/// in a terminal, with or without Remote Control, or resume the last conversation), continue a session linked from
/// a terminal, and review its pull request in Sylvra or on GitHub. A running session's state and controls sit above
/// its terminal instead.
struct TaskActionBar: View {
    let model: AppModel
    let task: TaskItem
    @Environment(\.minaPalette) private var palette
    @AppStorage(TerminalPreferences.externalTerminalKey) private var externalApp = ""

    var body: some View {
        let record = model.sessions.latest(of: task.id)
        // A pull request named by the task itself makes it a review: its actions come first. One a session opened
        // stays behind the session's, and wins over a link that is only mentioned in the notes.
        let opened = PullRequestLink.first(in: [model.snapshot.statuses[task.id]?.pullRequest])
        let review = PullRequestLink.first(in: [task.source?.url, task.title] + (opened == nil ? [task.body] : []))
        let link = review ?? opened
        // A running session shows its state and controls above its terminal; the bar keeps the pull request.
        if !isRunning(record) || link != nil {
            bar(record, link: link, reviewFirst: review != nil)
        }
    }

    private func isRunning(_ record: SessionRecord?) -> Bool {
        guard let record else { return false }
        return record.state.isActive && model.terminals.isRunning(record.id)
    }

    private func bar(_ record: SessionRecord?, link: PullRequestLink?, reviewFirst: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                if let link, reviewFirst {
                    pullRequest(link, prominent: true)
                    Spacer(minLength: 8)
                    session(record, prominent: false)
                } else {
                    session(record, prominent: true)
                    Spacer(minLength: 8)
                    if let link { pullRequest(link, prominent: false) }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                if let link, reviewFirst {
                    HStack(spacing: 10) { pullRequest(link, prominent: true) }
                    HStack(spacing: 10) { session(record, prominent: false) }
                } else {
                    HStack(spacing: 10) { session(record, prominent: true) }
                    if let link { HStack(spacing: 10) { pullRequest(link, prominent: false) } }
                }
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

    @ViewBuilder private func session(_ record: SessionRecord?, prominent: Bool) -> some View {
        if isRunning(record) {
            EmptyView()
        } else if model.startingSessions.contains(task.id) {
            ProgressView().controlSize(.small)
            Text("Preparing the worktree…").font(.callout).foregroundStyle(palette.text2)
        } else {
            start(record, prominent: prominent)
            if let linked = model.linkedSession(of: task) {
                Button("Resume in Mina") { model.resumeLinkedSession(linked, taskID: task.id) }
                    .help("Continue the linked session in Mina's terminal (close it in the other terminal first)")
                Button("Open in \(externalTerminal.name)") { model.openLinkedSession(linked) }
                    .help("Continue the linked session in \(externalTerminal.name)")
            }
        }
    }

    private func start(_ record: SessionRecord?, prominent: Bool) -> some View {
        let remote = model.snapshot.remoteControl(of: task)
        return HStack(spacing: 4) {
            Button {
                model.startSession(for: task)
            } label: {
                Label(remote.value ? "Start Session with Remote Control" : "Start Session", systemImage: "play.fill")
                    .font(prominent ? .body.weight(.semibold) : .body)
                    .padding(.horizontal, prominent ? 4 : 0)
            }
            .buttonStyle(ProminenceStyle(prominent: prominent))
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

    /// The prominent button is *Review in Sylvra*, or *Open on GitHub* without Sylvra.
    @ViewBuilder private func pullRequest(_ link: PullRequestLink, prominent: Bool) -> some View {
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
                    .font(prominent ? .body.weight(.semibold) : .body)
            }
            .buttonStyle(ProminenceStyle(prominent: prominent))
            .controlSize(.large)
            .help("Open this pull request in Sylvra to review it")
        }
        Button {
            NSWorkspace.shared.open(link.url)
        } label: {
            Label("Open on GitHub", systemImage: "safari")
                .font(prominent && Sylvra.app == nil ? .body.weight(.semibold) : .body)
        }
        .buttonStyle(ProminenceStyle(prominent: prominent && Sylvra.app == nil))
        .controlSize(.large)
        .help("Open the pull request in the browser")
    }

    private var externalTerminal: ExternalTerminal {
        externalApp.isEmpty ? .terminal : .named(externalApp)
    }
}

/// The bar's one prominent button; the others bordered.
private struct ProminenceStyle: PrimitiveButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        if prominent {
            Button(configuration).buttonStyle(.borderedProminent)
        } else {
            Button(configuration).buttonStyle(.bordered)
        }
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
