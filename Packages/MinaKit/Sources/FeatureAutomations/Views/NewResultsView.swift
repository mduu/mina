import DesignSystem
import MinaCore
import SwiftUI

/// A new automation result for *Needs you*: the run and its automation's title.
public struct NewResult: Identifiable, Hashable, Sendable {
    public var run: AutomationRun
    public var title: String
    public var id: String { run.id }

    public init(run: AutomationRun, title: String) {
        self.run = run
        self.title = title
    }
}

/// The automation results that wait for review, on top of *Needs you* (`specs/ux_design.md` §2): each with its
/// first lines, *Open*, *Continue as Session* and *Read*. Pure: data in, closures out.
public struct NewResultsView: View {
    let results: [NewResult]
    let onOpen: (NewResult) -> Void
    let onContinue: (NewResult) -> Void
    let onRead: ([NewResult]) -> Void

    @Environment(\.minaPalette) private var palette

    public init(
        results: [NewResult], onOpen: @escaping (NewResult) -> Void, onContinue: @escaping (NewResult) -> Void,
        onRead: @escaping ([NewResult]) -> Void
    ) {
        self.results = results
        self.onOpen = onOpen
        self.onContinue = onContinue
        self.onRead = onRead
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("New automation results").font(.headline)
                Spacer()
                if results.count > 1 {
                    Button("Mark All as Read") { onRead(results) }
                        .controlSize(.small)
                        .help("Every result here counts as read; they stay in the Automations")
                }
            }
            ForEach(results) { result in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(result.title).font(.callout.weight(.semibold)).foregroundStyle(palette.text)
                        RunStateChip(state: result.run.state)
                        Text(result.run.started.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(palette.text2)
                        Spacer()
                    }
                    RunResultText(run: result.run, lineLimit: 3)
                        .onTapGesture { onOpen(result) }
                    HStack(spacing: 8) {
                        Button("Open") { onOpen(result) }
                            .help("Show the automation with this run")
                        Button("Continue as Session") { onContinue(result) }
                            .disabled(result.run.session == nil)
                            .help("Resume the run as an interactive session to answer or follow up")
                        Spacer()
                        Button("Read") { onRead([result]) }
                            .help("This result counts as read; it stays in the Automations")
                    }
                    .controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

#Preview {
    NewResultsView(
        results: [
            NewResult(run: AutomationFixtures.doneRun, title: "Alerts channel"),
            NewResult(run: AutomationFixtures.failedRun, title: "Pull request digest"),
        ], onOpen: { _ in }, onContinue: { _ in }, onRead: { _ in }
    )
    .frame(width: 480)
}
