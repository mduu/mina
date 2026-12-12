import Foundation

/// `mina hook --log <file>`: Claude Code runs it for every hook event of a session Mina started
/// (specs/architecture.md §5.2). It appends one JSON line `{"date": …, "event": {…}}` and never blocks Claude Code:
/// whatever happens, it exits 0 so the session goes on.
enum HookCommand {
    static func run(_ arguments: [String], input: FileHandle = .standardInput) -> Int32 {
        guard let index = arguments.firstIndex(of: "--log"), arguments.indices.contains(index + 1) else { return 0 }
        let log = URL(filePath: (arguments[index + 1] as NSString).expandingTildeInPath)
        let data = input.readDataToEndOfFile()
        guard let event = try? JSONSerialization.jsonObject(with: data) else { return 0 }
        var line: [String: Any] = ["date": Date().timeIntervalSince1970, "event": event]
        // Set by Claude Code while the session has an active Remote Control connection (an id, not a URL).
        if let remote = ProcessInfo.processInfo.environment["CLAUDE_CODE_BRIDGE_SESSION_ID"], !remote.isEmpty {
            line["remote"] = remote
        }
        guard var encoded = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]) else { return 0 }
        encoded.append(0x0A)
        try? FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: log) {
            handle.seekToEndOfFile()
            handle.write(encoded)
            try? handle.close()
        } else {
            try? encoded.write(to: log)
        }
        return 0
    }
}
