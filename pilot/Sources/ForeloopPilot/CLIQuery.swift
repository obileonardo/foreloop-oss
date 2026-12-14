import Foundation

enum CLIQuery {
    struct Result: Sendable {
        let bytes: Data
        let code: Int32
    }

    static func run(_ binary: String, arguments: [String], environment: [String: String]? = nil, directory: URL? = nil,
                    includeStderr: Bool = false, limit: Int = 32_768, deadline: TimeInterval = 5) -> Result? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = directory
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = includeStderr ? output : FileHandle.nullDevice
        do {
            try process.run()
            let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + deadline, execute: timeout)
            defer { timeout.cancel() }
            let pipe = output.fileHandleForReading
            var data = Data()
            while data.count <= limit, let chunk = try pipe.read(upToCount: min(65_536, limit + 1 - data.count)) {
                if chunk.isEmpty { break }
                data.append(chunk)
            }
            try pipe.close()
            if data.count > limit, process.isRunning { process.terminate() }
            process.waitUntilExit()
            guard data.count <= limit, process.terminationReason == .exit else { return nil }
            return Result(bytes: data, code: process.terminationStatus)
        } catch {
            if process.isRunning { process.terminate() }
            return nil
        }
    }
}
