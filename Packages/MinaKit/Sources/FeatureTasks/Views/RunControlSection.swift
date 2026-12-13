import DesignSystem
import MinaCore
import SwiftUI

/// The session section of a task on the iPhone: start it on its Mac, see that it waits or runs, or why it can't.
/// Pure: `onSetRun` marks the task to run or takes the mark back.
struct RunControlSection: View {
    let control: RunControl
    let isMarked: Bool
    let onSetRun: (Bool) -> Void
    @Environment(\.minaPalette) private var palette

    var body: some View {
        Section("Session") {
            switch control {
            case .ready(let host):
                Button {
                    onSetRun(true)
                } label: {
                    Label("Start on \(host)", systemImage: "play.fill")
                }
            case .waiting:
                Button("Don't Start", role: .destructive) { onSetRun(false) }
            case .started, .unavailable:
                if isMarked {
                    Button("Don't Run on Its Host", role: .destructive) { onSetRun(false) }
                }
            }
            Label(control.message, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(isWarning ? palette.warning : palette.text2)
        }
    }

    private var symbol: String {
        switch control {
        case .ready: "desktopcomputer"
        case .waiting: "hourglass"
        case .started(_, let state): state == .needsYou ? "exclamationmark.bubble" : "terminal"
        case .unavailable: "exclamationmark.triangle"
        }
    }

    private var isWarning: Bool {
        if case .unavailable = control { true } else { false }
    }
}

#Preview {
    Form {
        RunControlSection(control: .ready(host: "Studio"), isMarked: false, onSetRun: { _ in })
        RunControlSection(control: .waiting(host: "Studio"), isMarked: true, onSetRun: { _ in })
        RunControlSection(control: .started(host: "Studio", state: .needsYou), isMarked: true, onSetRun: { _ in })
        RunControlSection(control: .unavailable(.noHost), isMarked: false, onSetRun: { _ in })
    }
}
