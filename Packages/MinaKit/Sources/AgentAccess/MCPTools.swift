import Foundation
import MCP
import MinaCore

/// Puts the command table behind an MCP server of the official SDK (`specs/architecture.md` §6).
public enum MCPTools {
    /// The tools of the command table, as MCP sees them.
    public static var tools: [Tool] {
        CommandTable.descriptors.map {
            Tool(name: $0.name, description: $0.description, inputSchema: Value($0.inputSchema))
        }
    }

    /// An MCP server whose tools run on `table` with the rights of `scope`. Start it with a transport.
    /// A session linked with `session_link` or `task_start` works on that task from then on.
    public static func makeServer(table: CommandTable, scope: CommandScope) async -> Server {
        let server = Server(
            name: "mina", version: MinaVersion.current, title: "Mina",
            capabilities: Server.Capabilities(tools: Server.Capabilities.Tools(listChanged: false)))
        let current = ScopeBox(scope)
        await server.withMethodHandler(ListTools.self) { _ in ListTools.Result(tools: tools) }
        await server.withMethodHandler(CallTool.self) { parameters in
            let arguments = parameters.arguments ?? [:]
            let scope = await current.scope
            guard CommandTable.linkingCommands.contains(parameters.name) else {
                return await call(table: table, name: parameters.name, arguments: arguments, scope: scope)
            }
            do {
                let linked = try await table.callLinking(
                    parameters.name, arguments: arguments.mapValues(JSONValue.init), scope: scope)
                await current.work(on: linked.task)
                return CallTool.Result(content: [.text(text: linked.text, annotations: nil, _meta: nil)])
            } catch {
                return failure(error)
            }
        }
        return server
    }

    /// Runs one tool; failures become a tool result with `isError`, so the agent sees the reason.
    static func call(table: CommandTable, name: String, arguments: [String: Value], scope: CommandScope) async
        -> CallTool.Result
    {
        do {
            let text = try await table.call(name, arguments: arguments.mapValues(JSONValue.init), scope: scope)
            return CallTool.Result(content: [.text(text: text, annotations: nil, _meta: nil)])
        } catch {
            return failure(error)
        }
    }

    static func failure(_ error: any Error) -> CallTool.Result {
        let message = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
        return CallTool.Result(content: [.text(text: message, annotations: nil, _meta: nil)], isError: true)
    }
}

/// The scope of one server's session; linking moves it to a task.
private actor ScopeBox {
    private(set) var scope: CommandScope

    init(_ scope: CommandScope) { self.scope = scope }

    func work(on task: ItemID) { scope.taskID = task }
}

extension Value {
    init(_ json: JSONValue) {
        switch json {
        case .string(let value): self = .string(value)
        case .number(let value):
            self = value == value.rounded() && abs(value) < 1e15 ? .int(Int(value)) : .double(value)
        case .bool(let value): self = .bool(value)
        case .array(let values): self = .array(values.map(Value.init))
        case .object(let values): self = .object(values.mapValues(Value.init))
        case .null: self = .null
        }
    }
}

extension JSONValue {
    init(_ value: Value) {
        switch value {
        case .string(let text): self = .string(text)
        case .int(let number): self = .number(Double(number))
        case .double(let number): self = .number(number)
        case .bool(let flag): self = .bool(flag)
        case .array(let values): self = .array(values.map(JSONValue.init))
        case .object(let values): self = .object(values.mapValues(JSONValue.init))
        case .data(_, let data): self = .string(data.base64EncodedString())
        case .null: self = .null
        }
    }
}
