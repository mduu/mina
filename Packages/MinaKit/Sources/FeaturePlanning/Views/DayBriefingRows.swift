import DesignSystem
import MinaCore
import SwiftUI

/// One task of the briefing: its kind's icon, its title, why it is there; a click opens it. Pure view.
struct BriefingItemRow: View {
    let item: DayBriefing.Item
    let now: Date
    let onOpen: () -> Void

    @Environment(\.minaPalette) private var palette
    @State private var isHovered = false

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: item.kind.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tone)
                    .frame(width: 24, height: 24)
                    .background(tone.opacity(0.14), in: .circle)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .foregroundStyle(palette.text)
                        .lineLimit(2)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(item.reason.isUrgent ? tone : palette.text2)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(palette.text2)
                    .opacity(isHovered ? 1 : 0)
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 6)
            .background(isHovered ? palette.selected.opacity(0.6) : .clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("Open the task")
        .accessibilityHint("Opens the task")
    }

    private var tone: Color {
        switch item.reason {
        case .overdue: palette.critical
        case .needsYou: palette.warning
        case .dueAt, .dueToday, .flagged: palette.primary
        case .startEarly: palette.accent
        case .upcoming: palette.text2
        }
    }

    private var detail: String {
        let reason = BriefingText.reason(item.reason, now: now)
        return item.list.isEmpty ? reason : reason + " · " + item.list
    }
}

/// The words of the briefing.
enum BriefingText {
    static func greeting(_ greeting: DayBriefing.Greeting) -> String {
        switch greeting {
        case .morning: String(localized: "Good morning")
        case .afternoon: String(localized: "Good afternoon")
        case .evening: String(localized: "Good evening")
        }
    }

    static func reason(_ reason: DayBriefing.Reason, now: Date, calendar: Calendar = .current) -> String {
        switch reason {
        case .needsYou(let question):
            return question ?? String(localized: "A session waits for your answer")
        case .overdue(let due):
            return String(localized: "Overdue since \(day(due, now: now, calendar: calendar))")
        case .dueAt(let date):
            return String(localized: "Due at \(date.formatted(date: .omitted, time: .shortened))")
        case .dueToday:
            return String(localized: "Due today")
        case .flagged:
            return String(localized: "Flagged")
        case .upcoming(let date):
            let text = day(date, now: now, calendar: calendar)
            return text.prefix(1).uppercased() + text.dropFirst()
        case .startEarly(let due, let estimate, let openSteps):
            let size =
                estimate.map { CapacityHeader.hours($0.minutes) }
                ?? String(localized: "Open steps: \(openSteps)")
            return String(localized: "Due \(day(due, now: now, calendar: calendar)) · \(size)")
        }
    }

    /// `tomorrow`, `Thursday`, `22 Dec`.
    static func day(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let days =
            calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date))
            .day ?? 0
        switch days {
        case 0: return String(localized: "today", comment: "Briefing: a day, in a sentence (due today)")
        case 1: return String(localized: "tomorrow", comment: "Briefing: a day, in a sentence (due tomorrow)")
        case -1: return String(localized: "yesterday", comment: "Briefing: a day, in a sentence (was due yesterday)")
        case 2...6: return date.formatted(.dateTime.weekday(.wide))
        default: return date.formatted(.dateTime.day().month(.abbreviated))
        }
    }
}

extension DayBriefing.Reason {
    var isUrgent: Bool {
        switch self {
        case .overdue, .needsYou: true
        default: false
        }
    }
}

/// A number with its icon, in the briefing's summary line.
struct BriefingFigure: View {
    let symbol: String
    let value: String
    let help: String
    var tone: Color?

    @Environment(\.minaPalette) private var palette

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.caption.weight(.semibold))
            Text(value).monospacedDigit().lineLimit(1).fixedSize()
        }
        .font(.callout)
        .foregroundStyle(tone ?? palette.text2)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background((tone ?? palette.text2).opacity(0.1), in: .capsule)
        .help(help)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(help + ": " + value)
    }
}
