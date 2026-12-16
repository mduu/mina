#if os(macOS)
    import Foundation
    import MinaCore

    /// Mina-managed git worktrees (`specs/architecture.md` §5.3): one per task, on a branch `mina/<slug>-<id>`, in Mina's
    /// storage, never in iCloud. A GitHub repository is cloned into Mina's cache unless this Mac maps it to a clone.
    public struct WorktreeManager: Sendable {
        public var worktrees: URL
        public var clones: URL
        /// GitHub `owner/repo` → a local clone on this Mac (settings of the device).
        public var cloneMap: [String: String]
        /// The data folder whose tasks the worktrees belong to: every instance shares the worktrees folder, so each
        /// worktree notes it, and only that instance cleans it up.
        public var dataRoot: URL?

        public init(
            storage: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appending(path: "Mina", directoryHint: .isDirectory),
            cloneMap: [String: String] = [:], dataRoot: URL? = nil
        ) {
            worktrees = storage.appending(path: "worktrees", directoryHint: .isDirectory)
            clones = storage.appending(path: "clones", directoryHint: .isDirectory)
            self.cloneMap = cloneMap
            self.dataRoot = dataRoot
        }

        public enum WorktreeError: Error, Equatable {
            case noSource(String)
            case git(String)
        }

        /// The branch of a task's worktree.
        public static func branch(taskID: ItemID, title: String) -> String {
            "mina/\(Slug.make(title, maxLength: 32))-\(taskID.rawValue)"
        }

        /// The repository a worktree is made from: a local path, a mapped clone, or Mina's cached clone.
        public func source(of repository: RepositoryRef) -> URL? {
            if let path = repository.path {
                return URL(filePath: (path as NSString).expandingTildeInPath, directoryHint: .isDirectory)
            }
            guard let github = repository.github else { return nil }
            if let mapped = cloneMap[github] {
                return URL(filePath: (mapped as NSString).expandingTildeInPath, directoryHint: .isDirectory)
            }
            return clones.appending(path: github, directoryHint: .isDirectory)
        }

        /// The worktree folder of a task in a repository: named like its branch (`mina-<slug>-<id>`), so it reads as
        /// Mina's in `git worktree list`. An existing folder of the task is found by its ID, also one named before
        /// (only `<id>`) or under an earlier title.
        public func folder(for repository: RepositoryRef, taskID: ItemID, title: String) -> URL {
            let parent = worktrees.appending(
                path: repository.displayName.replacingOccurrences(of: "/", with: "-"), directoryHint: .isDirectory)
            let names = (try? FileManager.default.contentsOfDirectory(atPath: parent.path)) ?? []
            let name =
                names.sorted().first { Self.ownerID(ofFolder: $0) == taskID }
                ?? Self.branch(taskID: taskID, title: title).replacingOccurrences(of: "/", with: "-")
            return parent.appending(path: name, directoryHint: .isDirectory)
        }

        /// The task or automation a worktree folder belongs to: `mina-<slug>-<id>`, or only `<id>`.
        public static func ownerID(ofFolder name: String) -> ItemID? {
            if let id = ItemID(name) { return id }
            guard name.hasPrefix("mina-"), let last = name.split(separator: "-").last else { return nil }
            return ItemID(String(last))
        }

        /// Returns the task's worktree, making it (and cloning the repository) if needed. Pass `folder` to resume a
        /// session whose worktree was cleaned up: Claude Code keeps conversations per folder.
        public func prepare(_ repository: RepositoryRef, taskID: ItemID, title: String, at folder: URL? = nil)
            async throws -> URL
        {
            guard let source = source(of: repository) else { throw WorktreeError.noSource(repository.displayName) }
            let folder = folder ?? self.folder(for: repository, taskID: taskID, title: title)
            let manager = FileManager.default
            if !manager.fileExists(atPath: folder.appending(path: ".git").path) {
                if !manager.fileExists(atPath: source.appending(path: ".git").path) {
                    guard let github = repository.github else { throw WorktreeError.noSource(source.path) }
                    try manager.createDirectory(
                        at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try await Self.git(
                        ["clone", "--quiet", "https://github.com/\(github).git", source.path],
                        in: source.deletingLastPathComponent())
                }
                try manager.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
                // Still registered if it was deleted by hand; git refuses without `--force` if it holds anything.
                _ = try? await Self.git(["worktree", "remove", folder.path], in: source)
                try await Self.git(
                    await addArguments(folder: folder, taskID: taskID, title: title, in: source), in: source)
            }
            Self.markUsed(folder)
            if let dataRoot { Self.setDataRoot(dataRoot, of: folder) }
            return folder
        }

        /// `git worktree add` on the task's branch, found by its ID (the title may have changed): a local one, else
        /// one on `origin` (its worktree was cleaned up once its work was pushed), else a new one.
        private func addArguments(folder: URL, taskID: ItemID, title: String, in source: URL) async -> [String] {
            let refs =
                (try? await Self.git(
                    ["for-each-ref", "--format=%(refname)", "refs/heads/mina/", "refs/remotes/origin/mina/"],
                    in: source))?
                .split(separator: "\n").map(String.init).filter { $0.hasSuffix("-\(taskID.rawValue)") } ?? []
            if let local = refs.first(where: { $0.hasPrefix("refs/heads/") }) {
                let branch = String(local.dropFirst("refs/heads/".count))
                guard let holder = await checkout(of: local, in: source) else {
                    return ["worktree", "add", folder.path, branch]
                }
                // Mina's own worktree deleted by hand would still hold the branch: only that one is unregistered, not
                // `git worktree prune`, which would also drop the user's worktrees on a disk not mounted now.
                if !FileManager.default.fileExists(atPath: holder.path), isInStorage(holder),
                    (try? await Self.git(["worktree", "remove", holder.path], in: source)) != nil
                {
                    return ["worktree", "add", folder.path, branch]
                }
                // A branch is checked out in one worktree only: a session resumed in an older folder of the task gets
                // its state, detached.
                return ["worktree", "add", "--detach", folder.path, branch]
            }
            if let remote = refs.first {
                let branch = String(remote.dropFirst("refs/remotes/origin/".count))
                return ["worktree", "add", "-b", branch, folder.path, "origin/\(branch)"]
            }
            return ["worktree", "add", "-b", Self.branch(taskID: taskID, title: title), folder.path, "HEAD"]
        }

        /// Whether a folder lies in Mina's worktrees, also when git names it by its real path (`/private/var/…`).
        private func isInStorage(_ folder: URL) -> Bool {
            let storage = [worktrees.standardizedFileURL.path, Self.realPath(worktrees)].map { $0 + "/" }
            return storage.contains { folder.standardizedFileURL.path.hasPrefix($0) }
        }

        private static func realPath(_ url: URL) -> String {
            guard let resolved = realpath(url.path, nil) else { return url.path }
            defer { free(resolved) }
            return String(cString: resolved)
        }

        /// The worktree that has `ref` (`refs/heads/…`) checked out, if any.
        private func checkout(of ref: String, in source: URL) async -> URL? {
            let list = (try? await Self.git(["worktree", "list", "--porcelain"], in: source)) ?? ""
            for block in list.components(separatedBy: "\n\n") {
                let lines = block.split(separator: "\n").map(String.init)
                guard lines.contains("branch \(ref)"),
                    let path = lines.first(where: { $0.hasPrefix("worktree ") })?.dropFirst("worktree ".count)
                else { continue }
                return URL(filePath: String(path), directoryHint: .isDirectory)
            }
            return nil
        }

        /// Its folder's date tells the cleanup when a worktree was last used (`WorktreeCleaner`).
        public static func markUsed(_ folder: URL) {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: folder.path)
        }

        /// The worktree's own folder in its clone's `.git` (`gitdir:` in its `.git` file): Mina's notes about it live
        /// there, outside the checkout, so they never show as changes.
        static func gitDir(ofWorktree folder: URL) -> URL? {
            guard let text = try? String(contentsOf: folder.appending(path: ".git"), encoding: .utf8),
                let range = text.range(of: "gitdir: ")
            else { return nil }
            let path = text[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            return URL(filePath: path, directoryHint: .isDirectory)
        }

        static func dataRoot(of folder: URL) -> String? {
            guard let file = gitDir(ofWorktree: folder)?.appending(path: "mina-data-root"),
                let text = try? String(contentsOf: file, encoding: .utf8)
            else { return nil }
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        static func setDataRoot(_ root: URL, of folder: URL) {
            guard let file = gitDir(ofWorktree: folder)?.appending(path: "mina-data-root") else { return }
            try? Data(root.standardizedFileURL.path.utf8).write(to: file, options: .atomic)
        }

        /// Whether a worktree has uncommitted changes (it is then never removed automatically).
        public func isDirty(_ folder: URL) async -> Bool {
            let output = (try? await Self.git(["--no-optional-locks", "status", "--porcelain"], in: folder)) ?? ""
            return !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        /// Runs git with an argument array (never a shell string) and returns its output.
        @discardableResult
        static func git(_ arguments: [String], in directory: URL) async throws -> String {
            do {
                return try await GitRunner().run(arguments, in: directory, environment: ["GIT_TERMINAL_PROMPT": "0"])
            } catch GitError.failed(_, let message) {
                throw WorktreeError.git(message)
            }
        }
    }
#endif
