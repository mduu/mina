import Foundation
import Testing

@testable import FeatureSessions

struct ClaudeConnectionTests {
    @Test func theServerIsAddedForAllProjectsWithItsFolderAndHost() {
        let arguments = ClaudeConnection.addArguments(
            cli: URL(filePath: "/Applications/Mina.app/Contents/Helpers/mina"),
            dataRoot: URL(filePath: "/Users/me/Mina data"), hostID: "h7pc3m2a")
        #expect(arguments.prefix(2) == ["mcp", "add"])
        // Regression: the name right after --env's value was read as another KEY=value ("Invalid environment
        // variable format: mina"); an option must end --env's values.
        let env = arguments.firstIndex(of: "--env") ?? 0
        #expect(arguments[env + 1] == "MINA_HOST_ID=h7pc3m2a")
        #expect(arguments[env + 2].hasPrefix("--"))
        let name = arguments.firstIndex(of: "mina") ?? 0
        #expect(arguments[name - 1] == "stdio")
        #expect(arguments.contains("--scope") && arguments.contains("user"))
        #expect(arguments.contains("--transport"))
        #expect(
            arguments.suffix(3) == [
                "/Applications/Mina.app/Contents/Helpers/mina", "mcp", "--data-root=/Users/me/Mina data",
            ])
    }

    @Test func registrationIsReadFromTheUserConfiguration() {
        #expect(ClaudeConnection.isRegistered(configuration: Data(#"{"mcpServers":{"mina":{}}}"#.utf8)))
        #expect(!ClaudeConnection.isRegistered(configuration: Data(#"{"mcpServers":{"other":{}}}"#.utf8)))
        #expect(!ClaudeConnection.isRegistered(configuration: nil))
    }

    @Test func eachSkillNamesItselfAndTheToolsItUses() {
        for skill in ClaudeConnection.skills {
            #expect(skill.text.hasPrefix("---\nname: \(skill.name)\n"))
            #expect(skill.text.contains("$ARGUMENTS"))
            #expect(skill.text.contains("allowed-tools: mcp__mina__"))
        }
    }
}
