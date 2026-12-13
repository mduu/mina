import DesignSystem
import SwiftUI

@main
struct MinaMobileApp: App {
    @State private var model = MobileModel.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            MobileRootView(model: model)
                .minaTheme(model.theme)
                // Dark only on iOS: the light appearance looked bare without the Mac's dark sidebar around it
                // (specs/ux_design.md §7).
                .preferredColorScheme(.dark)
                .task { await model.start() }
                .onChange(of: scenePhase) { _, phase in
                    model.setActive(phase == .active)
                    if phase == .active { Task { await model.reload() } }
                    if phase == .background { model.flushPendingWrites() }
                }
        }
    }
}
