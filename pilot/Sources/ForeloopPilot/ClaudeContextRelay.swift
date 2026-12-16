import Darwin
import ForeloopCore
import Foundation

/// A session's private folder in the temporary directory, where its status-line command leaves the latest sample for
/// the app to read. Claude's and Antigravity's sessions each get one (`source` names whose it is).
struct ClaudeContextRelay {
    let id: UUID
    var source = "Claude"

    private var folder: URL {
        URL.temporaryDirectory
            .appendingPathComponent("Foreloop-\(source)-context-\(id.uuidString)", isDirectory: true)
    }

    var sampleURL: URL { folder.appendingPathComponent("context.json") }

    func prepare() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
    }

    func remove() {
        _ = takeTurns()
        _ = sampleURL.withUnsafeFileSystemRepresentation { path in path.map { unlink($0) } }
        _ = folder.withUnsafeFileSystemRepresentation { path in path.map { rmdir($0) } }
    }

    func takeTurns() -> Int {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return 0 }
        let markers = files.filter {
            let name = $0.lastPathComponent
            return name.hasPrefix("turn-") && UUID(uuidString: String(name.dropFirst(5))) != nil
        }
        return markers.reduce(into: 0) { count, marker in
            let removed = marker.withUnsafeFileSystemRepresentation { path in path.map { unlink($0) } }
            if removed == 0 { count += 1 }
        }
    }

    /// `--receive-claude-context <session>`: the status-line command Foreloop gives Claude Code. It records the meters
    /// first, then shows the person's own status line, if they have one, by running it with the same input
    /// (`ClaudeOwnStatusLine`), so a slow or failing line of theirs never holds up or breaks the reading.
    static func receive(arguments: [String]) -> Int32 {
        guard arguments.count == 3, let id = UUID(uuidString: arguments[2]),
              let input = try? ClaudeContext.readInput(from: .standardInput) else { return EXIT_FAILURE }
        let recorded = (try? ClaudeContext.record(input, to: Self(id: id).sampleURL)) != nil
        let environment = ProcessInfo.processInfo.environment
        guard let own = ClaudeOwnStatusLine.resolve(input: input, environment: environment,
                                                    currentDirectory: FileManager.default.currentDirectoryPath) else {
            return recorded ? EXIT_SUCCESS : EXIT_FAILURE
        }
        ClaudeOwnStatusLine.stopRunningCommandOnTermination()
        guard let output = own.run(input: input, environment: environment) else { return EXIT_FAILURE }
        FileHandle.standardOutput.write(output)
        return EXIT_SUCCESS
    }

    /// `--receive-antigravity-status <session|-> [attention]`: the command `agy` runs with its status-line JSON on
    /// standard input. `-` keeps no meter sample; an attention relay also gets the agent's state (D-046).
    static func receiveAntigravity(arguments: [String]) -> Int32 {
        guard (3...4).contains(arguments.count) else { return EXIT_FAILURE }
        let meter = UUID(uuidString: arguments[2])
        let attention = arguments.count == 4 ? UUID(uuidString: arguments[3]).map { AttentionRelay(id: $0) } : nil
        guard meter != nil || arguments[2] == "-", arguments.count == 3 || attention != nil,
              let data = try? AntigravityStatus.read(.standardInput) else { return EXIT_FAILURE }
        if let attention, let signal = AttentionSignals.antigravity(data) { try? attention.record(signal) }
        if let attention, let report = ConversationReport.antigravity(data) { try? attention.recordConversation(report) }
        guard let meter else { return EXIT_SUCCESS }
        do {
            try AntigravityStatus.receive(data, to: Self(id: meter, source: "Antigravity").sampleURL)
            return EXIT_SUCCESS
        } catch {
            return EXIT_FAILURE
        }
    }

    /// `--receive-attention <claude|claude-prompt|grok> [relay]`: an agent's hook, with its event on standard input.
    /// The relay comes from the argument or `FORELOOP_ATTENTION`; outside a Foreloop terminal there is none and nothing
    /// is written. `claude-prompt` is Claude's prompt hook: its input, which holds the prompt, is read through and
    /// dropped unparsed. It always exits 0, so a hook never fails or blocks the agent.
    static func receiveAttention(arguments: [String]) -> Int32 {
        guard (3...4).contains(arguments.count),
              let relay = AttentionRelay.current(argument: arguments.count == 4 ? arguments[3] : nil,
                                                 environment: ProcessInfo.processInfo.environment) else {
            if arguments.count >= 3, arguments[2] == "claude-prompt" { AttentionRelay.drain(.standardInput) }
            return EXIT_SUCCESS
        }
        if arguments[2] == "claude-prompt" {
            AttentionRelay.drain(.standardInput)
            try? relay.record(.prompted)
            return EXIT_SUCCESS
        }
        guard let data = try? AttentionRelay.readInput(.standardInput) else { return EXIT_SUCCESS }
        if ["worker", "worker-agy", "worker-gemini", "worker-vibe", "claude", "grok"].contains(arguments[2]) {
            for event in WorkerEvent.decode(data, source: arguments[2]) {
                try? relay.recordWorker(event)
            }
        }
        let signal: AttentionSignal? = switch arguments[2] {
        case "claude": AttentionSignals.claude(data)
        case "grok": AttentionSignals.grok(data)
        default: nil
        }
        if let signal { try? relay.record(signal) }
        // Grok sets GROK_AGENT=1 for the commands it runs. A Grok started by one of them is not the pane's own.
        let report: ConversationReport? = switch arguments[2] {
        case "claude": ConversationReport.claude(data)
        case "grok" where ProcessInfo.processInfo.environment["GROK_AGENT"] != "1": ConversationReport.grok(data)
        default: nil
        }
        if let report { try? relay.recordConversation(report) }
        return EXIT_SUCCESS
    }

    static func receiveTurn(arguments: [String]) -> Int32 {
        guard arguments.count == 3, let id = UUID(uuidString: arguments[2]) else { return EXIT_FAILURE }
        do {
            try ClaudeContext.receiveTurn(from: .standardInput, in: Self(id: id).folder)
            return EXIT_SUCCESS
        } catch { return EXIT_FAILURE }
    }
}
