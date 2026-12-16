#if os(macOS)
    import Foundation
    import MinaCore

    /// Finds and removes Mina's worktrees and their `mina/…` branches (`specs/architecture.md` §5.3), as Sylvra does.
    /// A worktree is due when its task is done (or gone), its branch was merged (its upstream is gone), or it was not
    /// used for `retention`. It is never removed while in use, nor with uncommitted changes or commits that are on no
    /// other branch and no remote. Only folders inside Mina's `worktrees` folder are deleted.
    public struct WorktreeCleaner: Sendable {
        public var manager: WorktreeManager

        /// Worktrees unused for longer are removed even if their task is still open.
        public static let retention: TimeInterval = 14 * 24 * 60 * 60

        public init(manager: WorktreeManager = WorktreeManager()) {
            self.manager = manager
        }

        /// A worktree on disk: `worktrees/<repository>/mina-<slug>-<id>` (or `<id>`), where `id` is its task's or
        /// automation's.
        public struct Entry: Sendable, Hashable, Identifiable {
            public var folder: URL
            public var ownerID: ItemID
            public var repository: String
            /// The clone it belongs to, from its `.git` file.
            public var clone: URL?
            /// Set each time Mina hands the worktree to a session or a run.
            public var lastUsed: Date

            public var id: String { folder.path }

            public init(folder: URL, ownerID: ItemID, repository: String, clone: URL?, lastUsed: Date) {
                self.folder = folder
                self.ownerID = ownerID
                self.repository = repository
                self.clone = clone
                self.lastUsed = lastUsed
            }
        }

        /// What is in a worktree that a removal could lose.
        public struct Health: Sendable, Equatable {
            public var branch: String?
            public var hasChanges: Bool
            /// Commits on no other local branch and no remote.
            public var unpushedCommits: Int
            /// Its upstream is gone: pushed once, the remote branch deleted (as after merging its pull request).
            public var merged: Bool

            public init(branch: String?, hasChanges: Bool, unpushedCommits: Int, merged: Bool) {
                self.branch = branch
                self.hasChanges = hasChanges
                self.unpushedCommits = unpushedCommits
                self.merged = merged
            }

            /// Removing it loses nothing: no changes, and every commit is elsewhere (or was merged).
            public var isSafe: Bool { !hasChanges && (unpushedCommits == 0 || merged) }
        }

        public enum Reason: Sendable, Equatable {
            case ownerDone
            case merged
            case unused
        }

        public enum CleanupError: Error, Equatable {
            case outsideStorage(String)
            /// Uncommitted changes or unpushed commits: kept.
            case wouldLoseWork(String)
        }

        /// The automatic rule.
        public static func reason(lastUsed: Date, ownerDone: Bool, merged: Bool, now: Date = .now) -> Reason? {
            if ownerDone { return .ownerDone }
            if merged { return .merged }
            if now.timeIntervalSince(lastUsed) > retention { return .unused }
            return nil
        }

        /// The worktrees on disk, most recently used first.
        public func inventory() async -> [Entry] {
            let manager = FileManager.default
            var entries: [Entry] = []
            for repository in Self.folders(in: self.manager.worktrees) {
                for folder in Self.folders(in: repository)
                where manager.fileExists(atPath: folder.appending(path: ".git").path) {
                    guard let id = WorktreeManager.ownerID(ofFolder: folder.lastPathComponent) else { continue }
                    let used =
                        (try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                        ?? .now
                    entries.append(
                        Entry(
                            folder: folder, ownerID: id, repository: repository.lastPathComponent,
                            clone: Self.clone(ofWorktree: folder), lastUsed: used))
                }
            }
            return entries.sorted { $0.lastUsed > $1.lastUsed }
        }

        /// Reads the worktree's state; anything unknown counts as work that could be lost.
        public func health(of entry: Entry) async -> Health {
            let folder = entry.folder
            let head = try? await WorktreeManager.git(
                ["--no-optional-locks", "symbolic-ref", "--quiet", "--short", "HEAD"], in: folder)
            let branch = head?.trimmingCharacters(in: .whitespacesAndNewlines)
            let status = try? await WorktreeManager.git(["--no-optional-locks", "status", "--porcelain"], in: folder)
            let changes = status.map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? true
            var others = ["rev-list", "--count", "HEAD", "--not", "--remotes"]
            // With `--branches`, the pattern leaves out `refs/heads/`.
            if let branch { others += ["--exclude=\(branch)"] }
            others += ["--branches"]
            let count = try? await WorktreeManager.git(others, in: folder)
            let unpushed = count.flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? Int.max
            var merged = false
            if let branch {
                let track = try? await WorktreeManager.git(
                    ["for-each-ref", "--format=%(upstream:track)", "refs/heads/\(branch)"], in: folder)
                merged = track?.contains("[gone]") == true
            }
            return Health(branch: branch, hasChanges: changes, unpushedCommits: unpushed, merged: merged)
        }

        /// The disk space a worktree takes (its own files; the clone's objects are shared).
        public func size(of entry: Entry) async -> Int64 { Self.allocatedSize(of: entry.folder) }

        private static func allocatedSize(of folder: URL) -> Int64 {
            guard
                let files = FileManager.default.enumerator(
                    at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey], options: [])
            else { return 0 }
            var total: Int64 = 0
            for case let file as URL in files {
                let size = try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize
                total += Int64(size ?? 0)
            }
            return total
        }

        /// Removes a worktree with `git worktree remove` in its clone, then its `mina/…` branch. Refuses one that
        /// would lose work (`CleanupError.wouldLoseWork`).
        public func remove(_ entry: Entry) async throws {
            let root = manager.worktrees.standardizedFileURL.path + "/"
            guard entry.folder.standardizedFileURL.path.hasPrefix(root) else {
                throw CleanupError.outsideStorage(entry.folder.path)
            }
            let health = await health(of: entry)
            guard health.isSafe else { throw CleanupError.wouldLoseWork(entry.folder.path) }
            let files = FileManager.default
            if let clone = entry.clone, files.fileExists(atPath: clone.path) {
                _ = try? await WorktreeManager.git(["worktree", "remove", "--force", entry.folder.path], in: clone)
            }
            if files.fileExists(atPath: entry.folder.path) { try files.removeItem(at: entry.folder) }
            if let clone = entry.clone, files.fileExists(atPath: clone.path) {
                _ = try? await WorktreeManager.git(["worktree", "prune"], in: clone)
                if let branch = health.branch, branch.hasPrefix("mina/") {
                    _ = try? await WorktreeManager.git(["branch", "-D", branch], in: clone)
                }
            }
            let parent = entry.folder.deletingLastPathComponent()
            if (try? files.contentsOfDirectory(atPath: parent.path))?.isEmpty == true {
                try? files.removeItem(at: parent)
            }
        }

        /// What a cleanup did.
        public struct Report: Sendable, Equatable {
            public var removed: [Entry] = []
            /// Due, but kept: removing them would lose changes or commits.
            public var kept: [Entry] = []
            public var failed: [Entry] = []

            public init() {}
        }

        /// Removes the worktrees the automatic rule selects. `open` are the IDs of open tasks and of automations
        /// (any other owner is done or gone); `inUse` and `openDirectories` are never touched. With `only`, just
        /// that owner's worktrees.
        public func cleanUp(
            open: Set<ItemID>, inUse: Set<ItemID>, openDirectories: [URL], only: ItemID? = nil, now: Date = .now
        ) async -> Report {
            var report = Report()
            for entry in await inventory() {
                if let only, entry.ownerID != only { continue }
                if inUse.contains(entry.ownerID) { continue }
                let path = entry.folder.standardizedFileURL.path
                if openDirectories.contains(where: {
                    let other = $0.standardizedFileURL.path
                    return other == path || other.hasPrefix(path + "/")
                }) {
                    continue
                }
                let health = await health(of: entry)
                let ownerDone = !open.contains(entry.ownerID)
                guard
                    Self.reason(lastUsed: entry.lastUsed, ownerDone: ownerDone, merged: health.merged, now: now) != nil
                else { continue }
                guard health.isSafe else {
                    report.kept.append(entry)
                    continue
                }
                do {
                    try await remove(entry)
                    report.removed.append(entry)
                } catch {
                    report.failed.append(entry)
                }
            }
            return report
        }

        private static func folders(in root: URL) -> [URL] {
            let children =
                (try? FileManager.default.contentsOfDirectory(
                    at: root, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
            // Built from `root`: listed URLs may resolve symlinks (`/var` → `/private/var`).
            return children.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
                .map { root.appending(path: $0.lastPathComponent, directoryHint: .isDirectory) }
        }

        /// The clone a worktree belongs to, from its `.git` file (`gitdir: <clone>/.git/worktrees/<name>`).
        static func clone(ofWorktree folder: URL) -> URL? {
            guard let text = try? String(contentsOf: folder.appending(path: ".git"), encoding: .utf8),
                let range = text.range(of: "gitdir: ")
            else { return nil }
            let gitDir = text[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard let marker = gitDir.range(of: "/.git/worktrees/") else { return nil }
            return URL(filePath: String(gitDir[..<marker.lowerBound]), directoryHint: .isDirectory)
        }
    }
#endif
