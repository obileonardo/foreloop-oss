import CryptoKit
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Five fixed slots per project in the app's data directory. Only pixels cross
/// the persistence boundary. Loading never navigates to the captured page.
public actor PreviewHistory {
    public struct Entry: Sendable {
        public let image: CGImage?
        public let time: Date
        fileprivate let project: String
        public let slot: String
        fileprivate let inode: ino_t
    }

    public enum Failure: Error { case full, invalid, changed }
    private let root: URL
    private let slots = (1...5).map { "\($0).png" }
    private let limit = 6 * 1024 * 1024

    public init(root: URL) {
        self.root = root
    }

    private func withFolder<T>(_ path: String, create: Bool, _ work: (Int32) throws -> T) throws -> T? {
        let key = SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
        return try ProjectFileAccess.withRoot(root) { base in
            let result = try ProjectFileAccess.withDirectory("PreviewHistory", in: base, create: create) { parent in
                try ProjectFileAccess.withDirectory(key, in: parent, create: create, work)
            }
            return result ?? nil
        }
    }

    public func load(project: String) throws -> [Entry] {
        try withFolder(project, create: false) { folder in
            slots.compactMap { name -> Entry? in
                guard let info = ProjectFileAccess.metadata(name, in: folder),
                      ProjectFileAccess.isRegularFile(info), info.st_nlink == 1 else { return nil }
                let time = Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec)
                    + Double(info.st_mtimespec.tv_nsec) / 1_000_000_000)
                let image = (try? ProjectFileAccess.read(name, in: folder, maxBytes: limit)).flatMap(decode)
                return Entry(image: image, time: time, project: project, slot: name, inode: info.st_ino)
            }.sorted { $0.time > $1.time }
        } ?? []
    }

    private func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.png.identifier,
              CGImageSourceGetCount(source) == 1,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int,
              fits(width, height), CGImageSourceGetStatus(source) == .statusComplete,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { return nil }
        return image
    }

    private func fits(_ width: Int, _ height: Int) -> Bool {
        (1...4096).contains(width) && (1...4096).contains(height) && width * height <= 8_000_000
    }

    @discardableResult
    public func save(_ image: CGImage, project: String) throws -> String {
        let data = NSMutableData()
        guard fits(image.width, image.height),
              let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw Failure.invalid }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination), data.length <= limit else { throw Failure.invalid }
        guard let slot = try withFolder(project, create: true, { folder in
            for name in slots where ProjectFileAccess.metadata(name, in: folder) == nil {
                if try ProjectFileAccess.create(name, data: data as Data, in: folder, mode: 0o600) { return name }
            }
            throw Failure.full
        }) else { throw Failure.changed }
        return slot
    }

    public func remove(_ entry: Entry) throws {
        let removed = try withFolder(entry.project, create: false) { folder in
            guard let info = ProjectFileAccess.metadata(entry.slot, in: folder),
                  ProjectFileAccess.isRegularFile(info), info.st_ino == entry.inode,
                  info.st_nlink == 1 else { return false }
            return unlinkat(folder, entry.slot, 0) == 0
        }
        guard removed == true else { throw Failure.changed }
    }
}
