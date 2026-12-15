import DesignSystem
import MinaCore
import SwiftUI

/// The briefing Mina writes itself (`specs/ux_design.md` §2.1): a greeting with the day in figures, the next
/// meeting, what to do first, what to start early and what comes up, each a link; an all-done view when nothing is
/// left; and, if one is set up, the AI note of the morning with the AI accent. Pure: the briefing in, actions out.
public struct DayBriefingView: View {
    public enum Style { case band, full }

    /// The AI note of the morning: its text (Markdown) and when it was written.
    public struct Note: Equatable {
        public var text: String
        public var written: Date
        public init(text: String, written: Date) {
            self.text = text
            self.written = written
        }
    }

    let briefing: DayBriefing
    let note: Note?
    let style: Style
    @Binding var isExpanded: Bool
    let onOpenTask: (ItemID) -> Void
    let onOpenMeeting: (String) -> Void
    let onOpenInbox: (() -> Void)?
    let onHide: (() -> Void)?

    @Environment(\.minaPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        briefing: DayBriefing, note: Note? = nil, style: Style = .band, isExpanded: Binding<Bool> = .constant(true),
        onOpenTask: @escaping (ItemID) -> Void, onOpenMeeting: @escaping (String) -> Void,
        onOpenInbox: (() -> Void)? = nil, onHide: (() -> Void)? = nil
    ) {
        self.briefing = briefing
        self.note = note
        self.style = style
        self._isExpanded = isExpanded
        self.onOpenTask = onOpenTask
        self.onOpenMeeting = onOpenMeeting
        self.onOpenInbox = onOpenInbox
        self.onHide = onHide
    }

    private var showsAll: Bool { style == .full || isExpanded }

