import AppKit
import DesignSystem
import MinaCore
import SwiftUI

/// The pull request a task is about, above its session (specs/ux_design.md §2): *Review in Sylvra* when Sylvra is
/// installed, and *Open on GitHub*.
struct PullRequestBar: View {
    let link: PullRequestLink
    @Environment(\.minaPalette) private var palette
    @Environment(\.openURL) private var openURL

    static let sylvraBundleID = "com.marcduerst.sylvra"

    private var sylvra: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.sylvraBundleID) }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.triangle.pull").foregroundStyle(palette.text2)
            Text("\(link.repository) #\(link.number)")
                .font(.callout.weight(.semibold))
                .lineLimit(1)
            Spacer()
            if let sylvra {
                Button("Review in Sylvra") {
                    NSWorkspace.shared.open(
                        [link.url], withApplicationAt: sylvra, configuration: NSWorkspace.OpenConfiguration())
                }
                .help("Open this pull request in Sylvra to review it")
            }
            Button("Open on GitHub") { openURL(link.url) }
                .help("Open the pull request in the browser")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(palette.elevated)
    }
}
