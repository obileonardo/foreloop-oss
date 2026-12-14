import Darwin
import Dispatch
import Foundation

/// Calls `changed` on the main thread when a marker lands in an attention relay's folder, so a signal reaches its Space
/// as it arrives. The two-second refresh stays as the fallback. A sent prompt drops into Severance's Bins lid only if
/// it arrives as the person sends it (#98).
final class AttentionRelayWatch {
    private let source: DispatchSourceFileSystemObject

    init?(folder: URL, changed: @escaping @MainActor () -> Void) {
        let descriptor = folder.withUnsafeFileSystemRepresentation { path in path.map { open($0, O_EVTONLY) } ?? -1 }
        guard descriptor >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { changed() } }
        source.setCancelHandler { close(descriptor) }
        source.resume()
    }

    deinit { source.cancel() }
}
