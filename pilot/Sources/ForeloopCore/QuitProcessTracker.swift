import Darwin
import Foundation

/// How a pane's program ended. Its last screen stays open until a key closes it.
public enum PaneOutcome: Equatable, Sendable {
    case finished, failed

    /// `status` is nil when the program was killed before it could report one. Control-C is the person's own stop.
    /// An SSH session passes on the last remote command's status, so only SSH's own error, 255, is a failure.
    package init(status: Int32?, ssh: Bool = false) {
        let failed = ssh ? status == nil || status == 255 : status != 0 && status != 130
        self = failed ? .failed : .finished
    }

    package var word: String { self == .finished ? "Finished" : "Failed" }
}

/// The pinned terminal engine can keep a finished program's screen visible and does not say that it ended. A small
/// parent shell records its own PID, waits for the program and records how it ended, so Foreloop can tell that
/// scrollback from a running agent without inspecting command lines.
@MainActor
package final class QuitProcessTracker {
    private struct Watch {
        let file: any DispatchSourceFileSystemObject
        var process: (any DispatchSourceProcess)?
        let ended: @MainActor (Int32?) -> Void
    }

    private let folder: URL?
    private var watches: [UUID: Watch] = [:]

    package init() {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("foreloop-panes-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            folder = path
        } catch {
            folder = nil
        }
    }

    package func command(for id: UUID, invocation: String) -> String {
        guard let file = folder?.appendingPathComponent(id.uuidString) else { return invocation }
        let quoted = "'" + file.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        // The trap lets the shell outlive Control-C and record it. The program still gets the default handling.
        let script = #"printf "%s\n" "$$" > "$1"; f=$1; shift; trap : INT QUIT; "$@"; s=$?; printf "%s\n" "$s" >> "$f"; exit "$s""#
        return "/bin/sh -c '\(script)' foreloop \(quoted) \(invocation)"
    }

    /// Calls `ended` once, when the pane's program ends by itself, with its exit status if it left one.
    package func watch(_ id: UUID, ended: @escaping @MainActor (Int32?) -> Void) {
        guard let file = folder?.appendingPathComponent(id.uuidString),
              FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { return }
        let fd = open(file.path, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend], queue: .main)
        source.setCancelHandler { close(fd) }
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.marked(id) } }
        watches[id] = Watch(file: source, ended: ended)
        source.resume()
    }

    private func marked(_ id: UUID) {
        guard watches[id]?.process == nil, let pid = pid(for: id) else { return }
        let process = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        process.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.exited(id) } }
        watches[id]?.process = process
        watches[id]?.file.cancel()
        process.resume()
        // It may have ended before the watch began.
        if !isLive(pid, paneID: id) { exited(id) }
    }

    private func exited(_ id: UUID) {
        guard let watch = watches.removeValue(forKey: id) else { return }
        watch.process?.cancel()
        watch.ended(marker(for: id).status)
    }

    private func marker(for id: UUID) -> (pid: pid_t?, status: Int32?) {
        guard let file = folder?.appendingPathComponent(id.uuidString),
              let lines = try? String(contentsOf: file, encoding: .utf8).split(separator: "\n") else { return (nil, nil) }
        return (lines.first.flatMap { pid_t($0) }, lines.count > 1 ? Int32(lines[1]) : nil)
    }

    package func pid(for id: UUID) -> pid_t? { marker(for: id).pid }

    /// A process born after the marker was written is a reused PID. One that recorded a status has ended.
    package func isLive(_ pid: pid_t, paneID: UUID) -> Bool {
        guard marker(for: paneID).status == nil, let marker = folder?.appendingPathComponent(paneID.uuidString),
              let written = try? marker.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return false }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_status != SZOMB else { return false }
        let born = TimeInterval(info.pbi_start_tvsec) + TimeInterval(info.pbi_start_tvusec) / 1_000_000
        return born <= written.timeIntervalSince1970
    }

    package func forget(_ id: UUID) {
        if let watch = watches.removeValue(forKey: id) {
            watch.file.cancel()
            watch.process?.cancel()
        }
        if let file = folder?.appendingPathComponent(id.uuidString) { try? FileManager.default.removeItem(at: file) }
    }

    package func finish() {
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }
}

