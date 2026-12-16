import DesignSystem
import MinaCore
import MinaStore
import SwiftUI

/// What runs on the Macs: sessions that wait for you first (with the agent's question), then running ones, then the
/// latest automation results. Running work moves quietly (`specs/ux_design.md` §6.1).
struct MobileRunsList: View {
    let model: MobileModel
    @Environment(\.minaPalette) private var palette

    var body: some View {
        let statuses = model.snapshot.statuses.values.sorted { $0.updated > $1.updated }
        let waiting = statuses.filter { $0.state == .needsYou }
        let running = statuses.filter { $0.state == .running || $0.state == .claimed }
        let earlier = statuses.filter { !$0.state.isActive || $0.state == .idle }
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if !waiting.isEmpty {
                    group("Waiting for you", highlighted: true) {
                        ForEach(waiting, id: \.taskID) {
                            WaitingCard(
                                status: $0, title: title($0), host: host($0),
                                opens: model.snapshot.task($0.taskID) != nil)
                        }
                    }
                }
                if !running.isEmpty {
                    group("Running") { card { ForEach(running, id: \.taskID) { sessionRow($0) } } }
                }
                if !earlier.isEmpty {
                    group("Earlier") { card { ForEach(earlier.prefix(10), id: \.taskID) { sessionRow($0) } } }
                }
                if !model.snapshot.runs.isEmpty {
                    group("Automation results") { ForEach(model.snapshot.runs.prefix(10)) { runCard($0) } }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .minaPage()
        .overlay {
            if statuses.isEmpty, model.snapshot.runs.isEmpty {
                ContentUnavailableView(
                    "Nothing ran yet", systemImage: "desktopcomputer",
                    description: Text("Sessions and automation runs on your Macs show up here."))
            }
        }
        .navigationTitle("Sessions")
        .refreshable { await model.reload() }
    }

    private func group<Content: View>(
        _ title: LocalizedStringKey, highlighted: Bool = false, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.footnote.weight(.bold)).foregroundStyle(highlighted ? palette.warning : palette.text2)
                .padding(.leading, 4)
            content()
        }
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .background(palette.elevated, in: .rect(cornerRadius: 16, style: .continuous))
    }

    /// A session's row; it opens the task when the task is still in the container (status files can outlive it).
    @ViewBuilder private func sessionRow(_ status: HostStatus) -> some View {
        let exists = model.snapshot.task(status.taskID) != nil
        let row = HStack(spacing: 12) {
            if status.state == .running || status.state == .claimed {
                ProgressView().controlSize(.small).tint(palette.primary)
            } else {
                Image(systemName: status.state == .done ? "checkmark.circle.fill" : "circle.dashed")
                    .foregroundStyle(status.state == .failed ? palette.critical : palette.text2)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title(status)).foregroundStyle(palette.text).lineLimit(1)
                Text(
                    "\(status.state.label) · \(host(status)) · \(status.updated.formatted(.relative(presentation: .named)))"
                )
                .font(.caption).foregroundStyle(palette.text2)
            }
            Spacer()
            if exists {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(
                    palette.text2.opacity(0.6))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .contentShape(.rect)
        if exists {
            NavigationLink(value: MobileRoute.task(status.taskID)) { row }.buttonStyle(.plain)
        } else {
            row
        }
    }

    private func runCard(_ run: AutomationRun) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(
                    model.snapshot.automations.first { $0.id == run.automation }?.title
                        ?? String(localized: "Automation")
                )
                .font(.headline)
                Spacer()
                Text(run.started, format: .dateTime.day().month().hour().minute()).font(.caption).foregroundStyle(
                    palette.text2)
            }
            if run.state != .done {
                Text(run.state.label).font(.caption.weight(.semibold))
                    .foregroundStyle(run.state == .failed ? palette.critical : palette.warning)
            }
            if !run.result.isEmpty {
                AgentText.text(run.result).font(.callout).foregroundStyle(palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12).aiAccent()
            }
        }
        .padding(14)
        .background(palette.elevated, in: .rect(cornerRadius: 16, style: .continuous))
    }

    private func title(_ status: HostStatus) -> String {
        model.snapshot.task(status.taskID)?.title ?? String(localized: "Task")
    }
    private func host(_ status: HostStatus) -> String {
        model.snapshot.hosts.first { $0.id == status.hostID }?.name
            ?? String(localized: "a Mac", comment: "Fallback for a host whose name is unknown")
    }
}

/// A session that waits for you: the task, the agent's question with the AI accent, where it runs. A tap opens the
/// task; *Open in Claude* jumps to the session in the Claude app when the Mac reported its Remote Control session.
struct WaitingCard: View {
    let status: HostStatus
    let title: String
    let host: String
    /// Whether the task is still in the container (then the card opens it).
    var opens = true
    @Environment(\.minaPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if opens {
                NavigationLink(value: MobileRoute.task(status.taskID)) { summary }.buttonStyle(.plain)
            } else {
                summary
            }
            if let remote = RemoteSession.url(status.remoteSession) {
                Link(destination: remote) {
                    Label("Open in Claude", systemImage: "arrow.up.forward.app")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.primary)
                .accessibilityHint("Answers this session in the Claude app")
            }
        }
        .padding(14)
        .background(palette.elevated, in: .rect(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(
                palette.warning.opacity(0.5), lineWidth: 1))
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.bubble.fill").foregroundStyle(palette.warning)
                    .symbolEffect(.pulse, options: .repeating)
                Text(title).font(.headline).foregroundStyle(palette.text).lineLimit(2)
            }
            if let question = status.question {
                Text(question).font(.callout).foregroundStyle(palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12).aiAccent()
            }
            Text(
                RemoteSession.url(status.remoteSession) == nil
                    ? "On \(host) · \(status.updated.formatted(.relative(presentation: .named))) · answer on the Mac"
                    : "On \(host) · \(status.updated.formatted(.relative(presentation: .named)))"
            )
            .font(.caption).foregroundStyle(palette.text2)
        }
        .contentShape(.rect)
    }
}
