import DesignSystem
import FeaturePlanning
import FeatureSessions
import FeatureUpdates
import Platform
import ServiceManagement
import SwiftUI

/// App entry point. The `App` target is the composition root: it wires the feature slices together.
@main
struct MinaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()
    @State private var updates = UpdateModel.live()

    var body: some Scene {
        WindowGroup("Mina", id: "main") {
            RootView(model: model)
                .frame(minWidth: 1100, minHeight: 640)
                .overlay(alignment: .topTrailing) { UpdatePanel(model: updates) }
                .environment(updates)
                .minaTheme(model.theme)
                .task { updates.startAutomaticChecks() }
                .task {
                    appDelegate.model = model
                    await model.start()
                }
                .background(QuickCaptureHotKey(model: model))
        }
        .commands {
            CommandGroup(after: .newItem) {
                Button("Find…") { model.showsCommandPalette = true }
                    .keyboardShortcut("k", modifiers: .command)
                Button("New Quick Session") { model.startQuickSession() }
                    .keyboardShortcut("n", modifiers: [.command, .option])
                Button("New Quick Session in External Terminal") { model.startQuickSession(external: true) }
                    .keyboardShortcut("n", modifiers: [.command, .option, .shift])
            }
            AboutCommands()
            UpdateCommands(model: updates)
        }

        AboutWindow(updates: updates, theme: model.theme)

        WindowGroup("Session", id: "terminal", for: UUID.self) { $id in
            if let id {
                TerminalWindow(model: model, id: id)
                    .minaTheme(model.theme)
            }
        }
        .defaultSize(width: 820, height: 520)

        Window("Quick Capture", id: "quick-capture") {
            QuickCaptureCaptureWindow(model: model)
                .minaTheme(model.theme)
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .defaultPosition(.center)

        MenuBarExtra {
            MenuBarContent(model: model)
                .minaTheme(model.theme)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(model: model)
                .minaTheme(model.theme)
        }
    }
}

/// The quick capture window: closes itself after adding.
private struct QuickCaptureCaptureWindow: View {
    let model: AppModel
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        QuickCaptureView(model: model) { dismissWindow(id: "quick-capture") }
    }
}

/// Registers ⌃⌥Space for quick capture while the app runs.
private struct QuickCaptureHotKey: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var hotKey: GlobalHotKey?

    var body: some View {
        Color.clear.onAppear {
            guard hotKey == nil else { return }
            hotKey = GlobalHotKey(
                keyCode: GlobalHotKey.quickCapture.keyCode, modifiers: GlobalHotKey.quickCapture.modifiers
            ) {
                NSApp.activate()
                openWindow(id: "quick-capture")
            }
        }
    }
}

/// The menu bar icon: a ticked list while sessions or runs are in progress, and how many need you (nothing runs
/// unseen). It doesn't move: an endless pulse redrew the menu bar many times a second for as long as a session lived.
private struct MenuBarLabel: View {
    let model: AppModel

    var body: some View {
        let active = model.sessions.active.count + model.activeAutomationRuns.count
        let needing = model.sessions.needingYou.count
        HStack(spacing: 2) {
            Image(systemName: active > 0 ? "checklist.checked" : "checklist")
            if needing > 0 { Text("\(needing)") }
        }
        .help(active > 0 ? "\(active) sessions or automation runs in progress" : "Mina")
    }
}

/// The menu bar item: the current or next meeting with its note, and quick capture.
private struct MenuBarContent: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RunningSessionsMenu(model: model)
            if let meeting = model.currentOrNextMeeting {
                Button {
                    model.openMeetingNote(for: meeting)
                } label: {
                    HStack {
                        Image(systemName: model.meetingNote(for: meeting) == nil ? "square.and.pencil" : "note.text")
                        VStack(alignment: .leading, spacing: 1) {
                            Text(meeting.title).lineLimit(1)
                            Text(
                                meeting.start <= Date()
                                    ? String(localized: "Now", comment: "The meeting is happening now")
                                    : meeting.start.formatted(date: .omitted, time: .shortened)
                            )
                            .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(model.meetingNote(for: meeting) == nil ? "Add note" : "Open note").font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("Open the note of this meeting in a floating window")
                Divider()
            }
            QuickCaptureView(model: model, width: 460)
        }
        .frame(width: 460)
    }
}

/// Asks before quitting while sessions or automation runs are in progress (specs/session_host.md §2: nothing runs
/// unseen), then stops them and lets their status files be written before the app ends.
final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: AppModel?

    /// `--appearance=dark|light` overrides the system appearance (screenshots).
    func applicationWillFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            switch CommandLine.arguments.first(where: { $0.hasPrefix("--appearance=") }) {
            case "--appearance=dark": NSApp.appearance = NSAppearance(named: .darkAqua)
            case "--appearance=light": NSApp.appearance = NSAppearance(named: .aqua)
            default: break
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            guard let model else { return .terminateNow }
            // A session whose task is gone still counts (by a placeholder title), so quitting never skips the question.
            let sessions = model.sessions.active.map {
                model.snapshot.task($0.taskID)?.title ?? String(localized: "A session")
            }
            let runs = model.runningAppAutomations.map(\.title)
            let titles = sessions + runs
            guard !titles.isEmpty else {
                guard !model.waitingUpdates.isEmpty else { return .terminateNow }
                Task {
                    await model.flushPendingUpdates()
                    sender.reply(toApplicationShouldTerminate: true)
                }
                return .terminateLater
            }
            let alert = NSAlert()
            alert.messageText =
                titles.count == 1
                ? String(localized: "Work is still running")
                : String(localized: "\(titles.count) runs are still in progress")
            alert.informativeText =
                titles.prefix(5).map { "• " + $0 }.joined(separator: "\n")
                + "\n\n" + String(localized: "Stopping ends them; you can resume sessions later from their task.")
            alert.addButton(withTitle: String(localized: "Stop All and Quit"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
            Task {
                await model.shutDown()
                sender.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        }
    }
}
