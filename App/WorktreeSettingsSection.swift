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
                task is done, its branch was merged, or it was not used for 14 days, never while it is in use or \
                has uncommitted changes or unpushed commits. Files git ignores, such as build output, go with it.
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
                        outcome = Self.outcome(of: await model.cleanUpWorktrees())
                    }
                }
                .disabled(working)
                .help("Remove the worktrees that are due now")
                if let outcome { Text(outcome).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .task { await load() }
    }

    private static func outcome(of report: WorktreeCleaner.Report) -> String {
        var parts = [String(localized: "Removed: \(report.removed.count)")]
        if !report.kept.isEmpty { parts.append(String(localized: "kept with work in them: \(report.kept.count)")) }
        if !report.failed.isEmpty { parts.append(String(localized: "could not be removed: \(report.failed.count)")) }
        return parts.joined(separator: ", ")
    }

    /// The rows at once, their sizes after (they walk every file).
    private func load() async {
        let listed = await model.worktreeRows()
        rows = listed
        for row in listed {
            let size = await model.worktreeSize(row.entry)
            if let index = rows?.firstIndex(where: { $0.id == row.id }) { rows?[index].size = size }
        }
    }

    private func run(_ action: @escaping @MainActor () async -> Void) {
        working = true
        Task {
            await action()
            working = false
            await load()
        }
    }
}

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
        let size = row.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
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
        return String(localized: "Remove the worktree and its branch “mina/…”: every commit is elsewhere")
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
                health: .init(branch: "mina/fix-login-7k3m9pqa", hasChanges: true, unpushedCommits: 0),
                size: 12_000_000, inUse: false),
            working: false, onReveal: {}, onRemove: {})
    }
    .formStyle(.grouped)
    .frame(width: 520)
}
