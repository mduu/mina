import AutomationEngine
import Foundation
import OSLog
import Platform
import ServiceManagement

/// The background helper (specs/session_host.md §3): registered as a launch agent with SMAppService, told where the
/// data lives, listed by macOS under Login Items where the user can switch it off.
extension AppModel {
    static let helperDefaultsKey = "automations.runInBackground"

    var helperService: SMAppService { SMAppService.agent(plistName: HelperConfiguration.launchAgentPlist) }

    /// Whether the helper runs this data root's scheduled automations (registered, allowed by the user, and pointed
    /// at this root; a development instance on another folder schedules its own).
    var helperIsOn: Bool { (helperStatus == .enabled || helperRegistering) && helperServesThisRoot }

    /// Registers or unregisters the helper per the setting, and tells it the data root. Only on the normal data root:
    /// a development instance started with `--data-root` leaves the helper alone.
    func configureHelper() {
        guard let dataRoot, !CommandLine.arguments.contains(where: { $0.hasPrefix("--data-root=") }) else {
            helperStatus = helperService.status
            helperServesThisRoot = false
            scheduleAutomations()
            return
        }
        helperServesThisRoot = true
        let wanted = UserDefaults.standard.object(forKey: Self.helperDefaultsKey) as? Bool ?? true
        // Known at once (the status is read synchronously), and while it registers the helper counts as on: the
        // app must not schedule the same automation the helper may already run.
        helperStatus = helperService.status
        helperRegistering = wanted
        let configuration = HelperConfiguration(dataRoot: dataRoot.url.path, claudeArguments: Self.extraClaudeArguments)
        Task {
            helperStatus = await Self.applyHelper(wanted: wanted, configuration: configuration)
            helperRegistering = false
            scheduleAutomations()
        }
    }

    /// Saves the configuration and registers or unregisters, off the main actor; returns the resulting status.
    private nonisolated static func applyHelper(wanted: Bool, configuration: HelperConfiguration) async
        -> SMAppService.Status
    {
        await Task.detached(priority: .utility) {
            let service = SMAppService.agent(plistName: HelperConfiguration.launchAgentPlist)
            do {
                try configuration.save()
                switch (wanted, service.status) {
                case (true, .notRegistered), (true, .notFound): try service.register()
                case (false, .enabled), (false, .requiresApproval): try await service.unregister()
                default: break
                }
            } catch {
                Logger(subsystem: "com.marcduerst.mina", category: "helper").error(
                    "Helper registration failed: \(error)")
            }
            return service.status
        }.value
    }

    func setHelper(on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.helperDefaultsKey)
        configureHelper()
    }

    /// One line for Settings.
    var helperStatusText: String {
        switch helperStatus {
        case .enabled: String(localized: "Runs scheduled automations, also while Mina is closed.")
        case .requiresApproval: String(localized: "Allow Mina under System Settings → General → Login Items.")
        case .notFound:
            String(localized: "The helper is missing from this build; Mina runs automations while it is open.")
        default: String(localized: "Off: automations run only while Mina is open.")
        }
    }
}
