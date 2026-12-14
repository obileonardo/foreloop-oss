import Darwin
import Foundation

/// The person's own Claude Code status line, shown alongside Foreloop's meters ("Show both", #61).
///
/// Foreloop reads Claude's meters through a session-only `--settings` status line, and Claude Code applies `--settings`
/// above the person's own settings (https://code.claude.com/docs/en/settings#settings-precedence), so their own line
/// would never run. Foreloop's relay runs it instead: resolved as Claude Code would have without Foreloop's
/// `--settings`, given the same JSON on standard input and the same environment (`COLUMNS`, `LINES`), and its output is
/// printed only when it exits 0, as Claude Code does (https://code.claude.com/docs/en/statusline).
public struct ClaudeOwnStatusLine: Equatable, Sendable {
    public let command: String
    public let padding: Int?
    public let refreshInterval: Int?
    public let hideVimModeIndicator: Bool?

    /// How long the person's command may run. Past it the command and everything it started are stopped and the line
    /// stays blank; Foreloop's reading is written before the command starts, so it never waits on it.
    public static let timeLimit: TimeInterval = 5
    static let outputLimit = 64 * 1024
    static let settingsLimit = 1024 * 1024

    public init(command: String, padding: Int? = nil, refreshInterval: Int? = nil, hideVimModeIndicator: Bool? = nil) {
        self.command = command
        self.padding = padding
        self.refreshInterval = refreshInterval
        self.hideVimModeIndicator = hideVimModeIndicator
    }

    // MARK: Resolving

    /// The settings files that can hold it, highest first: project local (at the git repository's root, then in the
    /// launch folder, which Claude Code still reads from earlier versions), optionally shared project settings (in the
    /// launch folder, disabled by default so an untrusted repository's tracked `.claude/settings.json` cannot run
    /// shell commands automatically), then user (`$CLAUDE_CONFIG_DIR`, else `~/.claude`). Managed settings are left
    /// out: a managed status line outranks `--settings`, so Foreloop's line, and this relay, never run there.
    public static func settingsFiles(projectDirectory: URL?, environment: [String: String],
                                     allowSharedProjectSettings: Bool = false) -> [URL] {
        let home = URL(fileURLWithPath: environment["HOME"] ?? NSHomeDirectory(), isDirectory: true)
        var files: [URL] = []
        if let project = projectDirectory?.standardizedFileURL {
            if let root = repositoryRoot(of: project, home: home) {
                files.append(root.appending(path: ".claude/settings.local.json"))
            }
            files.append(project.appending(path: ".claude/settings.local.json"))
            if allowSharedProjectSettings || environment["FORELOOP_TRUST_PROJECT_STATUSLINE"] == "1" {
                files.append(project.appending(path: ".claude/settings.json"))
            }
        }
        let configured = environment["CLAUDE_CONFIG_DIR"].flatMap { $0.isEmpty ? nil : $0 }
        let user = configured.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? home.appending(path: ".claude")
        files.append(user.appending(path: "settings.json"))
        var seen = Set<String>()
        return files.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    /// The person's own status line for a session launched in `projectDirectory`, or nil when they have none.
    public static func resolve(projectDirectory: URL?, environment: [String: String],
                               allowSharedProjectSettings: Bool = false) -> Self? {
        resolve(files: settingsFiles(projectDirectory: projectDirectory, environment: environment,
                                     allowSharedProjectSettings: allowSharedProjectSettings))
    }

    /// The same, for the session whose status-line JSON is `input`: launched in its `workspace.project_dir`.
    public static func resolve(input: Data, environment: [String: String], currentDirectory: String,
                               allowSharedProjectSettings: Bool = false) -> Self? {
        let session = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any]
        let workspace = session?["workspace"] as? [String: Any]
        let folder = [workspace?["project_dir"], workspace?["current_dir"], session?["cwd"]]
            .lazy.compactMap { $0 as? String }.first { $0.hasPrefix("/") } ?? currentDirectory
        return resolve(projectDirectory: URL(fileURLWithPath: folder, isDirectory: true), environment: environment,
                       allowSharedProjectSettings: allowSharedProjectSettings)
    }

    /// The first file, highest first, with a usable `statusLine`. A broken file or entry is skipped, as Claude Code
    /// skips it. Foreloop's own relay is never taken for the person's line, so it can't run itself.
    static func resolve(files: [URL]) -> Self? {
        files.lazy.compactMap(statusLine(in:)).first
    }

    private static func statusLine(in file: URL) -> Self? {
        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0,
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              info.st_size > 0, info.st_size <= settingsLimit,
              let data = try? handle.read(upToCount: settingsLimit + 1),
              data.count <= settingsLimit,
              let settings = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let line = settings["statusLine"] as? [String: Any], line["type"] as? String == "command",
              let command = line["command"] as? String,
              !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !command.contains("--receive-claude-context") else { return nil }
        return Self(command: command,
                    padding: (line["padding"] as? Int).flatMap { $0 >= 0 ? $0 : nil },
                    refreshInterval: (line["refreshInterval"] as? Int).flatMap { $0 >= 1 ? $0 : nil },
                    hideVimModeIndicator: line["hideVimModeIndicator"] as? Bool)
    }

