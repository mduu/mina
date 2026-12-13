import DesignSystem
import FeatureTasks
import MinaCore
import SwiftUI

/// Where the iOS app can go.
enum MobileRoute: Hashable {
    case today, scheduled, runs, knowledge
    case list(ListRef)
    case task(ItemID)
    case page(ItemID, String)
    /// A meeting by its `CalendarEvent.id`.
    case meeting(String)
}

/// The iOS home: capture, the smart views, the lists by group, knowledge and runs.
struct MobileRootView: View {
    @Bindable var model: MobileModel
    @State private var path: [MobileRoute] = []
    @Environment(\.minaPalette) private var palette

    var body: some View {
        NavigationStack(path: $path) {
            MobileHome(model: model)
                .navigationDestination(for: MobileRoute.self) { route in
                    MobileDestination(model: model, route: route, path: $path)
                }
        }
        // Initial too: a notification that launched the app may set the route before this view appears.
        .onChange(of: model.routeRequest, initial: true) { _, route in
            guard let route else { return }
            path = [route]
            model.routeRequest = nil
        }
        // Pushed once the home is on screen and the container is read: a page pushed earlier, or one whose title and
        // content arrive after it, keeps its large title half collapsed over the content.
        .task {
            guard let route = Self.launchRoute() else { return }
            await model.start()
            if path.isEmpty { path = [route] }
        }
        .safeAreaInset(edge: .bottom) {
            if let target = captureTarget {
                let today = path.last == .today
                CaptureBar(
                    targetName: today ? String(localized: "Today") : model.title(of: target),
                    confirmation: captureConfirmation(target)
                ) { model.quickAdd($0, to: target, startsToday: today) }
            }
        }
        .tint(palette.primary)
        .alert(
            "Something went wrong",
            isPresented: Binding(get: { model.errorMessage != nil }, set: { _ in model.errorMessage = nil })
        ) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    /// Where the capture bar adds: the list in view, the Inbox on the home and the smart views; none while a task,
    /// a page or the runs are open.
    private var captureTarget: ListRef? {
        switch path.last {
        case nil, .today, .scheduled, .knowledge: .inbox
        case .list(let ref): ref
        case .task, .page, .runs, .meeting: nil
        }
    }

    /// Where a new task lands when that is not the list in view: Scheduled shows only dated tasks, the home and
    /// Knowledge no tasks at all. On Today the task starts today, so it shows there.
    private func captureConfirmation(_ target: ListRef) -> String? {
        switch path.last {
        case .list, .today: nil
        default: String(localized: "Added to \(model.title(of: target))")
        }
    }

    /// `--open=today|scheduled|runs|knowledge|inbox|<list id>|task:<id>` (screenshots and tests).
    static func launchRoute(_ arguments: [String] = CommandLine.arguments) -> MobileRoute? {
        guard let value = arguments.first(where: { $0.hasPrefix("--open=") })?.dropFirst("--open=".count) else {
            return nil
        }
        switch value {
        case "today": return .today
        case "scheduled": return .scheduled
        case "runs": return .runs
        case "knowledge": return .knowledge
        case "inbox": return .list(.inbox)
        case let task where task.hasPrefix("task:"): return ItemID(String(task.dropFirst(5))).map { .task($0) }
        default: return ItemID(String(value)).map { .list(.list($0)) }
        }
    }

}
