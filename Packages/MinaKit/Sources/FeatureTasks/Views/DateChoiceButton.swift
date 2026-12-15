import DesignSystem
import SwiftUI

/// A button that opens a calendar with the quick picks (*Today*, *Tomorrow*, *Next Week*) beside it, for a start or
/// due date: any day is one click away, the common ones too. Pure: the current day in, the chosen day out.
struct DateChoiceButton<Label: View>: View {
    var selected: Date?
    let onPick: (Date) -> Void
    @ViewBuilder let label: () -> Label

    @State private var isOpen = false
    @State private var day = Date()

    var body: some View {
        Button {
            day = selected ?? Date()
            isOpen = true
        } label: {
            label()
        }
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    quick("Today", days: 0)
                    quick("Tomorrow", days: 1)
                    quick("Next Week", days: 7)
                }
                .padding(.top, 6)
                Divider()
                DatePicker("Date", selection: $day, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .onChange(of: day) { _, new in
                        guard isOpen, new != selected else { return }
                        pick(new)
                    }
            }
            .padding(12)
        }
    }

    private func quick(_ title: LocalizedStringKey, days: Int) -> some View {
        Button(title) {
            pick(Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date())
        }
        .buttonStyle(.borderless)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pick(_ date: Date) {
        isOpen = false
        onPick(date)
    }
}

/// Days picked in the calendar.
enum DatePick {
    /// `day` at the time of day of `time`.
    static func day(_ day: Date, at time: Date, calendar: Calendar = .current) -> Date {
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(bySettingHour: parts.hour ?? 9, minute: parts.minute ?? 0, second: 0, of: day) ?? day
    }
}

#Preview {
    DateChoiceButton(selected: nil, onPick: { _ in }, label: { Text("Add") })
        .padding()
}
