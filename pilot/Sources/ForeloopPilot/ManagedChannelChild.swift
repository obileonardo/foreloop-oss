import Darwin
import Foundation

/// A handle to one provider that this app instance launched. Quit can race admission or process startup.
final class ManagedChannelChild: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var ownsGroup = false
    private var stopped = false
    private var quitting = false

    var isStopped: Bool { lock.withLock { stopped } }
    var isStoppingForQuit: Bool { lock.withLock { quitting } }

    func start(_ child: Process, requireProcessGroup: Bool = false) throws {
        try lock.withLock {
            guard !stopped else { throw CancellationError() }
            try child.run()
            process = child
            ownsGroup = getpgid(child.processIdentifier) == child.processIdentifier
            if requireProcessGroup && !ownsGroup {
                _ = kill(child.processIdentifier, SIGKILL)
                child.waitUntilExit()
                process = nil
                throw CocoaError(.executableRuntimeMismatch)
            }
        }
    }

    func stop(forQuit: Bool = false) {
        lock.withLock {
            stopped = true
            if forQuit { quitting = true }
            guard let process, process.isRunning else { return }
            let pid = process.processIdentifier
            // Foundation gives the child a private group on macOS. Verify its group before signalling helpers.
            if ownsGroup, getpgid(pid) == pid { _ = kill(-pid, SIGKILL) }
            else { _ = kill(pid, SIGKILL) }
        }
    }

    func didExit() { lock.withLock { process = nil } }
}
