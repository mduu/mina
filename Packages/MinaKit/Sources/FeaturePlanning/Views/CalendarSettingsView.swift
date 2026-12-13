import DesignSystem
import MinaCore
import SwiftUI

/// Picks *my calendars* and the group each belongs to (`specs/projectidea.md` §5.9). Settings of this device. Pure view.
public struct CalendarSettingsView: View {
    let calendars: [CalendarInfo]
    let groups: [ListGroup]
    let mine: Set<String>
    let groupOf: [String: ItemID]
    let accessGranted: Bool
    let onRequestAccess: () -> Void
    let onToggle: (String, Bool) -> Void
    let onGroup: (String, ItemID?) -> Void

    public init(
        calendars: [CalendarInfo], groups: [ListGroup], mine: Set<String>, groupOf: [String: ItemID],
        accessGranted: Bool,
        onRequestAccess: @escaping () -> Void, onToggle: @escaping (String, Bool) -> Void,
        onGroup: @escaping (String, ItemID?) -> Void
    ) {
        self.calendars = calendars
        self.groups = groups
        self.mine = mine
        self.groupOf = groupOf
        self.accessGranted = accessGranted
        self.onRequestAccess = onRequestAccess
        self.onToggle = onToggle
        self.onGroup = onGroup
    }

    public var body: some View {
        if !accessGranted {
            VStack(alignment: .leading, spacing: 8) {
                Text(
                    "Mina shows your meetings next to your tasks and links notes to them. It only reads your calendars."
                )
                .foregroundStyle(.secondary)
                Button("Allow Calendar Access", action: onRequestAccess)
            }
        } else if calendars.isEmpty {
            Text("No calendars found.").foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("Pick the calendars that hold your meetings, and the group each belongs to.")
                    .font(.callout).foregroundStyle(.secondary)
                ForEach(calendars) { calendar in
                    HStack {
                        Toggle(isOn: Binding(get: { mine.contains(calendar.id) }, set: { onToggle(calendar.id, $0) })) {
                            HStack(spacing: 6) {
                                Circle().fill(Color(hex: calendar.colorHex) ?? .gray).frame(width: 9, height: 9)
                                Text(calendar.title)
                                Text(
                                    calendar.isSubscribed
                                        ? String(localized: "\(calendar.source) · subscribed") : calendar.source
                                ).foregroundStyle(
                                    .secondary
                                ).font(.caption)
                            }
                        }
                        .checkboxToggle()
                        Spacer()
                        if mine.contains(calendar.id), !groups.isEmpty {
                            Picker(
                                "Group",
                                selection: Binding(get: { groupOf[calendar.id] }, set: { onGroup(calendar.id, $0) })
                            ) {
                                Text("No group").tag(ItemID?.none)
                                ForEach(groups) { group in Text(group.title).tag(ItemID?.some(group.id)) }
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                    }
                }
            }
        }
    }
}
