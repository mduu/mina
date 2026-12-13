import DesignSystem
import MinaCore
import SwiftUI

/// The schedule builder: days, then set times or a repeating interval within hours, the next runs as a check, and
/// the cron expression it writes, editable for anything the builder cannot show. Pure: the schedule in, changes out.
struct ScheduleEditor: View {
    let schedule: Schedule
    let onChange: (Schedule) -> Void

    /// The kind picked by hand; otherwise the one the schedule reads as (three evenly spaced set times would else
    /// jump to Repeating while they are being added).
    @State private var pickedKind: TriggerKind?
    /// The repetition as last set here: with fewer than three times (a long interval) it cannot be read back from them.
    @State private var setRepetition: ScheduleSpec.Repetition?
    @State private var cronDraft = ""
    @State private var cronError: String?
    @Environment(\.minaPalette) private var palette

    private var kind: TriggerKind {
        guard schedule.spec != nil else { return .custom }
        return pickedKind ?? AutomationFormat.kind(of: schedule)
    }

    var body: some View {
        Picker("Runs", selection: Binding(get: { kind }, set: pick)) {
            Text(TriggerKind.times.label).tag(TriggerKind.times)
            Text(TriggerKind.repeating.label).tag(TriggerKind.repeating)
            if kind == .custom { Text(TriggerKind.custom.label).tag(TriggerKind.custom) }
        }
        .help("Set times run at each listed time; repeating runs at an interval between two times")
        if let spec = schedule.spec {
            LabeledContent("Days") { weekdayToggles(spec) }
            if kind == .repeating { repeatingRows(spec) } else { timeRows(spec) }
        } else {
            Text("This schedule uses parts of cron the builder cannot show, such as days of the month.")
                .font(.caption).foregroundStyle(palette.text2)
        }
        upcoming
        cronEditor
    }

    // MARK: Builder

    private func weekdayToggles(_ spec: ScheduleSpec) -> some View {
        HStack(spacing: 4) {
            ForEach(1...7, id: \.self) { day in
                Toggle(
                    AutomationFormat.weekdayShortNames[day - 1],
                    isOn: Binding(
                        get: { AutomationFormat.runs(on: day, days: spec.days) },
                        set: { _ in change(spec) { $0.days = AutomationFormat.toggling(day, in: $0.days) } })
                )
                .toggleStyle(.button)
                .controlSize(.small)
                .help("Run on \(AutomationFormat.weekdayNames[day - 1])s")
            }
        }
    }