/// A point-in-time census of this app's children. Only names, identifiers, process groups and terminal
/// device numbers are read, which macOS also gives for a program that runs as root, such as login or sudo.
package struct QuitProcessCensus {
    private struct Member {
        let parent: pid_t
        let group: pid_t
        /// The process group in front on this one's terminal.
        let front: pid_t
        let terminal: dev_t
        let name: String
        /// The pane's own terminal. A program in a pane can open more of them for what it runs.
        var pane: dev_t?

        var isKnownShell: Bool { ["zsh", "bash", "sh", "fish", "tcsh", "csh", "ksh", "nu"].contains(name) }
    }

    /// A pane's terminal where closing would end a program.
    package struct BusyShell: Equatable, Sendable {
        package let command: String
        /// False when the Shell is at its prompt and the program runs behind it.
        package let inFront: Bool
        /// A fork before exec can still have its parent's shell name.
        package let shellOnly: Bool
    }

    /// What each busy pane is running, by terminal device.
    private let busy: [dev_t: BusyShell]
    /// The Shell in each idle pane, by terminal device.
    package let idleShells: [dev_t: String]
    private let processes: [pid_t: Member]

    /// `relay` is the program that captures a pane's output, which is this app itself. It holds the pane's terminal and
    /// runs the Shell on another, so the Shell's terminal is the one that tells whether the pane is busy.
    package init(relay: String? = Self.path(of: getpid())) {
        // Started from a terminal, this app and its helpers share that one. It is not a pane.
        let own = Self.read(getpid())?.terminal
        var found: [pid_t: Member] = [:]
        var parents = [getpid()]
        var visited: Set<pid_t> = [getpid()]
        var relays: Set<pid_t> = []
        while let parent = parents.popLast() {
            let count = proc_listchildpids(parent, nil, 0)
            guard count > 0 else { continue }
            var children = [pid_t](repeating: 0, count: Int(count) + 16)
            let bytes = children.withUnsafeMutableBytes { buffer in
                proc_listchildpids(parent, buffer.baseAddress, Int32(buffer.count))
            }
            guard bytes > 0 else { continue }
            for child in children where child > 0 && visited.insert(child).inserted {
                parents.append(child)
                guard var member = Self.read(child), member.parent == parent else { continue }
                let opened = member.terminal == -1 || member.terminal == own ? nil : member.terminal
                member.pane = relays.contains(parent) ? opened : found[parent]?.pane ?? opened
                // Only this exact program is set aside. Any other that Foreloop does not know still counts as work.
                if let relay, Self.path(of: child) == relay {
                    relays.insert(child)
                    member.pane = nil
                }
                found[child] = member
            }
        }
        var busy: [dev_t: BusyShell] = [:]
        var idle: [dev_t: String] = [:]
        let withChildren = Set(found.values.map(\.parent))
        let panes = Dictionary(grouping: found.filter { $1.pane != nil && $1.pane == $1.terminal && $1.name != "login" }, by: \.value.terminal)
        for (terminal, members) in panes {
            // Only a Shell Foreloop knows, in front with nothing under it, is idle. A program that replaced its Shell, or
            // a shell Foreloop does not know, counts as work, so a mistake is a question too many and not lost work.
            if members.count == 1, let shell = members.first, shell.value.isKnownShell, shell.value.group == shell.value.front,
               !withChildren.contains(shell.key) {
                idle[terminal] = shell.value.name
                continue
            }
            let commands = members.filter { !($1.isKnownShell && withChildren.contains($0)) }
            let front = commands.filter { $1.group == $1.front }
            let command = (front.isEmpty ? commands : front).map(\.key).min()
            busy[terminal] = BusyShell(command: command.flatMap { Self.commandLine(of: $0) ?? found[$0]?.name } ?? members[0].value.name,
                                       inFront: !front.isEmpty,
                                       shellOnly: members.allSatisfy { $0.value.isKnownShell })
        }
        (self.busy, idleShells, processes) = (busy, idle, found)
    }

    private static func path(of pid: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let count = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return count > 0 ? String(decoding: buffer.prefix(Int(count)), as: UTF8.self) : nil
    }

    private static func read(_ pid: pid_t) -> Member? {
        var request = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&request, 4, &info, &size, nil, 0) == 0, size > 0, Int32(info.kp_proc.p_stat) != SZOMB else { return nil }
        let name = withUnsafeBytes(of: info.kp_proc.p_comm) { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }
        return Member(parent: info.kp_eproc.e_ppid, group: info.kp_eproc.e_pgid, front: info.kp_eproc.e_tpgid,
                      terminal: info.kp_eproc.e_tdev, name: name)
    }

    /// What each busy pane is running, by terminal device, without the panes these processes are in.
    package func busyShells(excluding agentPIDs: Set<pid_t>) -> [dev_t: BusyShell] {
        let agents = Set(agentPIDs.compactMap { processes[$0]?.terminal })
        return busy.filter { !agents.contains($0.key) }
    }

    /// Snapshot only the terminal owners needed for a pending close. Keep
    /// the shell's identity across startup forks and track foreground work
    /// separately so a neighbouring pane cannot veto an idle observation.
    package var closeSample: ShellCloseCheck.Sample {
        var sample = ShellCloseCheck.Sample()
        for (pid, member) in processes where member.pane == member.terminal {
            let device = member.terminal
            if member.isKnownShell && member.group == pid {
                if idleShells[device] != nil { sample.idle[device] = pid }
                if busy[device]?.shellOnly == true && member.group == member.front {
                    sample.starting[device] = pid
                }
            }
            if let job = busy[device], job.inFront, !job.shellOnly,
               member.front == pid, !member.isKnownShell {
                sample.foreground[device] = pid
            }
        }
        sample.busy = Set(busy.keys)
        return sample
    }

    /// Idle Shells the engine cannot tell are at their prompt, such as macOS's own bash.
    package var idleWithoutPromptMarks: Int { idleShells.values.count { !["zsh", "fish"].contains($0) } }

    /// What a pane's own parent shell was started to run.
    package func command(under pid: pid_t) -> String? {
        processes.filter { $1.parent == pid && $1.terminal == processes[pid]?.terminal }.keys.min().flatMap(Self.commandLine)
    }

    /// The program's name and arguments, short enough for a question.
    static func commandLine(of pid: pid_t) -> String? {
        var request = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&request, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&request, 3, &bytes, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        let count = bytes.withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        // The path the kernel ran comes first, then padding, then the arguments.
        let path = bytes[MemoryLayout<Int32>.size..<size].drop { $0 != 0 }.drop { $0 == 0 }
        var words = path.split(separator: 0, maxSplits: max(count, 1), omittingEmptySubsequences: false).prefix(count)
            .map { String(decoding: $0, as: UTF8.self) }
        guard let program = words.first, !program.isEmpty else { return nil }
        words[0] = URL(fileURLWithPath: program).lastPathComponent
        let line = SafetyGuards.redactSecrets(in: words.joined(separator: " "))
            .components(separatedBy: .controlCharacters).joined(separator: " ")
        return line.count > 48 ? line.prefix(47).trimmingCharacters(in: .whitespaces) + "…" : line
    }
}

package struct ShellCloseCheck {
    package struct Sample {
        var starting: [dev_t: pid_t] = [:]
        var idle: [dev_t: pid_t] = [:]
        var foreground: [dev_t: pid_t] = [:]
        var busy: Set<dev_t> = []
    }

    private let initial: Sample
    private var lastWasIdle = false

    package init(_ initial: Sample) { self.initial = initial }

    /// The original shells must return to their own prompts. Unrelated
    /// foreground groups must still be running on the same devices. Unknown
    /// work, background jobs and missing or reused devices never clear a warning.
    package mutating func settled(_ current: Sample, targetIdle: Bool) -> Bool {
        let idle = targetIdle && !initial.starting.isEmpty
            && initial.busy == Set(initial.starting.keys).union(initial.foreground.keys)
            && current.busy == Set(initial.foreground.keys)
            && current.foreground == initial.foreground
            && initial.starting.allSatisfy { current.idle[$0.key] == $0.value }
        defer { lastWasIdle = idle }
        return idle && lastWasIdle
    }
}
