#if os(macOS)
    import Foundation
    import MinaCore

    /// Finds and removes Mina's worktrees and their `mina/…` branches; the rules are in `specs/architecture.md` §5.3.
    public struct WorktreeCleaner: Sendable {
        public var manager: WorktreeManager
        var processes: any ProcessRunning = SystemProcessRunner()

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
            /// The data folder it was last used for; `nil` for worktrees from before Mina noted it.
            public var dataRoot: String?

            public var id: String { folder.path }

            public init(
                folder: URL, ownerID: ItemID, repository: String, clone: URL?, lastUsed: Date, dataRoot: String? = nil
            ) {
                self.folder = folder
                self.ownerID = ownerID
                self.repository = repository
                self.clone = clone
                self.lastUsed = lastUsed
                self.dataRoot = dataRoot
            }

            /// Whether `directory` is the worktree or inside it.
            public func contains(_ directory: URL) -> Bool {
                let mine = folder.standardizedFileURL.path
                let other = directory.standardizedFileURL.path
                return other == mine || other.hasPrefix(mine + "/")
            }
        }

        /// What is in a worktree that a removal could lose.
        public struct Health: Sendable, Equatable {
            public var branch: String?
            public var hasChanges: Bool
            /// Commits on no other local branch and no remote.
            public var unpushedCommits: Int
            /// Pushed once, and the remote branch deleted since (after a merge, or a pull request closed).
            public var upstreamGone: Bool
            /// It has commits of its own, and merging it into `origin`'s default branch changes nothing: its work is
            /// there (also when squash-merged).
            public var contentMerged: Bool

            public init(
                branch: String?, hasChanges: Bool, unpushedCommits: Int, upstreamGone: Bool = false,
                contentMerged: Bool = false
            ) {
                self.branch = branch
                self.hasChanges = hasChanges
                self.unpushedCommits = unpushedCommits
                self.upstreamGone = upstreamGone
                self.contentMerged = contentMerged
            }

            /// Removing it loses nothing tracked: no changes, and every commit is elsewhere or its work merged. Files
            /// git ignores (build output, a local `.env`) go with it.
            public var isSafe: Bool { !hasChanges && (unpushedCommits == 0 || contentMerged) }

            public var merged: Bool { upstreamGone || contentMerged }
        }

        /// Where a worktree's task or automation stands.
        public enum Owner: Sendable, Equatable {
            case open
            case done
            /// Missing while the container was not fully readable, so maybe not deleted: no reason by itself.
            case unknown
        }

        public enum Reason: Sendable, Equatable {
            case ownerDone
            case merged
            case unused
        }

        public enum CleanupError: Error, Equatable {
            case outsideStorage(String)
            /// Uncommitted changes or commits that exist nowhere else.
            case wouldLoseWork(String)
            /// A process works in it, or it was used since it was listed.
            case inUse(String)
        }

        /// The automatic rule.
        public static func reason(lastUsed: Date, owner: Owner, merged: Bool, now: Date = .now) -> Reason? {
            if owner == .done { return .ownerDone }
            if merged { return .merged }
            if now.timeIntervalSince(lastUsed) > retention { return .unused }
            return nil
        }

        /// The worktrees of the data folder `dataRoot` (with `unmarked`, also those that never noted one), most
        /// recently used first. Instances on other data folders share the worktrees folder.
        public func inventory(dataRoot: URL, unmarked: Bool) async -> [Entry] {
            let root = dataRoot.standardizedFileURL.path
            return await inventory().filter { $0.dataRoot.map { $0 == root } ?? unmarked }
        }

        /// Every worktree on disk, most recently used first.
        public func inventory() async -> [Entry] {
            let files = FileManager.default
            var entries: [Entry] = []
            for repository in Self.folders(in: manager.worktrees) {
                for folder in Self.folders(in: repository)
                where files.fileExists(atPath: folder.appending(path: ".git").path) {
                    guard let id = WorktreeManager.ownerID(ofFolder: folder.lastPathComponent) else { continue }
                    entries.append(
                        Entry(
                            folder: folder, ownerID: id, repository: repository.lastPathComponent,
                            clone: Self.clone(ofWorktree: folder), lastUsed: Self.lastUsed(folder),
                            dataRoot: WorktreeManager.dataRoot(of: folder)))
                }
            }
            return entries.sorted { $0.lastUsed > $1.lastUsed }
        }

        /// Reads the worktree's state; anything unknown counts as work that could be lost.
        public func health(of entry: Entry) async -> Health {
            let folder = entry.folder
            let head = try? await git(["symbolic-ref", "--quiet", "--short", "HEAD"], in: folder)
            // Explicit: a user's `status.showUntrackedFiles=no` would hide new files.
            let status = try? await git(["status", "--porcelain", "--untracked-files=normal"], in: folder)
            var unpushed = ["rev-list", "--count", "HEAD", "--not", "--remotes"]
            // With `--branches`, the pattern leaves out `refs/heads/`.
            if let head { unpushed += ["--exclude=\(head)"] }
            unpushed += ["--branches"]
            var health = Health(
                branch: head, hasChanges: status.map { !$0.isEmpty } ?? true,
                unpushedCommits: (try? await git(unpushed, in: folder)).flatMap { Int($0) } ?? Int.max)
            if let head {
                let track = try? await git(
                    ["for-each-ref", "--format=%(upstream:track)", "refs/heads/\(head)"], in: folder)
                health.upstreamGone = track?.contains("[gone]") == true
            }
            health.contentMerged = await isContentMerged(folder)
            return health
        }

        private func isContentMerged(_ folder: URL) async -> Bool {
            var base: String?
            for ref in ["refs/remotes/origin/HEAD", "refs/remotes/origin/main", "refs/remotes/origin/master"]
            where (try? await git(["rev-parse", "--verify", "--quiet", ref], in: folder)) != nil {
                base = ref
                break
            }
            // Commits that cancel each other out (or are empty) also merge to the base's tree: the branch must change
            // something against where it started.
            guard let base,
                let own = try? await git(["rev-list", "--count", "\(base)..HEAD"], in: folder), own != "0",
                let start = try? await git(["merge-base", base, "HEAD"], in: folder),
                let startTree = try? await git(["rev-parse", "\(start)^{tree}"], in: folder),
                let headTree = try? await git(["rev-parse", "HEAD^{tree}"], in: folder), headTree != startTree,
                let merged = try? await git(["merge-tree", "--write-tree", base, "HEAD"], in: folder),
                let tree = try? await git(["rev-parse", "\(base)^{tree}"], in: folder)
            else { return false }
            return merged.split(separator: "\n").first.map(String.init) == tree
        }

        /// The disk space a worktree takes (its own files; the clone's objects are shared).
        public func size(of entry: Entry) async -> Int64 { Self.allocatedSize(of: entry.folder) }

        /// The working folders of this user's processes: finds sessions continued in an external terminal, which
        /// Mina does not know. An editor with the worktree open usually does not show up. `nil` when `lsof` fails.
        public func processDirectories() async -> [URL]? {
            let arguments = ["-a", "-u", String(getuid()), "-d", "cwd", "-Fn", "-w"]
            guard
                let result = try? await processes.run(
                    URL(filePath: "/usr/sbin/lsof"), arguments: arguments, workingDirectory: nil, input: nil)
            else { return nil }
            let folders = result.standardOutput.split(separator: "\n").filter { $0.hasPrefix("n/") }
                .map { URL(filePath: String($0.dropFirst()), directoryHint: .isDirectory) }
            // Mina itself has one: none at all means the answer is not to be trusted.
            return folders.isEmpty ? nil : folders
        }

        /// Removes a worktree with `git worktree remove` in its clone, then its `mina/…` branch. Refuses one that
        /// would lose work, that a process works in, or that was used since `entry` was read.
        public func remove(_ entry: Entry) async throws {
            let root = manager.worktrees.standardizedFileURL.path + "/"
            guard entry.folder.standardizedFileURL.path.hasPrefix(root) else {
                throw CleanupError.outsideStorage(entry.folder.path)
            }
            guard Self.lastUsed(entry.folder) <= entry.lastUsed, let running = await processDirectories(),
                !running.contains(where: entry.contains)
            else { throw CleanupError.inUse(entry.folder.path) }
            let health = await health(of: entry)
            guard health.isSafe else { throw CleanupError.wouldLoseWork(entry.folder.path) }
            let files = FileManager.default
            guard let clone = entry.clone, files.fileExists(atPath: clone.path) else {
                throw CleanupError.wouldLoseWork(entry.folder.path)
            }
            // Without `--force`: git checks once more for changes saved since, and for a lock. Files it ignores don't
            // hold it back.
            try await WorktreeManager.git(["worktree", "remove", entry.folder.path], in: clone)
            _ = try? await git(["worktree", "prune"], in: clone)
            if let branch = health.branch, branch.hasPrefix("mina/") {
                _ = try? await git(["branch", "-D", branch], in: clone)
            }
            let parent = entry.folder.deletingLastPathComponent()
            if (try? files.contentsOfDirectory(atPath: parent.path))?.isEmpty == true {
                try? files.removeItem(at: parent)
            }
        }

        public struct Report: Sendable, Equatable {
            public var removed: [Entry] = []
            /// Due, but kept: removing them would lose changes or commits.
            public var kept: [Entry] = []
            public var failed: [Entry] = []

            public init() {}
        }

        /// Removes the `entries` the automatic rule selects. `isInUse` is asked right before each removal, so a
        /// session started meanwhile keeps its worktree.
        public func cleanUp(
            _ entries: [Entry], owner: @Sendable (ItemID) -> Owner, isInUse: @Sendable (Entry) async -> Bool,
            now: Date = .now
        ) async -> Report {
            var report = Report()
            for entry in entries {
                let merged = await health(of: entry).merged
                guard
                    Self.reason(lastUsed: entry.lastUsed, owner: owner(entry.ownerID), merged: merged, now: now) != nil,
                    await !isInUse(entry)
                else { continue }
                do {
                    try await remove(entry)
                    report.removed.append(entry)
                } catch CleanupError.wouldLoseWork {
                    report.kept.append(entry)
                } catch CleanupError.inUse {
                    continue
                } catch {
                    report.failed.append(entry)
                }
            }
            return report
        }

        /// git in the worktree, without optional locks (a session may run git there at the same time), trimmed.
        private func git(_ arguments: [String], in folder: URL) async throws -> String {
            try await WorktreeManager.git(["--no-optional-locks"] + arguments, in: folder)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        private static func lastUsed(_ folder: URL) -> Date {
            // Not `resourceValues`: a URL may cache them, and `remove` needs the date as it is now.
            (try? FileManager.default.attributesOfItem(atPath: folder.path))?[.modificationDate] as? Date ?? .now
        }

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

        private static func folders(in root: URL) -> [URL] {
            let children =
                (try? FileManager.default.contentsOfDirectory(
                    at: root, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
            // Built from `root`: listed URLs may resolve symlinks (`/var` → `/private/var`).
            return children.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
                .map { root.appending(path: $0.lastPathComponent, directoryHint: .isDirectory) }
        }

        /// The clone a worktree belongs to: its git folder is `<clone>/.git/worktrees/<name>`.
        static func clone(ofWorktree folder: URL) -> URL? {
            guard let gitDir = WorktreeManager.gitDir(ofWorktree: folder)?.path,
                let marker = gitDir.range(of: "/.git/worktrees/")
            else { return nil }
            return URL(filePath: String(gitDir[..<marker.lowerBound]), directoryHint: .isDirectory)
        }
    }
#endif