    @ViewBuilder private func timeRows(_ spec: ScheduleSpec) -> some View {
        ForEach(Array(spec.times.enumerated()), id: \.offset) { index, time in
            HStack {
                timePicker(index == 0 ? "At" : "And at", minutes: time) { new in
                    change(spec) { $0.times[index] = new }
                }
                if spec.times.count > 1 {
                    Button {
                        change(spec) { $0.times.remove(at: index) }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(palette.text2)
                    .help("Remove this time")
                    .accessibilityLabel("Remove \(Schedule.clock(minutes: time))")
                }
            }
        }
        Button {
            change(spec) { $0.times.append(AutomationFormat.nextTime(after: $0.times)) }
        } label: {
            Label("Add Time", systemImage: "plus")
        }
        .buttonStyle(.borderless)
        .help("Run at one more time on the same days")
    }

    @ViewBuilder private func repeatingRows(_ spec: ScheduleSpec) -> some View {
        let repetition =
            setRepetition.flatMap { set in
                AutomationFormat.repeating(start: set.start, step: set.step, end: set.end) == spec.times ? set : nil
            }
            ?? spec.repetition
            ?? ScheduleSpec.Repetition(start: spec.times.first ?? 480, step: 60, end: spec.times.last ?? 960)
        Stepper(
            value: Binding(
                get: { repetition.step },
                set: { step in applyRepetition(spec, start: repetition.start, step: step, end: repetition.end) }),
            in: 5...720, step: repetition.step >= 60 ? 30 : 5
        ) {
            LabeledContent("Every", value: AutomationFormat.intervalText(repetition.step))
        }
        .help("How often it runs between the two times")
        timePicker("From", minutes: repetition.start) { start in
            applyRepetition(spec, start: start, step: repetition.step, end: max(start, repetition.end))
        }
        timePicker("Until", minutes: repetition.end) { end in
            applyRepetition(spec, start: min(repetition.start, end), step: repetition.step, end: end)
        }
    }

    private func timePicker(_ label: LocalizedStringKey, minutes: Int, set: @escaping (Int) -> Void) -> some View {
        DatePicker(
            label,
            selection: Binding(
                get: { AutomationFormat.date(for: (minutes / 60, minutes % 60)) },
                set: { date in
                    let time = AutomationFormat.time(of: date)
                    set(time.hour * 60 + time.minute)
                }),
            displayedComponents: .hourAndMinute)
    }

    // MARK: Check and cron

    private var upcoming: some View {
        let runs = schedule.upcoming(after: Date(), count: 5)
        return VStack(alignment: .leading, spacing: 3) {
            Text(schedule.summary).font(.callout)
            if runs.isEmpty {
                Text("It never runs.").font(.caption).foregroundStyle(palette.warning)
            } else {
                let times = runs.map { $0.formatted(.dateTime.weekday(.abbreviated).day().hour().minute()) }
                    .joined(separator: " · ")
                Text("Next: \(times)")
                    .font(.caption).foregroundStyle(palette.text2)
            }
        }
    }

    private var cronEditor: some View {
        DisclosureGroup("Cron expression") {
            TextField("minute hour day month weekday", text: $cronDraft, axis: .vertical)
                .font(.body.monospaced())
                .lineLimit(1...4)
                .onSubmit(applyCron)
                .help(
                    "One expression per line, e.g. 0 8 * * 1-5 for weekdays at 8:00; it runs at the times of every line"
                )
            if let cronError {
                Text(cronError).font(.caption).foregroundStyle(palette.critical)
            }
            HStack {
                Button("Apply", action: applyCron).disabled(cronDraft == cronText)
                Text("Local time, minute precision.").font(.caption).foregroundStyle(palette.text2)
            }
        }
        .onAppear { cronDraft = cronText }
        .onChange(of: schedule) { _, _ in
            cronDraft = cronText
            cronError = nil
        }
    }

    private var cronText: String { schedule.crons.map(\.description).joined(separator: "\n") }

    private func applyCron() {
        switch AutomationFormat.crons(from: cronDraft) {
        case .success(let crons):
            cronError = nil
            pickedKind = nil
            onChange(Schedule(crons: crons))
        case .failure(let error):
            cronError = error.description
        }
    }

    // MARK: Changes

    private func pick(_ kind: TriggerKind) {
        guard let spec = schedule.spec, kind != .custom else { return }
        pickedKind = kind
        onChange(Schedule(spec: AutomationFormat.switching(spec, to: kind)))
    }

    private func change(_ spec: ScheduleSpec, _ edit: (inout ScheduleSpec) -> Void) {
        var spec = spec
        edit(&spec)
        guard !spec.times.isEmpty else { return }
        onChange(Schedule(spec: ScheduleSpec(days: spec.days, times: spec.times)))
    }

    private func applyRepetition(_ spec: ScheduleSpec, start: Int, step: Int, end: Int) {
        setRepetition = ScheduleSpec.Repetition(start: start, step: step, end: end)
        onChange(
            Schedule(
                spec: ScheduleSpec(
                    days: spec.days, times: AutomationFormat.repeating(start: start, step: step, end: end))))
    }
}

#Preview {
    @Previewable @State var schedule = Schedule(spec: ScheduleSpec(days: [2, 4], times: [480, 600, 720, 840]))
    Form { ScheduleEditor(schedule: schedule) { schedule = $0 } }
        .formStyle(.grouped)
        .frame(width: 460, height: 420)
}
