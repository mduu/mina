import DesignSystem
import FeatureActivity
import MinaCore
import SwiftUI

extension RootView {
    /// One status line: add a list on the left, where the data lives and the Claude usage on the right; an update
    /// or unreadable files add a line above it only while there is something to say.
    var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            UpdateSidebarFooterItem()
            if model.loading != .ready {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(model.loading == .starting ? "Loading…" : "Updating from iCloud…")
                }
                .font(.caption)
                .foregroundStyle(palette.sbText2)
                .help(
                    model.loading == .starting
                        ? "Mina is reading its files" : "Showing this Mac's last copy while iCloud brings it up to date"
                )
                .transition(.opacity)
            }
            if !model.snapshot.problems.isEmpty {
                Button {
                    showsProblems = true
                } label: {
                    Label(
                        "\(model.snapshot.problems.count) files can't be read", systemImage: "exclamationmark.triangle")
                }
                .buttonStyle(.plain)
                .foregroundStyle(palette.warning)
                .font(.caption)
                .help("Show the files Mina could not read")
                .popover(isPresented: $showsProblems) { problemList }
            }
            HStack(spacing: 10) {
                Menu {
                    Button("New List…") { showsNewList = true }
                    Button("New Group…") { showsNewGroup = true }
                } label: {
                    Label("Add List", systemImage: "plus.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Add a list or a group of lists")
                Spacer(minLength: 4)
                if let root = model.dataRoot {
                    Image(systemName: root.kind == .iCloud ? "icloud" : "folder")
                        .foregroundStyle(palette.sbText2)
                        .help(
                            root.kind == .iCloud ? "Data in iCloud: \(root.url.path)" : "Data folder: \(root.url.path)"
                        )
                        .accessibilityLabel(root.kind == .iCloud ? "Data in iCloud" : "Data folder \(root.url.path)")
                }
                ClaudeUsageButton(model: model.usage)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

}
