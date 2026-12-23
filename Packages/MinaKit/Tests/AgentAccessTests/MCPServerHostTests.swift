import Foundation
import MinaCore
import MinaStore
import Testing

@testable import AgentAccess

/// A temporary container with a running MCP host on a free loopback port.
final class HostFixture {
    let root = FileManager.default.temporaryDirectory.appending(
        path: "mina-mcp-\(UUID().uuidString)", directoryHint: .isDirectory)
    let store: ContainerStore
    let host: MCPServerHost
    private(set) var url = URL(filePath: "/")

    init() async throws {
        store = ContainerStore(layout: ContainerLayout(root: root))
        try await store.prepare()
        _ = try await store.load()
        host = MCPServerHost(table: CommandTable(store: store))
        url = try await host.start()
    }

    /// Posts one JSON-RPC message and returns the status and the decoded body (if any).
    func post(_ message: [String: Any], token: String?) async throws -> (status: Int, body: [String: Any]?) {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(
            withJSONObject: message.merging(["jsonrpc": "2.0"]) { old, _ in old })
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (status, data.isEmpty ? nil : try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// Initializes a session for the token.
    func initialize(token: String) async throws -> [String: Any]? {
        let params: [String: Any] = [
            "protocolVersion": "2025-06-18", "capabilities": [String: Any](),
            "clientInfo": ["name": "test", "version": "1"],
        ]
        let result = try await post(["id": 1, "method": "initialize", "params": params], token: token).body
        _ = try await post(["method": "notifications/initialized"], token: token)
        return result
    }

    /// Calls a tool and returns its text and whether it is an error.
    func callTool(_ name: String, _ arguments: [String: Any] = [:], token: String) async throws -> (
        text: String, isError: Bool
    ) {
        let body = try await post(
            ["id": 2, "method": "tools/call", "params": ["name": name, "arguments": arguments]], token: token
        ).body
        let result = body?["result"] as? [String: Any]
        let content = result?["content"] as? [[String: Any]]
        return (content?.first?["text"] as? String ?? "", result?["isError"] as? Bool ?? false)
    }

    deinit {
        let host = host
        Task { await host.stop() }
        try? FileManager.default.removeItem(at: root)
    }
}

struct MCPServerHostTests {
    @Test func rejectsRequestsWithoutAValidToken() async throws {
        let fixture = try await HostFixture()
        let token = await fixture.host.register(scope: CommandScope(taskID: nil, hostID: "host"))
        #expect(try await fixture.post(["id": 1, "method": "ping"], token: nil).status == 401)
        #expect(try await fixture.post(["id": 1, "method": "ping"], token: "wrong").status == 401)
        await fixture.host.revoke(token: token)
        #expect(try await fixture.post(["id": 1, "method": "ping"], token: token).status == 401)
    }

    @Test func initializesAndListsAllTools() async throws {
        let fixture = try await HostFixture()
        let token = await fixture.host.register(scope: CommandScope(taskID: nil, hostID: "host"))
        let initialized = try await fixture.initialize(token: token)
        let serverInfo = (initialized?["result"] as? [String: Any])?["serverInfo"] as? [String: Any]
        #expect(serverInfo?["name"] as? String == "mina")
        let ping = try await fixture.post(["id": 3, "method": "ping"], token: token)
        #expect(ping.status == 200)
        let list = try await fixture.post(["id": 4, "method": "tools/list"], token: token).body
        let tools = ((list?["result"] as? [String: Any])?["tools"] as? [[String: Any]]) ?? []
        #expect(tools.compactMap { $0["name"] as? String } == CommandTable.descriptors.map(\.name))
    }

    @Test func addsATaskToTheContainer() async throws {
        let fixture = try await HostFixture()
        let token = await fixture.host.register(scope: CommandScope(taskID: nil, hostID: "host"))
        _ = try await fixture.initialize(token: token)
        let result = try await fixture.callTool("task_add", ["title": "Reply to Anna"], token: token)
        #expect(!result.isError)
        #expect(result.text.hasPrefix("Added: Reply to Anna"))
        #expect(await fixture.store.current.allTasks.contains { $0.title == "Reply to Anna" })
    }

    @Test func readsTheContextIndexOfTheScopedTask() async throws {
        let fixture = try await HostFixture()
        let task = try await fixture.store.addTask(title: "Fix the login", to: .inbox)
        let scoped = await fixture.host.register(scope: CommandScope(taskID: task.id, hostID: "host"))
        _ = try await fixture.initialize(token: scoped)
        let index = try await fixture.callTool("context_index", token: scoped)
        #expect(!index.isError)
        #expect(index.text.hasPrefix("Task: Fix the login"))

        let unscoped = await fixture.host.register(scope: CommandScope(taskID: nil, hostID: "host"))
        _ = try await fixture.initialize(token: unscoped)
        let all = try await fixture.callTool("context_index", token: unscoped)
        #expect(!all.isError)
        #expect(all.text.hasPrefix("All contexts of Mina:"))

        let refused = try await fixture.callTool("task_list", token: scoped)
        #expect(refused.isError)
        #expect(refused.text.contains("Not allowed"))
    }

    @Test func buildsClaudeCodeMCPConfig() throws {
        let url = try #require(URL(string: "http://127.0.0.1:4242/mcp"))
        let json = MCPServerHost.claudeMCPConfig(url: url, token: "abc")
        #expect(
            json
                == #"{"mcpServers":{"mina":{"headers":{"Authorization":"Bearer abc"},"type":"http","url":"http://127.0.0.1:4242/mcp"}}}"#
        )
    }

    @Test func parsesRequestsInPieces() {
        let head = "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 4\r\n\r\n"
        guard case .incomplete = HTTPWire.parse(Data((head + "ab").utf8)) else {
            Issue.record("expected incomplete")
            return
        }
        guard case .request(let request) = HTTPWire.parse(Data((head + "abcd").utf8)) else {
            Issue.record("expected a request")
            return
        }
        #expect(request.method == "POST")
        #expect(request.path == "/mcp")
        #expect(request.body == Data("abcd".utf8))
    }
}
