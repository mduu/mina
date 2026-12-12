import DesignSystem
import MinaCore
import SwiftUI

/// What the week calendar does, from the app.
public struct WeekCalendarActions {
    public var select: (ItemID) -> Void
    public var openMeeting: (CalendarEvent) -> Void
    /// Dropped tasks on a day; `minute` of the day when dropped on the time grid. True when something moved.
    public var drop: ([ItemID], Date, Int?) -> Bool

    public init(
        select: @escaping (ItemID) -> Void = { _ in }, openMeeting: @escaping (CalendarEvent) -> Void = { _ in },
        drop: @escaping ([ItemID], Date, Int?) -> Bool = { _, _, _ in false }
    ) {
        self.select = select
        self.openMeeting = openMeeting
        self.drop = drop
    }
}

/// A week as seven day columns (`specs/ux_design.md` §2.1): meetings and timed tasks as blocks on an hour grid,
/// tasks without a time and all-day meetings above it, each day with planned against free time. Meetings are
/// read-only and never look like tasks. Pure view: data in, closures out.
public struct WeekCalendarView: View {
    let days: [WeekDayPlan]
    let calendarColors: [String: Color]
    let selection: ItemID?
    /// The selected meeting (`CalendarEvent.id`).
    let selectedMeeting: String?
    let now: Date
    let actions: WeekCalendarActions

    @Environment(\.minaPalette) private var palette
    private let hourHeight: CGFloat = 44
    private let gutter: CGFloat = 46

    public init(
        days: [WeekDayPlan], calendarColors: [String: Color], selection: ItemID?, selectedMeeting: String? = nil,
        now: Date = Date(), actions: WeekCalendarActions
    ) {
        self.days = days
        self.calendarColors = calendarColors
        self.selection = selection
        self.selectedMeeting = selectedMeeting
        self.now = now
        self.actions = actions
    }

