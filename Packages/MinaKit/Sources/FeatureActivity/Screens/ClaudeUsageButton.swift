import DesignSystem
import SwiftUI

/// The Claude subscription's limits as rings in the sidebar footer (container), outside in as listed in the
/// details: outer ring the 5-hour window, middle the week, inner Fable's week. A click shows the details with the
/// reset times.
public struct ClaudeUsageButton: View {
    private let model: ClaudeUsageModel
    @State private var isShowingDetails = false

    public init(model: ClaudeUsageModel) {
        self.model = model
    }

    public var body: some View {
        Button {
            isShowingDetails.toggle()
        } label: {
            // Constant size: a footer that changes width while the rings fill would jump.
            UsageRingsView(remaining: rings, lineWidth: 2.8, gap: 1.2)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(summary)
        .accessibilityLabel("Claude usage")
        .accessibilityValue(summary)
        .popover(isPresented: $isShowingDetails) {
            ClaudeUsageDetailsView(
                usage: model.usage, isRefreshing: model.isRefreshing, failure: model.failure,
                refresh: { Task { await model.refresh() } })
        }
        .onChange(of: isShowingDetails) { _, isShowing in
            if isShowing { Task { await model.refreshIfOlder(than: 120) } }
        }
        .task { await model.refreshIfOlder(than: 300) }
    }

    /// 5 hours, week and, once reported, Fable (outer to inner, the order of the details).
    private var rings: [Double?] {
        let now = Date.now
        guard let usage = model.usage else { return [nil, nil] }
        var rings = [usage.fiveHour?.remaining(at: now), usage.week?.remaining(at: now)]
        if let fable = usage.fable { rings.append(fable.remaining(at: now)) }
        return rings
    }

    private var summary: String {
        guard let usage = model.usage else { return String(localized: "Claude usage: not known yet") }
        return ClaudeUsageDetailsView.rows(of: usage)
            .map { String(localized: "\($0.title): \(Int(($0.window.remaining() * 100).rounded())) % left") }
            .joined(separator: " · ")
    }
}
