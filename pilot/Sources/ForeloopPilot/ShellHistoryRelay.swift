import Darwin
import ForeloopCore
import Foundation

struct ShellHistoryRelay {
    let id: UUID

    private var folder: URL {
        URL(fileURLWithPath: "/private/tmp", isDirectory: true).resolvingSymlinksInPath()
            .appendingPathComponent("Foreloop-history-\(id.uuidString)", isDirectory: true)
    }

    private var registration: URL { folder.appendingPathComponent("registration.json") }

    func prepare(destination: URL, settings: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        do {
            let values = Registration(destination: destination, settings: settings)
            try JSONEncoder().encode(values).write(to: registration, options: .atomic)
        } catch {
            remove()
            throw error
        }
    }

    func remove() {
        _ = registration.withUnsafeFileSystemRepresentation { path in path.map { unlink($0) } }
        _ = folder.withUnsafeFileSystemRepresentation { path in path.map { rmdir($0) } }
    }

    static func receive(arguments: [String]) -> Int32 {
        guard arguments.count == 3, let id = UUID(uuidString: arguments[2]) else { return EXIT_FAILURE }
        do {
            let relay = Self(id: id)
            let registration = try relay.readRegistration()
            guard registration.destination.lastPathComponent == "ShellHistory.jsonl",
                  registration.settings.lastPathComponent == "Terminal.json",
                  registration.destination.deletingLastPathComponent() == registration.settings.deletingLastPathComponent(),
                  !SafetyGuards.isExcludedPath(registration.settings.resolvingSymlinksInPath().path),
                  try TerminalSettings.read(from: registration.settings).recordShellHistory == true else { return EXIT_SUCCESS }
            let bytes = try readInput()
            let fields = bytes.split(separator: 0, omittingEmptySubsequences: false)
            guard fields.count == 4, fields.last?.isEmpty == true,
                  let command = String(data: fields[2], encoding: .utf8), let folder = String(data: fields[1], encoding: .utf8),
                  let project = String(data: fields[0], encoding: .utf8), folder.hasPrefix("/"), project.hasPrefix("/") else {
                return EXIT_FAILURE
            }
            if let entry = ShellHistory.entry(command: command, project: project, directory: folder) {
                try ShellHistory.append(entry, to: registration.destination)
            }
            return EXIT_SUCCESS
        } catch {
            return EXIT_FAILURE
        }
    }

    private func readRegistration() throws -> Registration {
        guard folder.resolvingSymlinksInPath().path == folder.path else { throw CocoaError(.fileReadNoPermission) }
        let descriptor = registration.withUnsafeFileSystemRepresentation { path in
            path.map { open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) } ?? -1
        }
        guard descriptor >= 0 else { throw CocoaError(.fileReadUnknown) }
        let input = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? input.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_uid == getuid(),
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG), (1...4096).contains(info.st_size),
              let bytes = try input.read(upToCount: 4096) else { throw CocoaError(.fileReadCorruptFile) }
        return try JSONDecoder().decode(Registration.self, from: bytes)
    }

    private static func readInput() throws -> Data {
        let limit = 24_576
        var bytes = Data()
        while let data = try FileHandle.standardInput.read(upToCount: min(4096, limit + 1 - bytes.count)), !data.isEmpty {
            bytes.append(data)
            if bytes.count > limit { throw CocoaError(.fileReadTooLarge) }
        }
        return bytes
    }

    private struct Registration: Codable {
        let destination: URL
        let settings: URL
    }
}
