import AppKit
import DesignSystem
import MinaCore
import Platform
import SwiftUI

/// Mina's worktrees on this Mac (`specs/architecture.md` §5.3): what they are for, how much space they take, and
/// whether removing one would lose work; cleaned up by hand or by the automatic rule.
struct WorktreeSettingsSection: View {
    let model: AppModel
    @State private var rows: [WorktreeRow]?
    @State private var outcome: String?
    @State private var working = false

    var body: some View {
        Section("Worktrees") {
            Text(
                """
                Sessions and runs work in worktrees of their own, on a branch “mina/…”. Mina removes one when its \
                task is done, its branch was merged, or it was not used for 14 days, never while it has \
                uncommitted changes or unpushed commits.
                """
            )
            .font(.caption).foregroundStyle(.secondary)
            if let rows {
                if rows.isEmpty {
                    Text("No worktrees on this Mac.").foregroundStyle(.secondary)
                }
                ForEach(rows) { row in
                    WorktreeRowView(row: row, working: working) {
                        NSWorkspace.shared.activateFileViewerSelecting([row.entry.folder])
                    } onRemove: {
                        run { await model.removeWorktree(row.entry) }
                    }
                }
            }
            HStack {
                Button("Clean Up Now") {
                    run {
                        let report = await model.cleanUpWorktrees()
                        outcome =
                            report.kept.isEmpty
                            ? String(localized: "Removed: \(report.removed.count)")
                            : String(
                                localized:
                                    "Removed: \(report.removed.count), kept with work in them: \(report.kept.count)")
                    }
                }
                .disabled(working)
                .help("Remove the worktrees that are due now")
                if let outcome { Text(outcome).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .task { rows = await model.worktreeRows() }
    }

    private func run(_ action: @escaping @MainActor () async -> Void) {
        working = true
        Task {
            await action()
            rows = await model.worktreeRows()
            working = false
        }
    }
}

/// One worktree: what it is for, where it stands, and its actions.
private struct WorktreeRowView: View {
    let row: WorktreeRow
    let working: Bool
    let onReveal: () -> Void
    let onRemove: () -> Void
    @Environment(\.minaPalette) private var palette

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.owner ?? row.entry.folder.lastPathComponent).lineLimit(1)
                Text(details).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if let warning {
                    Text(warning).font(.caption).foregroundStyle(palette.warning)
                }
            }
            Spacer()
            Button(action: onReveal) { Image(systemName: "folder") }
                .buttonStyle(.borderless)
                .help("Show in Finder")
                .accessibilityLabel("Show in Finder")
            Button(action: onRemove) { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .disabled(working || row.inUse || !row.health.isSafe)
                .help(removeHelp)
                .accessibilityLabel("Remove Worktree")
        }
    }

    private var details: String {
        let used = row.entry.lastUsed.formatted(.relative(presentation: .named))
        let size = ByteCountFormatter.string(fromByteCount: row.size, countStyle: .file)
        return [row.entry.repository, row.health.branch, used, size].compactMap(\.self).joined(separator: " · ")
    }

    private var warning: String? {
        if row.inUse { return String(localized: "In use") }
        if row.health.hasChanges { return String(localized: "Uncommitted changes") }
        if !row.health.isSafe { return String(localized: "Commits not pushed") }
        return nil
    }

    private var removeHelp: String {
        if row.inUse { return String(localized: "A session or run works in it") }
        if !row.health.isSafe {
            return String(localized: "It has work that is nowhere else: commit and push it, or remove it in git")
        }
        return String(localized: "Remove the worktree and its branch “mina/…” (nothing is lost)")
    }
}

#Preview {
    let entry = WorktreeCleaner.Entry(
        folder: URL(filePath: "/tmp/worktrees/repo/mina-fix-login-7k3m9pqa"), ownerID: ItemID.random(),
        repository: "repo", clone: nil, lastUsed: Date().addingTimeInterval(-86_400))
    Form {
        WorktreeRowView(
            row: WorktreeRow(
                entry: entry, owner: "Fix the login",
                health: .init(branch: "mina/fix-login-7k3m9pqa", hasChanges: true, unpushedCommits: 0, merged: false),
                size: 12_000_000, inUse: false),
            working: false, onReveal: {}, onRemove: {})
    }
    .formStyle(.grouped)
    .frame(width: 520)
}
