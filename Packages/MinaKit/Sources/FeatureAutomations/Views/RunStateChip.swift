import DesignSystem
import MinaCore
import SwiftUI

/// The state of a run as a small chip: a coloured dot and its label; a running run shows a small spinner instead.
public struct RunStateChip: View {
    let state: SessionState

    @Environment(\.minaPalette) private var palette

    public init(state: SessionState) {
        self.state = state
    }

    public var body: some View {
        HStack(spacing: 4) {
            if state == .running || state == .claimed {
                // Static: a spinner kept the window redrawing for as long as the run took.
                Image(systemName: "bolt.fill").font(.caption2).foregroundStyle(color)
            } else {
                Circle().fill(color).frame(width: 7, height: 7)
            }
            Text(state.label).font(.caption).foregroundStyle(palette.text)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Capsule().fill(color.opacity(0.14)))
        .help("Last result: \(state.label)")
    }

    private var color: Color {
        switch state {
        case .failed: palette.critical
        case .needsYou, .limited: palette.warning
        case .claimed, .running: palette.primary
        case .done: palette.secondary
        case .idle: palette.text2
        }
    }
}

#Preview {
    VStack(alignment: .leading) {
        ForEach(SessionState.allCases, id: \.self) { RunStateChip(state: $0) }
    }
    .padding()
}
