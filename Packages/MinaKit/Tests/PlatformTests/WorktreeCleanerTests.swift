import Foundation
import MinaCore
import Testing

@testable import Platform

struct WorktreeCleanerTests {
    /// A repository with one commit, and Mina's storage beside it.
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
            manager = WorktreeManager(storage: root.appending(path: "storage", directoryHint: .isDirectory))
        }

        static func commit(_ message: String, in folder: URL) async throws {
            try await WorktreeManager.git(["add", "."], in: folder)
            try await WorktreeManager.git(
                ["-c", "user.name=Test", "-c", "user.email=t@example.com", "commit", "--quiet", "-m", message],
                in: folder)
        }

        func branches() async throws -> [String] {
            try await WorktreeManager.git(["branch", "--format=%(refname:short)"], in: repository)
                .split(separator: "\n").map(String.init)
        }

        func remove() { try? FileManager.default.removeItem(at: root) }
    }

    private let task = ItemID("7k3m9pqa") ?? .random()

    @Test func namesTheWorktreeLikeItsBranchAndFindsOldFolders() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let folder = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Clean up tracking")
        #expect(folder.lastPathComponent == "mina-clean-up-tracking-7k3m9pqa")
        // Renamed task: the same worktree.
        #expect(try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Other title") == folder)
        #expect(WorktreeManager.ownerID(ofFolder: "7k3m9pqa") == task)
        #expect(WorktreeManager.ownerID(ofFolder: "mina-a-b-7k3m9pqa") == task)
        #expect(WorktreeManager.ownerID(ofFolder: "something-else") == nil)
    }

    @Test func theRule() {
        let now = Date()
        let old = now.addingTimeInterval(-WorktreeCleaner.retention - 60)
        #expect(WorktreeCleaner.reason(lastUsed: now, ownerDone: true, merged: false, now: now) == .ownerDone)
        #expect(WorktreeCleaner.reason(lastUsed: now, ownerDone: false, merged: true, now: now) == .merged)
        #expect(WorktreeCleaner.reason(lastUsed: old, ownerDone: false, merged: false, now: now) == .unused)
        #expect(WorktreeCleaner.reason(lastUsed: now, ownerDone: false, merged: false, now: now) == nil)
    }

    @Test func removesADoneTasksWorktreeAndBranch() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let folder = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Fix")
        let open = await fixture.cleaner.cleanUp(open: [task], inUse: [], openDirectories: [])
        #expect(open.removed.isEmpty)

        let busy = await fixture.cleaner.cleanUp(open: [], inUse: [task], openDirectories: [])
        #expect(busy.removed.isEmpty)
        let inside = await fixture.cleaner.cleanUp(
            open: [], inUse: [], openDirectories: [folder.appending(path: "Sources")])
        #expect(inside.removed.isEmpty)

        let done = await fixture.cleaner.cleanUp(open: [], inUse: [], openDirectories: [])
        #expect(done.removed.map(\.ownerID) == [task])
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(try await fixture.branches() == ["main"])
    }

    @Test func keepsChangesAndUnpushedCommits() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let folder = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Fix")
        try Data("draft\n".utf8).write(to: folder.appending(path: "new.txt"))
        var report = await fixture.cleaner.cleanUp(open: [], inUse: [], openDirectories: [])
        #expect(report.kept.map(\.ownerID) == [task])

        try await Fixture.commit("work", in: folder)
        report = await fixture.cleaner.cleanUp(open: [], inUse: [], openDirectories: [])
        #expect(report.kept.map(\.ownerID) == [task])
        #expect(FileManager.default.fileExists(atPath: folder.path))
        let entry = try #require(await fixture.cleaner.inventory().first)
        await #expect(throws: WorktreeCleaner.CleanupError.self) { try await fixture.cleaner.remove(entry) }

        // Merged into a local branch: nothing would be lost.
        try await WorktreeManager.git(["merge", "--quiet", "mina/fix-7k3m9pqa"], in: fixture.repository)
        report = await fixture.cleaner.cleanUp(open: [], inUse: [], openDirectories: [])
        #expect(report.removed.map(\.ownerID) == [task])
    }

    @Test func pushedWorkIsRemovedAndPickedUpAgain() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let remote = fixture.root.appending(path: "remote.git", directoryHint: .isDirectory)
        try await WorktreeManager.git(["init", "--quiet", "--bare", remote.path], in: fixture.root)
        try await WorktreeManager.git(["remote", "add", "origin", remote.path], in: fixture.repository)
        let folder = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Fix")
        try Data("work\n".utf8).write(to: folder.appending(path: "work.txt"))
        try await Fixture.commit("work", in: folder)
        try await WorktreeManager.git(["push", "--quiet", "-u", "origin", "mina/fix-7k3m9pqa"], in: folder)

        let report = await fixture.cleaner.cleanUp(open: [], inUse: [], openDirectories: [])
        #expect(report.removed.map(\.ownerID) == [task])
        #expect(try await fixture.branches() == ["main"])

        let again = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Fix")
        #expect(FileManager.default.fileExists(atPath: again.appending(path: "work.txt").path))
    }

    @Test func aMergedBranchWhoseUpstreamIsGoneIsDue() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let remote = fixture.root.appending(path: "remote.git", directoryHint: .isDirectory)
        try await WorktreeManager.git(["init", "--quiet", "--bare", remote.path], in: fixture.root)
        try await WorktreeManager.git(["remote", "add", "origin", remote.path], in: fixture.repository)
        let folder = try await fixture.manager.prepare(fixture.ref, taskID: task, title: "Fix")
        try Data("work\n".utf8).write(to: folder.appending(path: "work.txt"))
        try await Fixture.commit("work", in: folder)
        try await WorktreeManager.git(["push", "--quiet", "-u", "origin", "mina/fix-7k3m9pqa"], in: folder)
        // Squash-merged and deleted on the remote: the commits are on no remote any more.
        try await WorktreeManager.git(["push", "--quiet", "origin", "--delete", "mina/fix-7k3m9pqa"], in: folder)
        try await WorktreeManager.git(["fetch", "--quiet", "--prune"], in: fixture.repository)

        let report = await fixture.cleaner.cleanUp(open: [task], inUse: [], openDirectories: [])
        #expect(report.removed.map(\.ownerID) == [task])
    }
}
