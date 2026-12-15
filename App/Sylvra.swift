import AppKit

/// Sylvra, the review app (specs/ux_design.md §2): a task's pull request opens there with *Review in Sylvra*.
enum Sylvra {
    static let bundleID = "com.marcduerst.sylvra"

    /// The installed Sylvra; nil hides the button.
    static var app: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }
}
