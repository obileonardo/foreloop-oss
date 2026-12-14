import Foundation

/// The files one managed edit request may change, captured together for a single review.
public struct ManagedEditSet: Sendable {
    public static let maximumFiles = 8
    public static let maximumTotalBytes = 64_000

    public enum ApplyError: LocalizedError, Equatable {
        /// A write failed after earlier files were written, and every earlier file was restored.
        case restored
        /// Some files were written and couldn't be restored to their reviewed text.
        case partial([String])

        public var errorDescription: String? {
            switch self {
            case .restored: "One file couldn’t be written, so Foreloop restored the others. Nothing changed."
            case .partial(let paths): "Some files were changed and couldn’t be restored: \(paths.joined(separator: ", ")). Check the worktree."
            }
        }
    }

    public let files: [ManagedEditSnapshot]
    private let root: URL
    private let writableFolders: [String]

    public var paths: [String] { files.map(\.relativePath) }

    public static func capture(_ paths: [String], in root: URL, writableFolders: [String]) throws -> Self {
        let folded = Set(paths.map { $0.precomposedStringWithCanonicalMapping.lowercased() })
        guard !paths.isEmpty, paths.count <= maximumFiles, folded.count == paths.count else {
            throw ManagedEditSnapshot.EditError.invalidFile
        }
        let files = try paths.map { try ManagedEditSnapshot.capture($0, in: root, writableFolders: writableFolders) }
        guard files.reduce(0, { $0 + $1.original.utf8.count }) <= maximumTotalBytes else {
            throw ManagedEditSnapshot.EditError.invalidFile
        }
        return Self(files: files, root: root, writableFolders: writableFolders)
    }

    /// Applies replacements keyed by relative path, in selection order. Every changed file must still match its
    /// review before anything is written. If a later write fails, files already written are restored.
    public func apply(_ replacements: [String: String]) throws {
        let changes = files.compactMap { file in replacements[file.relativePath].map { (file, $0) } }
        guard !changes.isEmpty, changes.count == replacements.count else { throw ManagedEditSnapshot.EditError.invalidReplacement }
        for (file, text) in changes { _ = try file.replacementBytes(text) }
        guard changes.allSatisfy({ $0.0.isCurrent() }) else { throw ManagedEditSnapshot.EditError.stale }
        var written: [(ManagedEditSnapshot, String)] = []
        do {
            for (file, text) in changes {
                try file.apply(text)
                written.append((file, text))
            }
        } catch {
            guard !written.isEmpty else { throw error }
            var unrestored: [String] = []
            for (file, text) in written.reversed() {
                do {
                    let current = try ManagedEditSnapshot.capture(file.relativePath, in: root, writableFolders: writableFolders)
                    guard Data(current.original.utf8) == Data(text.utf8) else { throw ManagedEditSnapshot.EditError.stale }
                    try current.apply(file.original)
                } catch {
                    unrestored.append(file.relativePath)
                }
            }
            throw unrestored.isEmpty ? ApplyError.restored : ApplyError.partial(unrestored.reversed())
        }
    }
}
