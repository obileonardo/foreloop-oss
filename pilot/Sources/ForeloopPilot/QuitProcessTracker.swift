import Darwin
import Foundation

/// The pinned terminal engine can keep a finished program's screen visible. Record its exec PID so
/// quit can distinguish that scrollback from a running agent without inspecting command lines.
final class QuitProcessTracker {
    private let folder: URL?

    init() {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("foreloop-panes-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            folder = path
        } catch {
            folder = nil
        }
    }

    func command(for id: UUID, invocation: String) -> String {
        guard let file = folder?.appendingPathComponent(id.uuidString) else { return invocation }
        let quoted = "'" + file.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return "/bin/sh -c 'printf \"%s\\n\" \"$$\" > \"$1\"; shift; exec \"$@\"' foreloop \(quoted) \(invocation)"
    }

    func pid(for id: UUID) -> pid_t? {
        guard let file = folder?.appendingPathComponent(id.uuidString),
              let value = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        return pid_t(value.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// An exec preserves the PID. A process born after the marker was written is a reused PID.
    func isLive(_ pid: pid_t, paneID: UUID) -> Bool {
        guard let marker = folder?.appendingPathComponent(paneID.uuidString),
              let written = try? marker.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return false }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_status != SZOMB else { return false }
        let born = TimeInterval(info.pbi_start_tvsec) + TimeInterval(info.pbi_start_tvusec) / 1_000_000
        return born <= written.timeIntervalSince1970
    }

    func forget(_ id: UUID) {
        if let file = folder?.appendingPathComponent(id.uuidString) { try? FileManager.default.removeItem(at: file) }
    }

    func finish() {
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }
}

/// A point-in-time census of this app's children. Only identifiers, process groups and terminal
/// device numbers are read. The process name identifies a waiting interactive shell.
struct QuitProcessCensus {
    var processes: [pid_t: proc_bsdinfo] = [:]

    init() {
        var parents = [getpid()]
        var visited: Set<pid_t> = [getpid()]
        while let parent = parents.popLast() {
            let count = proc_listchildpids(parent, nil, 0)
            guard count > 0 else { continue }
            var children = [pid_t](repeating: 0, count: Int(count) + 16)
            let bytes = children.withUnsafeMutableBytes { buffer in
                proc_listchildpids(parent, buffer.baseAddress, Int32(buffer.count))
            }
            guard bytes > 0 else { continue }
            for child in children where child > 0 && visited.insert(child).inserted {
                // login can be privileged while its PTY child belongs to the current user.
                parents.append(child)
                var info = proc_bsdinfo()
                let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
                guard proc_pidinfo(child, PROC_PIDTBSDINFO, 0, &info, size) == size,
                      info.pbi_ppid == UInt32(parent), info.pbi_status != SZOMB else { continue }
                processes[child] = info
            }
        }
    }

    func busyShellCount(excluding agentPIDs: Set<pid_t>) -> Int {
        let agentDevices = Set(agentPIDs.compactMap { processes[$0]?.e_tdev })
        var busy = Set<UInt32>()
        for (pid, info) in processes {
            guard info.e_tdev != UInt32.max, info.e_tpgid > 0, !agentDevices.contains(info.e_tdev),
                  processes.values.contains(where: { $0.pbi_ppid == UInt32(pid) && $0.e_tdev == info.e_tdev }) else { continue }
            var name = info.pbi_comm
            let shell = withUnsafeBytes(of: &name) { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }
            if ["zsh", "bash", "sh", "fish", "tcsh", "csh", "ksh", "nu"].contains(shell) { busy.insert(info.e_tdev) }
        }
        return busy.count
    }
}
