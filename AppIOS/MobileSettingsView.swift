import DesignSystem
import SwiftUI

/// The settings of this iPhone (the container's settings are made on the Mac).
struct MobileSettingsView: View {
    @Bindable var model: MobileModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(
                        "Notifications on this iPhone",
                        isOn: Binding(get: { model.notificationsOn }, set: { model.setNotifications(on: $0) }))
                } footer: {
                    Text(
                        """
                        Reminders, start dates, the heads-up before a due date and meetings with a note. Turn it off \
                        if your Mac reminds you already. Changes made on the Mac arrive when you open Mina.
                        """)
                }
                Section("Data") {
                    LabeledContent(
                        "Stored in",
                        value: model.dataRoot?.kind == .iCloud
                            ? String(localized: "iCloud") : String(localized: "This iPhone only"))
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
