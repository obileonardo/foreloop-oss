import Darwin
import ForeloopCore
import Foundation

/// The PTY transcript is drained through a private FIFO. Only completed, scrubbed cards leave this reader.
final class CommandOutputCapture: @unchecked Sendable {
    let nonce = UUID().uuidString
    let fifo: URL
    @MainActor private(set) var enabled = true
    private let reader: DispatchSourceRead
    private let queue = DispatchQueue(label: "Foreloop.CommandOutput", qos: .utility)
    private var parser: CommandOutputParser?

    init(completed: @escaping @Sendable ([CommandOutputCard]) -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("foreloop-command-" + UUID().uuidString)
        fifo = folder.appendingPathComponent("stream")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        guard mkfifo(fifo.path, 0o600) == 0 else {
            try? FileManager.default.removeItem(at: folder)
            throw CocoaError(.fileWriteUnknown)
        }
        let fd = open(fifo.path, O_RDWR | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            try? FileManager.default.removeItem(at: folder)
            throw CocoaError(.fileReadUnknown)
        }
        reader = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        parser = CommandOutputParser(nonce: nonce)
        reader.setEventHandler { [weak self] in
            var buffer = [UInt8](repeating: 0, count: 16_384)
            while true {
                let count = read(fd, &buffer, buffer.count)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { break }
                if let cards = self?.parser?.accept(Data(buffer.prefix(count))), !cards.isEmpty { completed(cards) }
            }
        }
        reader.setCancelHandler {
            close(fd)
            try? FileManager.default.removeItem(at: folder)
        }
        reader.resume()
    }

    @MainActor func disable() {
        enabled = false
        queue.async { [weak self] in self?.parser = nil }
    }
    deinit { reader.cancel() }
}
