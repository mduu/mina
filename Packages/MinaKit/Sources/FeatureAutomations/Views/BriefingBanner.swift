import DesignSystem
import MinaCore
import SwiftUI

/// The AI briefing as a band on top of *Today* (`specs/ux_design.md` §2.1): a few lines, the whole text with the
/// arrow (or a click on the text), and × to hide it until the next briefing. Pure: the run in, actions out.
public struct BriefingBanner: View {
    let run: AutomationRun
    @Binding var isExpanded: Bool
    let onRead: () -> Void

    @Environment(\.minaPalette) private var palette

    public init(run: AutomationRun, isExpanded: Binding<Bool>, onRead: @escaping () -> Void) {
        self.run = run
        self._isExpanded = isExpanded
        self.onRead = onRead
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    isExpanded.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Text("Briefing").font(.headline).foregroundStyle(palette.text)
                        Text(run.started.formatted(date: .omitted, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(palette.text2)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(isExpanded ? "Show only the first lines" : "Show the whole briefing")
                if run.state != .done { RunStateChip(state: run.state) }
                Spacer()
                Button {
                    isExpanded.toggle()
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .frame(width: 22, height: 22)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .help(isExpanded ? "Show only the first lines" : "Show the whole briefing")
                .accessibilityLabel(isExpanded ? "Collapse" : "Expand")
                Button(action: onRead) {
                    Image(systemName: "xmark")
                        .frame(width: 22, height: 22)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .help("Hide the briefing until the next one; it stays in the Automations and when no task is selected")
                .accessibilityLabel("Hide Briefing")
            }
            if isExpanded {
                ScrollView {
                    RunResultText(run: run)
                }
                .frame(maxHeight: 360)
            } else {
                RunResultText(run: run, lineLimit: 3)
                    .onTapGesture { isExpanded = true }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .animation(.snappy(duration: 0.2), value: isExpanded)
    }
}

#Preview("Collapsed") {
    BriefingBanner(run: AutomationFixtures.doneRun, isExpanded: .constant(false), onRead: {})
        .frame(width: 480)
}

#Preview("Expanded") {
    BriefingBanner(run: AutomationFixtures.doneRun, isExpanded: .constant(true), onRead: {})
        .frame(width: 480)
}
