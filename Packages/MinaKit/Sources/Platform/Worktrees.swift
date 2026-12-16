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

        public init(
            storage: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appending(path: "Mina", directoryHint: .isDirectory),
            cloneMap: [String: String] = [:]
        ) {
            worktrees = storage.appending(path: "worktrees", directoryHint: .isDirectory)
            clones = storage.appending(path: "clones", directoryHint: .isDirectory)
            self.cloneMap = cloneMap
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

        /// Returns the task's worktree, making it (and cloning the repository) if needed. Runs git off the main actor.
        public func prepare(_ repository: RepositoryRef, taskID: ItemID, title: String) async throws -> URL {
            guard let source = source(of: repository) else { throw WorktreeError.noSource(repository.displayName) }
            let folder = folder(for: repository, taskID: taskID, title: title)
            let manager = FileManager.default
            if manager.fileExists(atPath: folder.appending(path: ".git").path) {
                Self.markUsed(folder)
                return folder
            }
            if !manager.fileExists(atPath: source.appending(path: ".git").path) {
                guard let github = repository.github else { throw WorktreeError.noSource(source.path) }
                try manager.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
                try await Self.git(
                    ["clone", "--quiet", "https://github.com/\(github).git", source.path],
                    in: source.deletingLastPathComponent())
            }
            try manager.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
            let branch = Self.branch(taskID: taskID, title: title)
            let arguments: [String]
            if await Self.exists("refs/heads/\(branch)", in: source) {
                arguments = ["worktree", "add", folder.path, branch]
            } else if await Self.exists("refs/remotes/origin/\(branch)", in: source) {
                // Its worktree was cleaned up once its work was pushed: carry on from there.
                arguments = ["worktree", "add", "-b", branch, folder.path, "origin/\(branch)"]
            } else {
                arguments = ["worktree", "add", "-b", branch, folder.path, "HEAD"]
            }
            try await Self.git(arguments, in: source)
            return folder
        }

        private static func exists(_ ref: String, in repository: URL) async -> Bool {
            (try? await git(["rev-parse", "--verify", "--quiet", ref], in: repository)) != nil
        }

        /// Its folder's date tells the cleanup when a worktree was last used (`WorktreeCleaner`).
        static func markUsed(_ folder: URL) {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: folder.path)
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
