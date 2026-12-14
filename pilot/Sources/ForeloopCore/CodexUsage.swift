import Darwin
import Foundation

public struct UsageSample: Codable, Equatable, Sendable {
    public struct Window: Codable, Equatable, Sendable {
        public let quotaPercent: Double
        public let windowMinutes: Int?
        public let reset: Date?

        public init(quotaPercent: Double, windowMinutes: Int?, reset: Date?) {
            self.quotaPercent = quotaPercent
            self.windowMinutes = windowMinutes
            self.reset = reset
        }
    }

    public let quotaPercent: Double
    public let windowMinutes: Int?
    public let reset: Date?
    public let sampledAt: Date
    public let secondary: Window?

    public init(quotaPercent: Double, windowMinutes: Int?, reset: Date?, sampledAt: Date, secondary: Window? = nil) {
        self.quotaPercent = quotaPercent
        self.windowMinutes = windowMinutes
        self.reset = reset
        self.sampledAt = sampledAt
        self.secondary = secondary
    }

    public func isStale(at date: Date) -> Bool {
        date.timeIntervalSince(sampledAt) > 5 * 60
    }

    /// The windows still in force at `date`, shortest first: a window past its reset or with no real percentage is
    /// dropped, one reported past its limit reads as 100%, and the rest are ordered by length (`UsageWindowName`),
    /// whatever order the platform listed them in.
    public func currentWindows(at date: Date) -> UsageSample? {
        let windows = Self.sortedByLength(windows.compactMap { window in
            guard window.quotaPercent.isFinite, window.quotaPercent >= 0, window.reset.map({ $0 > date }) ?? true else {
                return nil
            }
            return Window(quotaPercent: min(100, window.quotaPercent), windowMinutes: window.windowMinutes,
                          reset: window.reset)
        }, sampledAt: sampledAt)
        guard let first = windows.first else { return nil }
        return UsageSample(quotaPercent: first.quotaPercent, windowMinutes: first.windowMinutes, reset: first.reset,
                           sampledAt: sampledAt, secondary: windows.dropFirst().first)
    }

    public func headroom(at date: Date) -> Double? {
        guard !isStale(at: date), let current = currentWindows(at: date) else { return nil }
        return 100 - max(current.quotaPercent, current.secondary?.quotaPercent ?? 0)
    }
}

public enum CodexUsage {
    // https://learn.chatgpt.com/docs/app-server#6-rate-limits-chatgpt
    // "windowDurationMins is the quota window length"; `primary` and `secondary` can each be null, so a plan with
    // only a weekly window reports it in either slot. The reading keeps each window's length and the meters name it
    // by that, never by its slot. No turn, thread or login RPCs, and no prompt: the read spends no tokens.
    public static func read(binary: String) async -> UsageSample? {
        await Task.detached(priority: .utility) { readQuota(binary: binary) }.value
    }

    private static func readQuota(binary: String) -> UsageSample? {
        let appServer = Process()
        let requests = Pipe()
        let replies = Pipe()
        appServer.executableURL = URL(fileURLWithPath: binary)
        appServer.arguments = ["app-server", "--listen", "stdio://"]
        appServer.currentDirectoryURL = URL.temporaryDirectory
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = CLIResolver.defaultSearchPaths(environment: environment).joined(separator: ":")
        appServer.environment = environment
        appServer.standardInput = requests
        appServer.standardOutput = replies
        appServer.standardError = FileHandle.nullDevice
        guard fcntl(requests.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else { return nil }

        do {
            try appServer.run()
        } catch {
            return nil
        }

        let timeout = DispatchWorkItem {
            if appServer.isRunning { kill(appServer.processIdentifier, SIGKILL) }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 8, execute: timeout)
        let input = requests.fileHandleForWriting
        let output = replies.fileHandleForReading
        defer {
            try? input.close()
            try? output.close()
            if appServer.isRunning { appServer.terminate() }
            appServer.waitUntilExit()
            timeout.cancel()
        }

        do {
            var pending = Data()
            let handshake = #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"foreloop","version":"0.1.0"}}}"#
            try input.write(contentsOf: Data((handshake + "\n").utf8))
            guard readReply(1, from: output, pending: &pending)?.result != nil else { return nil }
            let initialized = #"{"method":"initialized"}"#
            let rateLimits = #"{"id":2,"method":"account/rateLimits/read"}"#
            try input.write(contentsOf: Data((initialized + "\n" + rateLimits + "\n").utf8))
            guard let rateLimits = readReply(2, from: output, pending: &pending)?.result?.rateLimits else { return nil }
            let windows = [rateLimits.primary?.reading, rateLimits.secondary?.reading].compactMap { $0 }
            guard let first = windows.first else { return nil }
            return UsageSample(quotaPercent: first.quotaPercent, windowMinutes: first.windowMinutes,
                               reset: first.reset, sampledAt: .now, secondary: windows.dropFirst().first)
        } catch {
            return nil
        }
    }

    private static func readReply(_ id: Int, from output: FileHandle, pending: inout Data) -> Reply? {
        while pending.count <= 256_000 {
            if let newline = pending.firstIndex(of: 10) {
                defer { pending.removeSubrange(...newline) }
                if let reply = try? JSONDecoder().decode(Reply.self, from: pending.prefix(upTo: newline)),
                   reply.id == id {
                    return reply
                }
            } else {
                let chunk = output.availableData
                guard !chunk.isEmpty else { return nil }
                pending.append(chunk)
            }
        }
        return nil
    }

    private struct Reply: Decodable {
        var id: Int?
        var result: Result?

        struct Result: Decodable {
            var rateLimits: RateLimits?

            struct RateLimits: Decodable {
                var primary: Window?
                var secondary: Window?

                struct Window: Decodable {
                    var usedPercent: Double?
                    var windowDurationMins: Int?
                    var resetsAt: Double?

                    var reading: UsageSample.Window? {
                        guard let usedPercent, (0...100).contains(usedPercent) else { return nil }
                        let minutes = windowDurationMins.flatMap { $0 > 0 ? $0 : nil }
                        return UsageSample.Window(quotaPercent: usedPercent, windowMinutes: minutes,
                                                  reset: resetsAt.map(Date.init(timeIntervalSince1970:)))
                    }
                }
            }
        }
    }
}
