import FeatureSessions
import Foundation
import Platform

/// Connects Claude Code to Mina on the user's request (Settings › Sessions): registers `mina mcp` for all their
/// projects and writes the skills `/mina-start`, `/mina-link` and `/mina-task` (`ClaudeConnection`).
@MainActor @Observable
final class ClaudeConnectionModel {
    private(set) var isRegistered = false
    private(set) var skillsInstalled = false
    private(set) var isWorking = false
    private(set) var message: String?

    private let home = FileManager.default.homeDirectoryForCurrentUser

    /// The `mina` tool inside Mina.app (release builds; a build from Xcode has none).
    var cli: URL? {
        let url = Bundle.main.bundleURL.appending(path: "Contents/Helpers/mina")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    private var skillsFolder: URL { home.appending(path: ".claude/skills", directoryHint: .isDirectory) }

    func refresh() {
        isRegistered = ClaudeConnection.isRegistered(
            configuration: try? Data(contentsOf: home.appending(path: ".claude.json")))
        skillsInstalled = ClaudeConnection.skills.allSatisfy { skill in
            FileManager.default.fileExists(atPath: skillsFolder.appending(path: "\(skill.name)/SKILL.md").path)
        }
    }

    /// Registers the server (replacing an earlier registration, whose paths may be old) and writes the skills.
    func connect(dataRoot: URL, hostID: String) {
        guard let cli, let claude = ClaudeLocator.find() else {
            message = String(localized: "Claude Code or Mina's command line tool was not found.")
            return
        }
        isWorking = true
        message = nil
        let folder = skillsFolder
        Task {
            defer {
                isWorking = false
                refresh()
            }
            do {
                let runner = SystemProcessRunner()
                let executable = URL(filePath: claude)
                _ = try? await runner.run(
                    executable, arguments: ClaudeConnection.removeArguments, workingDirectory: home, input: nil)
                let result = try await runner.run(
                    executable,
                    arguments: ClaudeConnection.addArguments(cli: cli, dataRoot: dataRoot, hostID: hostID),
                    workingDirectory: home, input: nil)
                guard result.exitCode == 0 else {
                    message = String(localized: "Claude Code did not add Mina: \(result.standardError)")
                    return
                }
                try Self.writeSkills(to: folder)
                message = String(localized: "Connected. New Claude Code sessions have Mina's tools and skills.")
            } catch {
                message = String(localized: "Claude Code did not add Mina: \(String(describing: error))")
            }
        }
    }

    private static func writeSkills(to folder: URL) throws {
        for skill in ClaudeConnection.skills {
            let directory = folder.appending(path: skill.name, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data((skill.text + "\n").utf8).write(to: directory.appending(path: "SKILL.md"), options: .atomic)
        }
    }
}