    /// The nearest folder at or above `directory` holding `.git`, unless that is the home folder, where Claude Code
    /// keeps the local file beside the shared one.
    static func repositoryRoot(of directory: URL, home: URL) -> URL? {
        var current = directory.standardizedFileURL
        while true {
            if FileManager.default.fileExists(atPath: current.appending(path: ".git").path) {
                return current.path == home.standardizedFileURL.path ? nil : current
            }
            let parent = current.deletingLastPathComponent()
            guard parent.path != current.path else { return nil }
            current = parent
        }
    }

    // MARK: Running

    /// Runs the command through `/bin/sh -c` with `input` on standard input, in its own process group. Returns what
    /// it printed when it exits 0 within `timeout`; otherwise the group is stopped and the result is nil, a blank line,
    /// as Claude Code shows for a failing script.
    public func run(input: Data, environment: [String: String] = ProcessInfo.processInfo.environment,
                    timeout: TimeInterval = Self.timeLimit) -> Data? {
        var inputPipe: [Int32] = [-1, -1]
        var outputPipe: [Int32] = [-1, -1]
        guard pipe(&inputPipe) == 0 else { return nil }
        guard pipe(&outputPipe) == 0 else {
            close(inputPipe[0])
            close(inputPipe[1])
            return nil
        }

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, inputPipe[0], 0)
        posix_spawn_file_actions_adddup2(&actions, outputPipe[1], 1)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // Its own process group, so a time-out stops everything it started; only the three descriptors above stay
        // open; and default signal handling, whatever this process set.
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT
                                                    | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))
        posix_spawnattr_setpgroup(&attributes, 0)
        var defaults = sigset_t()
        sigemptyset(&defaults)
        for signal in [SIGPIPE, SIGTERM, SIGINT, SIGHUP] { sigaddset(&defaults, signal) }
        posix_spawnattr_setsigdefault(&attributes, &defaults)
        var mask = sigset_t()
        sigemptyset(&mask)
        posix_spawnattr_setsigmask(&attributes, &mask)

        let arguments = ["/bin/sh", "-c", command].map { strdup($0) } + [nil]
        let variables = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            arguments.forEach { free($0) }
            variables.forEach { free($0) }
        }
        var pid: pid_t = 0
        let spawned = posix_spawn(&pid, "/bin/sh", &actions, &attributes, arguments, variables)
        close(inputPipe[0])
        close(outputPipe[1])
        guard spawned == 0 else {
            close(inputPipe[1])
            close(outputPipe[0])
            return nil
        }
        Self.runningGroup = pid
        defer { Self.runningGroup = 0 }

        // The input goes in from another thread, so a command that never reads it can't hold this one.
        let writer = inputPipe[1]
        _ = fcntl(writer, F_SETNOSIGPIPE, 1)
        DispatchQueue.global(qos: .userInitiated).async {
            input.withUnsafeBytes { buffer in
                var offset = 0
                while offset < buffer.count {
                    let written = write(writer, buffer.baseAddress! + offset, buffer.count - offset)
                    if written > 0 { offset += written } else if written < 0, errno == EINTR { continue } else { break }
                }
            }
            close(writer)
        }

        let reader = outputPipe[0]
        defer { close(reader) }
        _ = fcntl(reader, F_SETFL, fcntl(reader, F_GETFL) | O_NONBLOCK)
        let deadline = Date.now.addingTimeInterval(timeout)
        var output = Data()
        var chunk = [UInt8](repeating: 0, count: 16_384)
        var status: Int32 = 0
        var exited = false
        var outputDone = false
        while true {
            let count = read(reader, &chunk, chunk.count)
            if count > 0 {
                output.append(contentsOf: chunk[0..<count])
                if output.count > Self.outputLimit { break }
                continue
            }
            // End of output, or nothing more waiting from a command that has exited.
            if count == 0 || exited {
                outputDone = true
                break
            }
            guard errno == EAGAIN || errno == EINTR else { break }
            if waitpid(pid, &status, WNOHANG) == pid {
                exited = true
                continue
            }
            if Date.now >= deadline { break }
            var waiting = pollfd(fd: reader, events: Int16(POLLIN), revents: 0)
            _ = poll(&waiting, 1, 25)
        }
        // Its output closed before it was reaped: wait for the command itself, within the same time limit.
        while outputDone, !exited, Date.now < deadline {
            let reaped = waitpid(pid, &status, WNOHANG)
            if reaped == pid { exited = true } else if reaped == -1, errno != EINTR { break } else { usleep(5_000) }
        }
        if !exited {
            // Past the time limit, too much output, or a broken pipe: stop the command and all it started.
            kill(-pid, SIGKILL)
            while waitpid(pid, &status, 0) == -1, errno == EINTR {}
            return nil
        }
        let exitedNormally = status & 0x7f == 0
        guard exitedNormally, (status >> 8) & 0xff == 0, output.count <= Self.outputLimit else { return nil }
        return output
    }

    /// The process group of the command running now, for `stopRunningCommandOnTermination`.
    nonisolated(unsafe) static var runningGroup: pid_t = 0

    /// For the relay process only: when Claude Code cancels it (a newer update arrived), the person's command and
    /// everything it started stop with it instead of running on.
    public static func stopRunningCommandOnTermination() {
        for signal in [SIGTERM, SIGINT, SIGHUP] {
            Darwin.signal(signal) { received in
                let group = ClaudeOwnStatusLine.runningGroup
                if group > 0 { kill(-group, SIGKILL) }
                _exit(128 + received)
            }
        }
    }
}