    public var body: some View {
        VStack(alignment: .leading, spacing: style == .full ? 16 : 10) {
            header
            figures
            if let meeting = briefing.nextMeeting { nextMeeting(meeting) }
            if briefing.isAllDone {
                AllDoneView(doneToday: briefing.doneToday, large: style == .full)
            }
            part(
                nil, symbol: nil, items: showsAll ? briefing.focus : Array(briefing.focus.prefix(2)))
            if showsAll {
                part(String(localized: "Start early"), symbol: "hourglass", items: briefing.startEarly)
                part(String(localized: "Coming up"), symbol: "calendar", items: briefing.upcoming)
            } else if hiddenCount > 0 {
                Button {
                    isExpanded = true
                } label: {
                    Text("Show all (\(hiddenCount) more)").font(.caption)
                }
                .buttonStyle(.borderless)
            }
            if briefing.inboxToSort > 0 { inbox }
            if let note { aiNote(note) }
        }
        .padding(style == .full ? 20 : 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(background)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isExpanded)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: briefing)
    }

    private var hiddenCount: Int {
        max(0, briefing.focus.count - 2) + briefing.startEarly.count + briefing.upcoming.count
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            // Greeting and date side by side where there is room, else the date below.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    greetingText; dateText
                }
                VStack(alignment: .leading, spacing: 0) {
                    greetingText; dateText
                }
            }
            Spacer(minLength: 0)
            if style == .band {
                Button {
                    isExpanded.toggle()
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .frame(width: 22, height: 22)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .help(isExpanded ? "Show less" : "Show the whole briefing")
                .accessibilityLabel(isExpanded ? "Collapse" : "Expand")
            }
            if let onHide {
                Button(action: onHide) {
                    Image(systemName: "xmark")
                        .frame(width: 22, height: 22)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .help("Hide the briefing for today; it stays where the detail is when no task is selected")
                .accessibilityLabel("Hide Briefing")
            }
        }
    }

    private var greetingText: some View {
        Text(BriefingText.greeting(briefing.greeting))
            .font(style == .full ? .title2.weight(.semibold) : .title3.weight(.semibold))
            .foregroundStyle(palette.text)
            .fixedSize()
    }

    private var dateText: some View {
        Text(briefing.day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
            .font(.callout)
            .foregroundStyle(palette.text2)
            .fixedSize()
    }

    private var figures: some View {
        // Wraps to a second line rather than squeezing a figure in a narrow band.
        FlowFigures(spacing: 6) {
            BriefingFigure(
                symbol: "calendar", value: "\(briefing.meetingsLeft)", help: String(localized: "Meetings left today"))
            BriefingFigure(
                symbol: "circle", value: "\(briefing.openCount)", help: String(localized: "Open on Today"))
            if briefing.doneToday > 0 {
                BriefingFigure(
                    symbol: "checkmark", value: "\(briefing.doneToday)", help: String(localized: "Done today"),
                    tone: palette.primary)
            }
            if briefing.planned.minutes > 0 {
                BriefingFigure(
                    symbol: briefing.isOverbooked ? "exclamationmark.triangle" : "gauge.with.dots.needle.33percent",
                    value: capacity,
                    help: briefing.isOverbooked
                        ? String(localized: "More is planned than there is free time between your meetings")
                        : String(localized: "Estimated work against the free time between meetings"),
                    tone: briefing.isOverbooked ? palette.warning : nil)
            }
        }
    }

    private var capacity: String {
        let planned = CapacityHeader.hours(briefing.planned.minutes)
        guard let free = briefing.freeMinutes else { return planned }
        return String(localized: "\(planned) of \(CapacityHeader.hours(free)) free")
    }

    private func nextMeeting(_ meeting: DayBriefing.Meeting) -> some View {
        Button {
            onOpenMeeting(meeting.eventID)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: meeting.isOnline ? "video" : "person.2")
                    .foregroundStyle(palette.primary)
                Text(meeting.start <= briefing.day ? "Now" : "Next")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.text2)
                Text(meeting.title).foregroundStyle(palette.text).lineLimit(1)
                Text(meeting.start.formatted(date: .omitted, time: .shortened))
                    .font(.callout)
                    .foregroundStyle(palette.text2)
                    .monospacedDigit()
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Open the meeting")
    }

    /// Undated tasks in the Inbox: a reminder to sort them, not a list of them.
    private var inbox: some View {
        Button {
            onOpenInbox?()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "tray")
                    .foregroundStyle(palette.primary)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        inboxTitle; inboxHint
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        inboxTitle; inboxHint
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(onOpenInbox == nil)
        .help("Open the Inbox")
    }

    private var inboxTitle: some View {
        Text("Inbox: \(briefing.inboxToSort) to sort").foregroundStyle(palette.text).fixedSize()
    }

    private var inboxHint: some View {
        Text("Give them a list or a date").font(.caption).foregroundStyle(palette.text2).fixedSize()
    }

    @ViewBuilder
    private func part(_ title: String?, symbol: String?, items: [DayBriefing.Item]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                if let title {
                    Label(title, systemImage: symbol ?? "circle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.text2)
                        .padding(.top, 4)
                        .padding(.bottom, 2)
                }
                ForEach(items) { item in
                    BriefingItemRow(item: item, now: briefing.day) { onOpenTask(item.taskID) }
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    private func aiNote(_ note: Note) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("From Claude", systemImage: "sparkles")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.text2)
            Text(markdown(note.text))
                .foregroundStyle(palette.text)
                .lineLimit(showsAll ? nil : 2)
                .textSelection(.enabled)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .aiAccent()
        .help("Written by Claude at \(note.written.formatted(date: .omitted, time: .shortened))")
    }

    private func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }

    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return shape.fill(
            LinearGradient(
                colors: [palette.primary.opacity(0.10), palette.tint.opacity(0.04)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .overlay(shape.strokeBorder(palette.primary.opacity(0.18), lineWidth: 1))
    }
}

/// Nothing left on *Today*: a calm, happy moment.
struct AllDoneView: View {
    let doneToday: Int
    let large: Bool

    @Environment(\.minaPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: large ? 46 : 34))
                .foregroundStyle(
                    LinearGradient(
                        colors: [palette.primary, palette.accent], startPoint: .topLeading,
                        endPoint: .bottomTrailing)
                )
                .symbolEffect(.bounce, value: appeared)
                .scaleEffect(appeared || reduceMotion ? 1 : 0.6)
            VStack(alignment: .leading, spacing: 2) {
                Text("All done for today")
                    .font(large ? .title3.weight(.semibold) : .headline)
                    .foregroundStyle(palette.text)
                Text(
                    doneToday > 0
                        ? String(localized: "Ticked off today: \(doneToday). Enjoy the rest of the day.")
                        : String(localized: "Nothing is due. Enjoy the free time.")
                )
                .font(.callout)
                .foregroundStyle(palette.text2)
            }
        }
        .padding(.vertical, large ? 10 : 4)
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.4)) { appeared = true }
        }
    }
}

#Preview("Busy day") {
    DayBriefingView(
        briefing: BriefingFixtures.busy,
        note: .init(text: "The **architecture review** at 14:00 is the big one today.", written: Date()),
        onOpenTask: { _ in }, onOpenMeeting: { _ in }, onHide: {}
    )
    .padding()
    .frame(width: 520)
}

#Preview("All done") {
    DayBriefingView(briefing: BriefingFixtures.allDone, style: .full, onOpenTask: { _ in }, onOpenMeeting: { _ in })
        .padding()
        .frame(width: 520)
}

/// The figures in a row that wraps when the band is narrow.
struct FlowFigures: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if let last = rows.last, !last.indices.isEmpty, last.width + spacing + size.width > width {
                rows.append(Row())
            }
            let gap = rows[rows.count - 1].indices.isEmpty ? 0 : spacing
            rows[rows.count - 1].indices.append(index)
            rows[rows.count - 1].width += gap + size.width
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}
