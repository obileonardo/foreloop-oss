import Foundation

/// Runs a CLI's own documented usage command and returns what it printed, for a decoder that keeps only the numbers
/// the meters show. No prompt, no turn and no tokens: these commands only report the plan's limits. Nothing the
/// command prints is logged or written anywhere.
enum UsageCommand {
    static let outputLimit = 256 * 1024

    /// The command's standard output, or nil when it fails, runs past `timeout` or prints more than `outputLimit`.
    /// Reading stops at end of file or once the command has exited and its output is drained, so a background
    /// service the CLI starts or talks to, still holding the pipe, can't hold Foreloop up.
    static func run(binary: String, arguments: [String], timeout: TimeInterval,
                    directory: URL = .temporaryDirectory) -> Data? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = arguments
        process.currentDirectoryURL = directory
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = CLIResolver.defaultSearchPaths(environment: environment).joined(separator: ":")
        environment["NO_COLOR"] = "1"
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let descriptor = output.fileHandleForReading.fileDescriptor
        defer { try? output.fileHandleForReading.close() }
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)

        let deadline = Date.now.addingTimeInterval(timeout)
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 16_384)
        var exited = false
        while true {
            let count = read(descriptor, &chunk, chunk.count)
            if count > 0 {
                data.append(contentsOf: chunk[0..<count])
                guard data.count <= outputLimit else { break }
                continue
            }
            // End of file, or nothing waiting from a command that has exited: the reply is complete.
            if count == 0 || exited { break }
            guard count < 0, errno == EAGAIN || errno == EINTR else { break }
            if !process.isRunning {
                // Drain once more: whatever the command wrote before exiting is already in the pipe.
                exited = true
                continue
            }
            if Date.now >= deadline { break }
            var waiting = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            _ = poll(&waiting, 1, 50)
        }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        process.waitUntilExit()
        guard data.count <= outputLimit, process.terminationReason == .exit, process.terminationStatus == 0 else {
            return nil
        }
        return data
    }
}

/// Grok's plan usage from its own `grok usage --json`, documented in its help as "Print the plan's usage limit as
/// JSON" (it asks Grok's background service). Kept: `usedPercent`, `period` (the window, such as `weekly`) and
/// `resetsAt`. The plan name, pay-as-you-go spend and every other field are dropped on arrival.
public enum GrokUsage {
    public static func read(binary: String) async -> UsageSample? {
        await Task.detached(priority: .utility) {
            UsageCommand.run(binary: binary, arguments: ["usage", "--json"], timeout: 20).flatMap { decode($0) }
        }.value
    }

    public static func decode(_ data: Data, now: Date = .now) -> UsageSample? {
        guard data.count <= UsageCommand.outputLimit,
              let reply = try? JSONDecoder().decode(Reply.self, from: data),
              let used = reply.usedPercent, used.isFinite else { return nil }
        return UsageSample(quotaPercent: used, windowMinutes: reply.period.flatMap(UsageWindowName.minutes(word:)),
                           reset: reply.resetsAt.flatMap(UsageWindowName.date(iso:)), sampledAt: now)
            .currentWindows(at: now)
    }

    private struct Reply: Decodable {
        let usedPercent: Double?
        let period: String?
        let resetsAt: String?
    }
}

/// Antigravity's account quota from its own `agy usage --json`, documented in its help as "Show account quota
/// usage". The reply (`command.data.groups`) lists model groups, each with `buckets` carrying `window` (`weekly`,
/// `5h`), `remaining_fraction`, `reset_time` and `disabled`: the same buckets as its status line. With no session
/// there is no model to pick a group by, so the meters show the group nearest its limit, the one that stops work
/// first (`AntigravityStatus.nearestLimitGroup`). Group and bucket names, descriptions and the text reply are dropped
/// on arrival.
public enum AntigravityUsage {
    public static func read(binary: String) async -> UsageSample? {
        await Task.detached(priority: .utility) {
            UsageCommand.run(binary: binary, arguments: ["usage", "--json"], timeout: 20).flatMap { decode($0) }
        }.value
    }

    public static func decode(_ data: Data, now: Date = .now) -> UsageSample? {
        guard data.count <= UsageCommand.outputLimit,
              let reply = try? JSONDecoder().decode(Reply.self, from: data) else { return nil }
        let groups = (reply.command?.data?.groups ?? []).map { group in
            (group.buckets ?? []).compactMap(\.value).compactMap { bucket -> UsageSample.Window? in
                guard bucket.disabled != true else { return nil }
                let minutes = bucket.window.flatMap(UsageWindowName.minutes(word:))
                    ?? bucket.id.flatMap(AntigravityStatus.windowMinutes(bucket:))
                return bucket.status.window(minutes: minutes, now: now)
            }
        }
        let chosen = AntigravityStatus.nearestLimitGroup(groups, now: now)
        guard let first = chosen.first else { return nil }
        return UsageSample(quotaPercent: first.quotaPercent, windowMinutes: first.windowMinutes, reset: first.reset,
                           sampledAt: now, secondary: chosen.count > 1 ? chosen.last : nil).currentWindows(at: now)
    }

    private struct Reply: Decodable {
        let command: Command?

        struct Command: Decodable {
            let data: Payload?
        }

        struct Payload: Decodable {
            let groups: [Group]?
        }

        struct Group: Decodable {
            let buckets: [Lenient<Bucket>]?
        }
    }

    private struct Bucket: Decodable {
        let id: String?
        let window: String?
        let disabled: Bool?
        let status: AntigravityStatus.Bucket

        private enum CodingKeys: String, CodingKey {
            case id, window, disabled
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            id = try fields.decodeIfPresent(String.self, forKey: .id)
            window = try fields.decodeIfPresent(String.self, forKey: .window)
            disabled = try fields.decodeIfPresent(Bool.self, forKey: .disabled)
            status = try AntigravityStatus.Bucket(from: decoder)
        }
    }

    private struct Lenient<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
    }
}
