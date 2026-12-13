import DesignSystem
import FeatureSessions
import MinaCore
import SwiftUI

/// A session's terminal in its own window (detached from the task's detail). Closing the window brings the terminal
/// back into the detail; the session keeps running either way.
struct TerminalWindow: View {
    let model: AppModel
    let id: UUID
    @Environment(\.minaPalette) private var palette

    var body: some View {
        let record = model.sessions.sessions.first { $0.id == id }
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "terminal")
                    .symbolEffect(.variableColor.iterative, options: .repeating, isActive: record?.state == .running)
                Text(record?.state.label ?? String(localized: "Ended")).font(.callout.weight(.semibold))
                Spacer()
                if let record, record.state.isActive, model.terminals.isRunning(record.id) {
                    Button("Stop", role: .destructive) { model.stopSession(record) }
                        .help("End the session's process")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(palette.elevated)
            SessionTerminalView(store: model.terminals, id: id)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(palette.deep)
        }
        .frame(minWidth: 480, minHeight: 300)
        .navigationTitle(record.flatMap { model.snapshot.task($0.taskID)?.title } ?? String(localized: "Session"))
        .onAppear { model.detachedTerminals.insert(id) }
        .onDisappear { model.detachedTerminals.remove(id) }
    }
}
