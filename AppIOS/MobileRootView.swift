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

/// The tabs of the iOS app, each with its own navigation stack.
enum MobileTab: Hashable {
    case tasks, knowledge, sessions

    /// The tab a route opens in, and the route pushed there (none: the tab's own root).
    static func of(_ route: MobileRoute) -> (tab: MobileTab, push: MobileRoute?) {
        switch route {
        case .knowledge: (.knowledge, nil)
        case .page: (.knowledge, route)
        case .runs: (.sessions, nil)
        default: (.tasks, route)
        }
    }
}

/// The iOS app: tabs for tasks (capture, the smart views, the lists by group), knowledge and the sessions on the Macs.
struct MobileRootView: View {
    @Bindable var model: MobileModel
    @State private var tab = MobileTab.tasks
    @State private var paths: [MobileTab: [MobileRoute]] = [:]
    @Environment(\.minaPalette) private var palette

    var body: some View {
        TabView(selection: $tab) {
            Tab("Tasks", systemImage: "checklist", value: .tasks) {
                stack(.tasks) { MobileHome(model: model) }
            }
            Tab("Knowledge", systemImage: "books.vertical", value: .knowledge) {
                stack(.knowledge) { MobileKnowledgeList(model: model) }
            }
            Tab("Sessions", systemImage: "desktopcomputer", value: .sessions) {
                stack(.sessions) { MobileRunsList(model: model) }
            }
            .badge(needsYouCount)
        }
        // Initial too: a notification that launched the app may set the route before this view appears.
        .onChange(of: model.routeRequest, initial: true) { _, route in
            guard let route else { return }
            open(route)
            model.routeRequest = nil
        }
        // Pushed once the home is on screen and the container is read: a page pushed earlier, or one whose title and
        // content arrive after it, keeps its large title half collapsed over the content.
        .task {
            guard let route = Self.launchRoute() else { return }
            await model.start()
            if paths.values.allSatisfy(\.isEmpty) { open(route) }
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

    private func stack<Root: View>(_ tab: MobileTab, @ViewBuilder root: () -> Root) -> some View {
        let path = Binding(get: { paths[tab] ?? [] }, set: { paths[tab] = $0 })
        return NavigationStack(path: path) {
            root().navigationDestination(for: MobileRoute.self) { route in
                MobileDestination(model: model, route: route, path: path)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let target = captureTarget(path.wrappedValue.last, in: tab) {
                let today = path.wrappedValue.last == .today
                CaptureBar(
                    targetName: today ? String(localized: "Today") : model.title(of: target),
                    confirmation: captureConfirmation(path.wrappedValue.last, target)
                ) { model.quickAdd($0, to: target, startsToday: today) }
            }
        }
    }

    private func open(_ route: MobileRoute) {
        let (tab, push) = MobileTab.of(route)
        self.tab = tab
        paths[tab] = push.map { [$0] } ?? []
    }

    /// Where the capture bar adds: the list in view, the Inbox on the home, the smart views and Knowledge; none while a
    /// task, a page or the sessions are open.
    private func captureTarget(_ top: MobileRoute?, in tab: MobileTab) -> ListRef? {
        switch top {
        case nil: tab == .sessions ? nil : .inbox
        case .today, .scheduled, .knowledge: .inbox
        case .list(let ref): ref
        case .task, .page, .runs, .meeting: nil
        }
    }

    /// Where a new task lands when that is not the list in view: Scheduled shows only dated tasks, the home and
    /// Knowledge no tasks at all. On Today the task starts today, so it shows there.
    private func captureConfirmation(_ top: MobileRoute?, _ target: ListRef) -> String? {
        switch top {
        case .list, .today: nil
        default: String(localized: "Added to \(model.title(of: target))")
        }
    }

    private var needsYouCount: Int { model.snapshot.statuses.values.filter { $0.state == .needsYou }.count }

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
