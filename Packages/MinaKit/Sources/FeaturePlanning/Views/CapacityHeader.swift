import DesignSystem
import MinaCore
import SwiftUI

/// "5 h planned · 3½ h free" (`specs/ux_design.md` §2.1), in the warning colour when the plan does not fit. Pure view.
public struct CapacityHeader: View {
    let planned: Effort
    let freeMinutes: Int?

    @Environment(\.minaPalette) private var palette

    /// - Parameter freeMinutes: nil when no calendar is connected (only the planned effort shows).
    public init(planned: Effort, freeMinutes: Int?) {
        self.planned = planned
        self.freeMinutes = freeMinutes
    }

    public var body: some View {
        let overbooked = freeMinutes.map { planned.minutes > $0 } ?? false
        HStack(spacing: 6) {
            Image(systemName: overbooked ? "exclamationmark.triangle" : "gauge.with.dots.needle.33percent")
            Text(text)
        }
        .font(.callout)
        .foregroundStyle(overbooked ? palette.warning : palette.text2)
        .help(
            overbooked
                ? "More is planned than there is free time between your meetings"
                : "Estimated work against the free time between meetings")
    }

    private var text: String {
        let plannedText = String(localized: "\(Self.hours(planned.minutes)) planned")
        guard let freeMinutes else { return plannedText }
        return plannedText + " · " + String(localized: "\(Self.hours(freeMinutes)) free")
    }

    /// `5 h`, `3½ h`, `45 min`.
    nonisolated static func hours(_ minutes: Int) -> String {
        if minutes < 60 { return String(localized: "\(minutes) min") }
        let whole = minutes / 60
        let rest = minutes % 60
        switch rest {
        case 0..<15: return String(localized: "\(whole) h")
        case 15..<45: return String(localized: "\(whole)½ h")
        default: return String(localized: "\(whole + 1) h")
        }
    }
}

#Preview {
    VStack(alignment: .leading) {
        CapacityHeader(planned: Effort(minutes: 300), freeMinutes: 210)
        CapacityHeader(planned: Effort(minutes: 90), freeMinutes: 300)
        CapacityHeader(planned: Effort(minutes: 90), freeMinutes: nil)
    }
    .padding()
}
