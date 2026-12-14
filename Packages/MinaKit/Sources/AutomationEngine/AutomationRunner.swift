import Foundation
import MinaCore
import OSLog
import Platform

/// What a headless run reported so far, read from Claude Code's `--output-format stream-json` (one JSON per line).
public struct RunProgress: Equatable, Sendable {
    public var session: String?
    public var result: String?
    public var isError = false
    public var limited = false
    public var limitMessage: String?

    public init() {}

    /// Applies one line of stream-json output.
    public mutating func apply(_ line: String) {
        guard let data = line.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return }
        if let id = object["session_id"] as? String { session = id }
        switch object["type"] as? String {
        case "result":
            result = object["result"] as? String ?? result
            isError = object["is_error"] as? Bool ?? false
        case "rate_limit_event":
            let info = object["rate_limit_info"] as? [String: Any]
            let status = info?["status"] as? String ?? object["status"] as? String
            if let status, status != "allowed", status != "allowed_warning" {
                limited = true
                limitMessage = "Claude usage limit reached (\(status))."
            }
        default:
            break
        }
    }

    /// The run's final state.
    public var state: SessionState {
        if limited { return .limited }
        return isError || result == nil ? .failed : .done
    }
}

/// Runs automations headless (`claude -p`, `specs/session_host.md` §3) and stops them on request or at the time limit.
public actor AutomationRunner {
    private var processes: [ItemID: Process] = [:]
    private let logger = Logger(subsystem: "com.marcduerst.mina", category: "automations")

    public init() {}

    public struct Request: Sendable {
        public var automation: ItemID
        public var claude: String
        public var arguments: [String]
        public var directory: URL
        public var limitMinutes: Int

        public init(automation: ItemID, claude: String, arguments: [String], directory: URL, limitMinutes: Int) {
            self.automation = automation
            self.claude = claude
            self.arguments = arguments
            self.directory = directory
            self.limitMinutes = limitMinutes
        }
    }

    public func isRunning(_ automation: ItemID) -> Bool { processes[automation]?.isRunning == true }

    /// Runs and returns the progress at the end. Never throws: a failure to start is a failed run with the reason.
    public func run(_ request: Request, onStart: @Sendable (Int32) async -> Void = { _ in }) async -> RunProgress {
        let process = Process()
        process.executableURL = URL(filePath: request.claude)
        process.arguments = ["-p", "--output-format", "stream-json", "--verbose"] + request.arguments
        process.currentDirectoryURL = request.directory
        // The user's tool folders on PATH (launchd starts the helper with a minimal one) and no variables of a Claude
        // Code session Mina itself may run in.
        process.environment = ExecutableLocator.environment
        let output = Pipe()
        process.standardOutput = output
        // Read all along (a full pipe would block the agent); its end says why a run failed without a result.
        let errors = Pipe()
        process.standardError = errors
        let errorTail = Task.detached { Self.tail(of: errors.fileHandleForReading) }
        process.standardInput = FileHandle.nullDevice
        var progress = RunProgress()
        do {
            try process.run()
        } catch {
            progress.result = "The run could not start: \(error)"
            progress.isError = true
            return progress
        }
        processes[request.automation] = process
        await onStart(process.processIdentifier)
        let limit = Task {
            try? await Task.sleep(for: .seconds(max(1, request.limitMinutes) * 60))
            if process.isRunning { process.terminate() }
        }
        let handle = output.fileHandleForReading
        progress = await Task.detached { Self.progress(of: handle) }.value
        process.waitUntilExit()
        limit.cancel()
        processes[request.automation] = nil
        let tail = await errorTail.value
        if process.terminationReason == .uncaughtSignal, progress.result == nil {
            progress.result = "Stopped (time limit of \(request.limitMinutes) minutes, or stopped by hand)."
            progress.isError = true
        } else if progress.result == nil {
            progress.result = Self.failure(status: process.terminationStatus, errors: tail)
            progress.isError = true
        }
        logger.info("Automation run ended with state \(progress.state.rawValue, privacy: .public)")
        return progress
    }

    /// The stream-json lines of a stream, read to its end.
    private static func progress(of handle: FileHandle) -> RunProgress {
        var progress = RunProgress()
        var buffer = Data()
        while true {
            let chunk = handle.availableData
            if chunk.isEmpty { break }
            buffer.append(chunk)
            while let newline = buffer.firstIndex(of: 0x0A) {
                progress.apply(String(decoding: buffer[..<newline], as: UTF8.self))
                buffer.removeSubrange(...newline)
            }
        }
        if !buffer.isEmpty { progress.apply(String(decoding: buffer, as: UTF8.self)) }
        return progress
    }

    /// Why a run ended without a result: Claude Code's exit status and the end of what it wrote to stderr.
    static func failure(status: Int32, errors: String) -> String {
        let text = errors.trimmingCharacters(in: .whitespacesAndNewlines)
        let head = "Claude Code ended with exit status \(status) and no result."
        return text.isEmpty ? head : head + "\n\n```\n" + text + "\n```"
    }

    /// The last 4 KB of a stream, read to its end.
    private static func tail(of handle: FileHandle, limit: Int = 4096) -> String {
        var buffer = Data()
        while true {
            let chunk = handle.availableData
            if chunk.isEmpty { break }
            buffer.append(chunk)
            if buffer.count > limit * 2 { buffer = buffer.suffix(limit) }
        }
        return String(decoding: buffer.suffix(limit), as: UTF8.self)
    }

    public func stop(_ automation: ItemID) {
        processes[automation]?.terminate()
    }

    /// Stops every run (the helper is being stopped).
    public func stopAll() {
        for process in processes.values { process.terminate() }
    }
}
