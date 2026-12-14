import AgentAccess
import Foundation
import MCP
import MinaCore
import MinaStore
import Platform

/// `mina mcp`: Mina's tools over stdio, for sessions started outside Mina (`specs/architecture.md` §6).
/// Data root: `--data-root=<path>`, else `MINA_DATA_ROOT`, else the app's resolution. Scope: `MINA_TASK_ID` and
/// `MINA_HOST_ID` (default: this Mac).
enum MCPCommand {
    static func run(_ arguments: [String], environment: [String: String] = ProcessInfo.processInfo.environment) async
        -> Int32
    {
        let root = dataRoot(arguments, environment: environment)
        let store = ContainerStore(layout: ContainerLayout(root: root))
        do {
            try await store.prepare()
            _ = try await store.load()
        } catch {
            FileHandle.standardError.write(Data("mina mcp: cannot open \(root.path): \(error)\n".utf8))
            return 1
        }
        // Claude Code gives its stdio servers the session's id; the server runs in the session's folder.
        let scope = CommandScope(
            taskID: environment["MINA_TASK_ID"].flatMap(ItemID.init),
            hostID: environment["MINA_HOST_ID"] ?? HostIdentity.current { ItemID.random().rawValue }.id,
            agentSessionID: environment["CLAUDE_CODE_SESSION_ID"],
            directory: FileManager.default.currentDirectoryPath)
        let server = await MCPTools.makeServer(table: CommandTable(store: store), scope: scope)
        do {
            try await server.start(transport: StdioTransport())
            await server.waitUntilCompleted()
            return 0
        } catch {
            FileHandle.standardError.write(Data("mina mcp: \(error)\n".utf8))
            return 1
        }
    }

    static func dataRoot(_ arguments: [String], environment: [String: String]) -> URL {
        if !arguments.contains(where: { $0.hasPrefix("--data-root=") }), let path = environment["MINA_DATA_ROOT"],
            !path.isEmpty
        {
            return URL(filePath: (path as NSString).expandingTildeInPath, directoryHint: .isDirectory)
        }
        return DataRoot.resolve(arguments: arguments).url
    }
}
