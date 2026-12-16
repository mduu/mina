import Foundation
import MinaCore
import Testing

@testable import Platform

struct WorktreeCleanerTests {
    /// A repository with one commit and a bare `origin`, and Mina's storage beside it.
    private struct Fixture {
        let root: URL
        let repository: URL
        let manager: WorktreeManager
        var cleaner: WorktreeCleaner { WorktreeCleaner(manager: manager) }
        var ref: RepositoryRef { RepositoryRef(path: repository.path, working: true) }

        init() async throws {
            root = FileManager.default.temporaryDirectory.appending(
                path: "mina-clean-\(UUID().uuidString)", directoryHint: .isDirectory)
            repository = root.appending(path: "repo", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: repository, withIntermediateDirectories: true)
            try await WorktreeManager.git(["init", "--quiet", "-b", "main"], in: repository)
            try Data("hello\n".utf8).write(to: repository.appending(path: "README.md"))
            try await Self.commit("init", in: repository)
            let remote = root.appending(path: "remote.git", directoryHint: .isDirectory)
            try await WorktreeManager.git(["init", "--quiet", "--bare", remote.path], in: root)
            try await WorktreeManager.git(["remote", "add", "origin", remote.path], in: repository)
            try await WorktreeManager.git(["push", "--quiet", "-u", "origin", "main"], in: repository)
            manager = WorktreeManager(
                storage: root.appending(path: "storage", directoryHint: .isDirectory),
                dataRoot: root.appending(path: "data", directoryHint: .isDirectory))
        }

        static func commit(_ message: String, in folder: URL) async throws {
            try await WorktreeManager.git(["add", "."], in: folder)
            try await WorktreeManager.git(
                ["-c", "user.name=Test", "-c", "user.email=t@example.com", "commit", "--quiet", "-m", message],
                in: folder)
        }

        /// A worktree for the task with one commit of its own.
        func worktreeWithWork(_ task: ItemID, file: String = "work.txt") async throws -> URL {
            let folder = try await manager.prepare(ref, taskID: task, title: "Fix")
            try Data("work\n".utf8).write(to: folder.appending(path: file))
            try await Self.commit("work", in: folder)
            return folder
        }

        func branches() async throws -> [String] {
            try await WorktreeManager.git(["branch", "--format=%(refname:short)"], in: repository)
                .split(separator: "\n").map(String.init)
        }

        func cleanUp(_ owner: WorktreeCleaner.Owner, inUse: Bool = false) async -> WorktreeCleaner.Report {
            await cleaner.cleanUp(await cleaner.inventory(), owner: { _ in owner }, isInUse: { _ in inUse })
        }

        func remove() { try? FileManager.default.removeItem(at: root) }
    }

    private let task = ItemID("7k3m9pqa") ?? .random()

