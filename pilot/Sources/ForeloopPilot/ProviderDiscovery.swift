import Darwin
import ForeloopCore
import Foundation

enum ProviderDiscovery {
    static var environment: [String: String] {
        let current = ProcessInfo.processInfo.environment
        var env = current.filter { ["HOME", "USER", "LOGNAME", "LANG", "LC_ALL", "TMPDIR"].contains($0.key) }
        env["PATH"] = CLIResolver.defaultSearchPaths(environment: current).joined(separator: ":")
        return env
    }

    /// Ask only for metadata. No prompts, project directory, API keys or saved transcripts.
    static func load(_ provider: ChannelProvider, binary: String) -> [ProviderModel] {
        let args: [String]
        let request: String
        switch provider {
        case .codex:
            args = ["app-server", "--listen", "stdio://"]
            request = """
            {"id":1,"method":"initialize","params":{"clientInfo":{"name":"foreloop","version":"1"}}}
            {"method":"initialized"}
            {"id":2,"method":"model/list","params":{"limit":100}}
            """
        case .claude:
            args = ChannelProvider.claudeControls + ["--input-format","stream-json","--output-format","stream-json","--verbose"]
            request = #"{"type":"control_request","request_id":"foreloop","request":{"subtype":"initialize"}}"#
        case .antigravity:
            args = ["models"]
            request = ""
        }

        let directory = URL.temporaryDirectory.appendingPathComponent("Foreloop-models-" + UUID().uuidString)
        let child = ManagedChannelChild()
        let process = Process()
        let input = Pipe(), output = Pipe()
        let writer = input.fileHandleForWriting, reader = output.fileHandleForReading
        guard fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else { return [] }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: directory) }
            process.executableURL = URL(fileURLWithPath: binary)
            process.currentDirectoryURL = directory
            process.environment = environment
            process.arguments = args
            process.standardInput = input
            process.standardError = FileHandle.nullDevice
            process.standardOutput = output
            try child.start(process)
            let timeout = DispatchWorkItem { child.stop() }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 12, execute: timeout)
            defer {
                timeout.cancel()
                try? writer.close()
                try? reader.close()
                child.stop()
                process.waitUntilExit()
                child.didExit()
            }
            if request.isEmpty { try writer.close() }
            else { try writer.write(contentsOf: Data((request + "\n").utf8)) }
            let deadline = ProcessInfo.processInfo.systemUptime + 12
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 16384)
            while ProcessInfo.processInfo.systemUptime < deadline, !Task.isCancelled {
                var descriptor = pollfd(fd: reader.fileDescriptor, events: Int16(POLLIN), revents: 0)
                let ready = poll(&descriptor, 1, 150)
                if ready == 0 || (ready < 0 && errno == EINTR) { continue }
                guard ready > 0 else { return [] }
                // A control server keeps stdout open until we acknowledge the reply.
                // A single read returns available bytes without waiting to fill a buffer.
                let count = buffer.withUnsafeMutableBytes { Darwin.read(reader.fileDescriptor, $0.baseAddress, $0.count) }
                if count < 0 && errno == EINTR { continue }
                guard count >= 0, !child.isStopped else { return [] }
                if count == 0 { return ProviderModel.available(data, for: provider) }
                let chunk = buffer.prefix(count)
                data.append(contentsOf: chunk)
                guard data.count <= 1_048_576 else { return [] }
                if provider != .antigravity, chunk.contains(10) {
                    let models = ProviderModel.available(data, for: provider)
                    if !models.isEmpty { return models }
                }
            }
        } catch { return [] }
        return []
    }
}
