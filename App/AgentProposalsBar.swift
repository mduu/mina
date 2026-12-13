import DesignSystem
import MinaCore
import MinaStore
import SwiftUI

/// What agents proposed for a task (specs/file_formats.md §1: agents propose, the user decides), with the AI accent:
/// proposed steps and estimate to accept, notes to read and dismiss, a linked pull request to open.
struct AgentProposalsBar: View {
    let model: AppModel
    let status: HostStatus
    @State private var showsNotes = false
    @Environment(\.minaPalette) private var palette

    var body: some View {
        let steps = Self.section("Proposed steps", in: status.body)
        let notes = Self.section("Notes", in: status.body)
        if !steps.isEmpty || !notes.isEmpty || status.proposedEstimate != nil || status.pullRequest != nil {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").foregroundStyle(palette.primary)
                Text("From Claude").font(.caption.weight(.semibold))
                if !steps.isEmpty {
                    Button("Accept \(steps.split(separator: "\n").count) steps") { model.acceptProposedSteps(status) }
                        .help(steps)
                }
                if let estimate = status.proposedEstimate {
                    Button("Estimate \(estimate)") { model.acceptProposedEstimate(status) }
                        .help("Take Claude's estimate into the task")
                }
                if !notes.isEmpty {
                    Button("Notes") { showsNotes = true }
                        .popover(isPresented: $showsNotes) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(notes).textSelection(.enabled).frame(maxWidth: 360, alignment: .leading)
                                Button("Dismiss") {
                                    model.dismissAgentNotes(status)
                                    showsNotes = false
                                }
                            }
                            .padding(14)
                            .aiAccent()
                            .padding(6)
                        }
                }
                if let url = status.pullRequest.flatMap(URL.init(string:)) {
                    Link(destination: url) { Label("Pull request", systemImage: "arrow.triangle.pull") }
                }
                Spacer()
            }
            .font(.caption)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .aiAccent()
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        }
    }

    /// The text under `## heading` of an agent body.
    static func section(_ heading: String, in body: String) -> String {
        ContainerStore.removingSection(heading, from: body).section.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