    public var body: some View {
        VStack(spacing: 0) {
            columns(height: nil) { header($0) }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 8)
            Rectangle().fill(palette.line).frame(height: 1)
            columns(height: nil) { allDay($0) }
                .frame(minHeight: 34)
                .fixedSize(horizontal: false, vertical: true)
            Rectangle().fill(palette.line).frame(height: 1)
            ScrollViewReader { proxy in
                ScrollView {
                    ZStack(alignment: .topLeading) {
                        hourLines
                        columns(height: CGFloat(hours.count) * hourHeight) { grid($0) }
                    }
                    .frame(height: CGFloat(hours.count) * hourHeight)
                    .padding(.top, 8)
                }
                .onAppear { proxy.scrollTo(max(hours.lowerBound, 8), anchor: .top) }
            }
        }
        .background(palette.surface)
    }

    /// The hours the grid shows: at least 7 to 20, more when something lies outside.
    private var hours: Range<Int> {
        let calendar = Calendar.current
        let starts = days.flatMap { $0.events.map(\.start) + $0.timedTasks.map(\.start) }
        let ends = days.flatMap { $0.events.map(\.end) + $0.timedTasks.map(\.end) }
        let first = starts.map { calendar.component(.hour, from: $0) }.min() ?? 7
        let last = ends.map { min(calendar.component(.hour, from: $0) + 1, 24) }.max() ?? 20
        return min(first, 7)..<max(last, 20)
    }

    private func columns(height: CGFloat?, @ViewBuilder _ content: @escaping (WeekDayPlan) -> some View) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Color.clear.frame(width: gutter, height: height)
            ForEach(days) { day in
                content(day)
                    .frame(maxWidth: .infinity, maxHeight: height == nil ? nil : .infinity, alignment: .topLeading)
                    .frame(height: height)
                    .overlay(alignment: .leading) { Rectangle().fill(palette.line).frame(width: 1) }
            }
        }
    }

    // MARK: Header and all-day strip

    private func header(_ day: WeekDayPlan) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(day.date.formatted(.dateTime.weekday(.abbreviated))).foregroundStyle(palette.text2)
                Text(day.date.formatted(.dateTime.day()))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(day.isToday ? palette.onPrimary : palette.text)
                    .padding(.horizontal, day.isToday ? 6 : 0)
                    .background {
                        if day.isToday { Capsule().fill(palette.primary) }
                    }
            }
            if day.plannedMinutes > 0 || day.freeMinutes != nil {
                Text(capacity(day))
                    .font(.caption)
                    .foregroundStyle(day.isOverbooked ? palette.warning : palette.text2)
                    .lineLimit(1)
                    .help(
                        day.isOverbooked
                            ? "More is planned than there is free time between your meetings"
                            : "Estimated work against the free time between meetings")
            }
        }
        .padding(.horizontal, 8)
    }

    private func capacity(_ day: WeekDayPlan) -> String {
        let planned = CapacityHeader.hours(day.plannedMinutes)
        guard let free = day.freeMinutes else { return "\(planned) planned" }
        let freeText = "\(CapacityHeader.hours(free)) free"
        return day.plannedMinutes > 0 ? "\(planned) · \(freeText)" : freeText
    }

    private func allDay(_ day: WeekDayPlan) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(day.allDayEvents) { event in
                Button {
                    actions.openMeeting(event)
                } label: {
                    meetingLabel(event.title, color: calendarColors[event.calendarID])
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.elevated, in: .rect(cornerRadius: 4))
                }
                .buttonStyle(.plain)
                .help("All day · open the note of this meeting")
            }
            ForEach(day.chips) { task in
                chip(task, overdue: day.isToday && isBefore(task, day.date))
            }
        }
        .padding(4)
        .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { items, _ in actions.drop(TaskDrag.taskIDs(items), day.date, nil) }
    }

    private func isBefore(_ task: TaskItem, _ day: Date) -> Bool {
        [task.start, task.due].compactMap { $0?.date() }.min().map { $0 < day } ?? false
    }

    private func chip(_ task: TaskItem, overdue: Bool) -> some View {
        Button {
            actions.select(task.id)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "circle").font(.caption2)
                Text(task.title).lineLimit(1)
            }
            .font(.caption)
            .foregroundStyle(overdue ? palette.critical : palette.text)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.tint, in: .rect(cornerRadius: 4))
            .overlay {
                if selection == task.id { RoundedRectangle(cornerRadius: 4).stroke(palette.primary, lineWidth: 1.5) }
            }
        }
        .buttonStyle(.plain)
        .draggable(TaskDrag.payload(task.id))
        .help(overdue ? "Overdue · drag to another day to plan it" : "Drag to another day or onto a time")
    }

    // MARK: Hour grid

    private var hourLines: some View {
        VStack(spacing: 0) {
            ForEach(hours, id: \.self) { hour in
                HStack(alignment: .top, spacing: 0) {
                    Text(String(format: "%02d:00", hour))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(palette.text2)
                        .frame(width: gutter - 6, alignment: .trailing)
                        .padding(.trailing, 6)
                        .offset(y: -6)
                    Rectangle().fill(palette.line.opacity(0.6)).frame(height: 1)
                }
                .frame(height: hourHeight, alignment: .top)
                .id(hour)
            }
        }
    }

    private func grid(_ day: WeekDayPlan) -> some View {
        let blocks = day.events.map(Block.meeting) + day.timedTasks.map(Block.task)
        let lanes = TimeLanes.assign(blocks.map { ($0.start, $0.end) })
        return GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Color.clear.contentShape(Rectangle())
                ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                    let width = (geometry.size.width - 4) / CGFloat(lanes[index].lanes)
                    let top = offset(block.start, in: day)
                    let height = max(offset(block.end, in: day) - top, 20)
                    blockView(block)
                        .frame(width: max(width - 2, 0), height: height - 2, alignment: .topLeading)
                        .offset(x: 2 + CGFloat(lanes[index].lane) * width, y: top + 1)
                }
                if day.isToday, hours.contains(Calendar.current.component(.hour, from: now)) {
                    Rectangle().fill(palette.critical).frame(height: 1.5).offset(y: offset(now, in: day))
                        .allowsHitTesting(false)
                }
            }
        }
        .dropDestination(for: String.self) { items, location in
            actions.drop(TaskDrag.taskIDs(items), day.date, minute(at: location.y))
        }
    }

    /// Points from the top of the grid for a moment of `day` (clamped to the grid).
    private func offset(_ date: Date, in day: WeekDayPlan) -> CGFloat {
        let minutes = date.timeIntervalSince(day.date) / 60 - Double(hours.lowerBound * 60)
        return min(max(CGFloat(minutes) / 60 * hourHeight, 0), CGFloat(hours.count) * hourHeight)
    }

    /// The minute of the day at `y` on the grid, on a quarter hour.
    private func minute(at y: CGFloat) -> Int {
        let minutes = Double(hours.lowerBound * 60) + Double(y / hourHeight * 60)
        return min(max(Int((minutes / 15).rounded(.down)) * 15, 0), 24 * 60 - 15)
    }
}