    @Test func namesTheWorktreeLikeItsBranchAndFindsOldFolders() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let folder = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Clean up tracking")
        #expect(folder.lastPathComponent == "mina-clean-up-tracking-7k3m9pqa")
        #expect(try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Other title") == folder)
        #expect(WorktreeManager.ownerID(ofFolder: "7k3m9pqa") == task)
        #expect(WorktreeManager.ownerID(ofFolder: "mina-a-b-7k3m9pqa") == task)
        #expect(WorktreeManager.ownerID(ofFolder: "something-else") == nil)
    }

    @Test func theRule() {
        let now = Date()
        let old = now.addingTimeInterval(-WorktreeCleaner.retention - 60)
        #expect(WorktreeCleaner.reason(lastUsed: now, owner: .done, merged: false, now: now) == .ownerDone)
        #expect(WorktreeCleaner.reason(lastUsed: now, owner: .open, merged: true, now: now) == .merged)
        #expect(WorktreeCleaner.reason(lastUsed: old, owner: .open, merged: false, now: now) == .unused)
        #expect(WorktreeCleaner.reason(lastUsed: now, owner: .open, merged: false, now: now) == nil)
        // A task whose file could not be read is not taken for deleted.
        #expect(WorktreeCleaner.reason(lastUsed: now, owner: .unknown, merged: false, now: now) == nil)
    }

    @Test func removesADoneTasksWorktreeAndBranch() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let folder = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Fix")
        #expect(await fixture.cleanUp(.open).removed.isEmpty)
        #expect(await fixture.cleanUp(.done, inUse: true).removed.isEmpty)
        #expect(await fixture.cleanUp(.done).removed.map(\.ownerID) == [task])
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(try await fixture.branches() == ["main"])
    }

    @Test func onlyTheDataRootItWasUsedFor() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        _ = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Fix")
        let mine = await fixture.cleaner.inventory(dataRoot: fixture.root.appending(path: "data"), unmarked: false)
        let other = await fixture.cleaner.inventory(dataRoot: fixture.root.appending(path: "demo"), unmarked: true)
        #expect(mine.map(\.ownerID) == [task])
        #expect(other.isEmpty)
    }

    @Test func keepsChangesAndUnpushedCommits() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let folder = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Fix")
        try Data("draft\n".utf8).write(to: folder.appending(path: "new.txt"))
        #expect(await fixture.cleanUp(.done).kept.map(\.ownerID) == [task])

        // Also when the user's git hides untracked files.
        try await WorktreeManager.git(["config", "status.showUntrackedFiles", "no"], in: fixture.repository)
        #expect(await fixture.cleanUp(.done).kept.map(\.ownerID) == [task])

        try await Fixture.commit("work", in: folder)
        #expect(await fixture.cleanUp(.done).kept.map(\.ownerID) == [task])
        let entry = try #require(await fixture.cleaner.inventory().first)
        await #expect(throws: WorktreeCleaner.CleanupError.self) { try await fixture.cleaner.remove(entry) }

        // Merged into a local branch: nothing would be lost.
        try await WorktreeManager.git(["merge", "--quiet", "mina/fix-7k3m9pqa"], in: fixture.repository)
        #expect(await fixture.cleanUp(.done).removed.map(\.ownerID) == [task])
    }

    @Test func aSquashMergedBranchIsDueAndSafe() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        _ = try await fixture.worktreeWithWork(task)
        try await WorktreeManager.git(["merge", "--quiet", "--squash", "mina/fix-7k3m9pqa"], in: fixture.repository)
        try await Fixture.commit("Fix (#1)", in: fixture.repository)
        try await WorktreeManager.git(["push", "--quiet", "origin", "main"], in: fixture.repository)
        #expect(await fixture.cleanUp(.open).removed.map(\.ownerID) == [task])
    }

    @Test func aPullRequestClosedWithoutMergeKeepsItsWork() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let folder = try await fixture.worktreeWithWork(task)
        try await WorktreeManager.git(["push", "--quiet", "-u", "origin", "mina/fix-7k3m9pqa"], in: folder)
        try await WorktreeManager.git(["push", "--quiet", "origin", "--delete", "mina/fix-7k3m9pqa"], in: folder)
        try await WorktreeManager.git(["fetch", "--quiet", "--prune"], in: fixture.repository)
        // Its upstream is gone, but its work is nowhere else.
        let report = await fixture.cleanUp(.open)
        #expect(report.removed.isEmpty)
        #expect(report.kept.map(\.ownerID) == [task])
    }

    @Test func aCommitAfterTheMergeIsKept() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let folder = try await fixture.worktreeWithWork(task)
        try await WorktreeManager.git(["merge", "--quiet", "--squash", "mina/fix-7k3m9pqa"], in: fixture.repository)
        try await Fixture.commit("Fix (#1)", in: fixture.repository)
        try await WorktreeManager.git(["push", "--quiet", "origin", "main"], in: fixture.repository)
        try Data("more\n".utf8).write(to: folder.appending(path: "more.txt"))
        try await Fixture.commit("more", in: folder)
        #expect(await fixture.cleanUp(.done).kept.map(\.ownerID) == [task])
    }

    @Test func pushedWorkIsPickedUpAgainAlsoUnderANewTitle() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let folder = try await fixture.worktreeWithWork(task)
        try await WorktreeManager.git(["push", "--quiet", "-u", "origin", "mina/fix-7k3m9pqa"], in: folder)
        #expect(await fixture.cleanUp(.done).removed.map(\.ownerID) == [task])
        #expect(try await fixture.branches() == ["main"])

        let again = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Renamed")
        #expect(FileManager.default.fileExists(atPath: again.appending(path: "work.txt").path))
        let branch = try await WorktreeManager.git(["rev-parse", "--abbrev-ref", "HEAD"], in: again)
        #expect(branch.trimmingCharacters(in: .whitespacesAndNewlines) == "mina/fix-7k3m9pqa")
    }

    @Test func aCommitAndItsRevertAreNotAMerge() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let folder = try await fixture.worktreeWithWork(task)
        try await WorktreeManager.git(["rm", "--quiet", "work.txt"], in: folder)
        try await Fixture.commit("undo", in: folder)
        let report = await fixture.cleanUp(.open)
        #expect(report.removed.isEmpty)
        #expect(report.kept.isEmpty)
    }

    @Test func refusesAWorktreeUsedSinceOrWorkedIn() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let folder = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Fix")
        let entry = try #require(await fixture.cleaner.inventory().first)
        var cleaner = fixture.cleaner

        cleaner.processes = FakeProcesses(output: "p1\nn\(folder.path)/Sources\n")
        await #expect(throws: WorktreeCleaner.CleanupError.inUse(folder.path)) { try await cleaner.remove(entry) }
        cleaner.processes = FakeProcesses(output: nil)
        await #expect(throws: WorktreeCleaner.CleanupError.inUse(folder.path)) { try await cleaner.remove(entry) }

        cleaner.processes = FakeProcesses(output: "p1\nn/Users\n")
        try FileManager.default.setAttributes(
            [.modificationDate: entry.lastUsed.addingTimeInterval(60)], ofItemAtPath: folder.path)
        await #expect(throws: WorktreeCleaner.CleanupError.inUse(folder.path)) { try await cleaner.remove(entry) }

        let fresh = try #require(await cleaner.inventory().first)
        try await cleaner.remove(fresh)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func aResumedSessionGetsItsFolderBack() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let folder = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Fix")
        #expect(await fixture.cleanUp(.done).removed.count == 1)
        let again = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Renamed", at: folder)
        #expect(again == folder)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "README.md").path))
    }

    @Test func aSessionResumedBesideANewerWorktreeGetsItsStateDetached() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let old = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Fix")
        #expect(await fixture.cleanUp(.done).removed.count == 1)
        let newer = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Renamed")
        #expect(newer != old)
        _ = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Renamed", at: old)
        let head = try await WorktreeManager.git(["rev-parse", "--abbrev-ref", "HEAD"], in: old)
        #expect(head.trimmingCharacters(in: .whitespacesAndNewlines) == "HEAD")
    }

    @Test func aWorktreeDeletedByHandIsMadeAgainOnItsBranch() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let folder = try await fixture.worktreeWithWork(task)
        try FileManager.default.removeItem(at: folder)
        let again = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Fix")
        let head = try await WorktreeManager.git(["rev-parse", "--abbrev-ref", "HEAD"], in: again)
        #expect(head.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("mina/"))
        #expect(FileManager.default.fileExists(atPath: again.appending(path: "work.txt").path))
    }

    @Test func theUsersOwnWorktreesStayRegistered() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        // A worktree of the user's on a disk not mounted now: its folder is missing.
        let own = fixture.root.appending(path: "own", directoryHint: .isDirectory)
        try await WorktreeManager.git(["worktree", "add", "--quiet", "-b", "own", own.path], in: fixture.repository)
        try FileManager.default.removeItem(at: own)
        _ = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Fix")
        #expect(await fixture.cleanUp(.done).removed.count == 1)
        _ = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Fix")
        let list = try await WorktreeManager.git(["worktree", "list", "--porcelain"], in: fixture.repository)
        #expect(list.contains("branch refs/heads/own"))
    }
}

/// `lsof` as a test needs it: its output, or a failure.
private struct FakeProcesses: ProcessRunning {
    let output: String?

    func run(_ executable: URL, arguments: [String], workingDirectory: URL?, input: Data?) async throws
        -> ProcessResult
    {
        guard let output else { throw CocoaError(.executableNotLoadable) }
        return ProcessResult(exitCode: 0, standardOutput: output, standardError: "")
    }
}
