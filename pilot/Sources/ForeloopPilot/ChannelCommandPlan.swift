import Darwin
import ForeloopCore
import Foundation

struct ChannelCommandPlan: Sendable {
    let id = UUID()
    let command: ChannelCommand
    let channel: ChannelStore.Channel
    let project: RegisteredProject
    let directory: String
    let binary: String?
    private let worktree: ChannelStore.Worktree?
    private let device: dev_t
    private let inode: ino_t

    init(command: ChannelCommand, channel: ChannelStore.Channel, project: RegisteredProject,
         store: ChannelStore, binary: String?) throws {
        self.command = command
        self.channel = channel
        self.project = project
        self.binary = binary
        guard project.path == channel.projectPath else { throw ChannelCommand.InputError.stale }
        worktree = try command.agent.flatMap { agent in try store.worktrees(in: channel).first { $0.agentID == agent.id } }
        if command.kind == .shell, command.agent != nil, worktree == nil { throw ChannelCommand.InputError.shellPermission }
        if command.kind != .shell, binary == nil { throw ChannelCommand.InputError.invalidTarget }
        directory = worktree?.path ?? project.path
        var info = stat()
        guard lstat(directory, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR else { throw ChannelCommand.InputError.stale }
        device = info.st_dev
        inode = info.st_ino
        try validate(in: store)
    }

    func validate(in store: ChannelStore) throws {
        guard try store.channels(for: project).contains(channel) else { throw ChannelCommand.InputError.stale }
        if let agent = command.agent {
            guard try store.members(in: channel).contains(agent.id),
                  try store.worktrees(in: channel).first(where: { $0.agentID == agent.id }) == worktree else {
                throw ChannelCommand.InputError.stale
            }
        }
        if let worktree, ManagedChannelRun.validCheckout(worktree, project: project) == nil { throw ChannelCommand.InputError.stale }
        var info = stat()
        guard !SafetyGuards.isExcludedPath(directory), lstat(directory, &info) == 0, info.st_dev == device,
              info.st_ino == inode, (info.st_mode & S_IFMT) == S_IFDIR else { throw ChannelCommand.InputError.stale }
    }

    var modelArguments: [String] {
        guard command.kind != .shell, let agent = command.agent,
              let provider = ChannelProvider(rawValue: agent.platformID) else { return [] }
        return provider.modelArguments(agent.model)
    }

    var draftText: String {
        guard command.kind != .shell, let agent = command.agent else { return command.text }
        var sections: [String] = []
        if !agent.role.isEmpty { sections.append("Role · " + agent.role) }
        if !agent.instructions.isEmpty { sections.append(agent.instructions) }
        return (sections + [command.text]).joined(separator: "\n\n")
    }

    var reviewText: String {
        let target = command.agent.map { "@\(ChannelStore.handle($0))" } ?? "You"
        let detail: String
        switch command.kind {
        case .shell:
            detail = "Run this exact Bash command as you. Foreloop attaches its output to the Channel. The limit is 30 seconds and 32 KB."
        case .computer:
            detail = "Open a Claude Code session with this draft. You insert and submit it there. Claude requests permission for computer access."
        case .prompt:
            detail = "Open an interactive \(command.agent?.platformID ?? "") session with this draft. You insert and submit it there."
        }
        var context = [channel.name + " · " + target, directory]
        if command.kind != .shell, let agent = command.agent, !agent.model.isEmpty {
            context.append(modelArguments.isEmpty ? "Select \(agent.model) in the client before submitting." : "Model · \(agent.model)")
        }
        if command.kind != .shell, let percent = command.agent?.budgetPercent {
            context.append("This profile’s budget is \(percent)%. Its share of the provider allowance is unavailable. Submit the draft in the client to spend a turn.")
        }
        return context.joined(separator: "\n") + "\n\n" + detail + "\n\n" + draftText
    }

    struct ShellResult: Sendable {
        let status: String
        let output: String
        let succeeded: Bool
    }

    func runShell(child: ManagedChannelChild, seconds: TimeInterval = 30) throws -> ShellResult {
        guard command.kind == .shell else { throw ChannelCommand.InputError.invalidTarget }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        // Keep the group leader alive while Foreloop drains output, including when the command starts a background job.
        let supervisor = #"""
        IFS= read -r start || exit 125
        /bin/bash --noprofile --norc -c "$1" </dev/null 2>&1
        printf '%s\n' "$?" >&2
        IFS= read -r finish
        kill -KILL -- -$$
        """#
        process.arguments = ["--noprofile", "--norc", "-c", supervisor, "foreloop", command.text]
        process.environment = ["PATH": CLIResolver.launchPath(for: "/bin/bash"), "LANG": "en_US.UTF-8",
                               "HOME": FileManager.default.homeDirectoryForCurrentUser.path]
        process.currentDirectoryURL = URL(fileURLWithPath: directory, isDirectory: true)
        let control = Pipe(), output = Pipe(), status = Pipe()
        process.standardInput = control
        process.standardOutput = output
        process.standardError = status
        let fd = output.fileHandleForReading.fileDescriptor
        let statusFD = status.fileHandleForReading.fileDescriptor
        guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0, fcntl(statusFD, F_SETFL, O_NONBLOCK) == 0,
              fcntl(control.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else { throw CocoaError(.fileReadUnknown) }
        try child.start(process, requireProcessGroup: true)
        defer {
            child.stop()
            process.waitUntilExit()
            child.didExit()
        }
        try? output.fileHandleForWriting.close()
        try? status.fileHandleForWriting.close()
        try? control.fileHandleForReading.close()
        try control.fileHandleForWriting.write(contentsOf: Data([10]))
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        let limit = 32_768
        var bytes = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        var statusBytes = Data()
        var statusBuffer = [UInt8](repeating: 0, count: 16)
        while true {
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count > 0 {
                bytes.append(contentsOf: buffer.prefix(count))
                if bytes.count > limit {
                    return ShellResult(status: "Stopped at output limit", output: "", succeeded: false)
                }
            } else if count < 0, errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR {
                throw CocoaError(.fileReadUnknown)
            }
            if child.isStopped || ProcessInfo.processInfo.systemUptime >= deadline {
                return ShellResult(status: "Interrupted or timed out", output: "", succeeded: false)
            }
            if !statusBytes.contains(10) {
                let received = Darwin.read(statusFD, &statusBuffer, statusBuffer.count)
                if received > 0 { statusBytes.append(contentsOf: statusBuffer.prefix(received)); continue }
                if received == 0 && !process.isRunning { throw CocoaError(.executableLoad) }
            }
            if count <= 0 {
                if let end = statusBytes.firstIndex(of: 10), let code = Int(String(decoding: statusBytes[..<end], as: UTF8.self)) {
                    return ShellResult(status: "Exit \(code)", output: String(decoding: bytes, as: UTF8.self), succeeded: code == 0)
                }
                Thread.sleep(forTimeInterval: 0.015)
            }
        }
    }
}