/// Blocks and labels of the week calendar.
extension WeekCalendarView {
    enum Block: Identifiable {
        case meeting(CalendarEvent)
        case task(TimedTask)

        var id: String {
            switch self {
            case .meeting(let event): "m-\(event.id)"
            case .task(let task): "t-\(task.id.rawValue)"
            }
        }

        var start: Date {
            switch self {
            case .meeting(let event): event.start
            case .task(let task): task.start
            }
        }

        var end: Date {
            switch self {
            case .meeting(let event): event.end
            case .task(let task): task.end
            }
        }
    }

    @ViewBuilder private func blockView(_ block: Block) -> some View {
        switch block {
        case .meeting(let event):
            Button {
                actions.openMeeting(event)
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    meetingLabel(event.title, color: calendarColors[event.calendarID])
                    Text(event.start.formatted(date: .omitted, time: .shortened))
                        .font(.caption2).foregroundStyle(palette.text2)
                }
                .padding(4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(palette.elevated, in: .rect(cornerRadius: 4))
                .overlay {
                    if selectedMeeting == event.id {
                        RoundedRectangle(cornerRadius: 4).stroke(palette.text2, lineWidth: 1.5)
                    }
                }
                .clipped()
            }
            .buttonStyle(.plain)
            .help("\(event.title) · open the note of this meeting")
        case .task(let timed):
            Button {
                actions.select(timed.id)
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(timed.task.title).font(.caption.weight(.medium)).foregroundStyle(palette.text).lineLimit(2)
                    Text(timed.start.formatted(date: .omitted, time: .shortened))
                        .font(.caption2).foregroundStyle(palette.text2)
                }
                .padding(4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(palette.tint, in: .rect(cornerRadius: 4))
                .overlay {
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(palette.primary, lineWidth: selection == timed.id ? 1.5 : 0.5)
                }
                .clipped()
            }
            .buttonStyle(.plain)
            .draggable(TaskDrag.payload(timed.id))
            .help("\(timed.task.title) · drag to another day or time")
        }
    }

    private func meetingLabel(_ title: String, color: Color?) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color ?? palette.secondary).frame(width: 6, height: 6)
            Text(title).lineLimit(1)
        }
        .font(.caption)
        .foregroundStyle(palette.text2)
    }
}

#Preview {
    let calendar = Calendar.current
    let plan = WeekPlan()
    let start = plan.weekStart(of: Date())
    let day = calendar.date(byAdding: .day, value: 2, to: start) ?? start
    let at = { (hour: Int) in calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day }
    let days = plan.days(
        from: start,
        events: [
            CalendarEvent(externalID: "a", title: "Team stand-up", start: at(9), end: at(10), calendarID: "work"),
            CalendarEvent(externalID: "b", title: "Review", start: at(9), end: at(11), calendarID: "work"),
        ],
        tasks: [
            TaskItem(title: "Write the release notes", start: .moment(at(13)), estimate: Effort(minutes: 90)),
            TaskItem(title: "Call the bank", due: .day(of: day)),
        ])
    WeekCalendarView(
        days: days, calendarColors: ["work": .orange], selection: nil, actions: WeekCalendarActions()
    )
    .frame(width: 1000, height: 700)
}
