import AppKit
import SwiftUI

/// Light, dark or the system's appearance, chosen per Mac (the iOS app is always dark: specs/ux_design.md §7).
enum AppearanceSetting: String, CaseIterable, Identifiable {
    case auto, light, dark

    static let storageKey = "appearance"

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .auto: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// `--appearance=light|dark` overrides the setting for one launch (screenshots).
    static let launchOverride = CommandLine.arguments.first { $0.hasPrefix("--appearance=") }
        .flatMap { AppearanceSetting(rawValue: String($0.dropFirst("--appearance=".count))) }

    static var stored: AppearanceSetting {
        UserDefaults.standard.string(forKey: storageKey).flatMap(AppearanceSetting.init(rawValue:)) ?? .auto
    }

    /// Sets the app-wide appearance, so every window follows: the main window, quick capture, the menu bar extra.
    @MainActor static func apply(_ setting: AppearanceSetting) {
        switch launchOverride ?? setting {
        case .auto: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
