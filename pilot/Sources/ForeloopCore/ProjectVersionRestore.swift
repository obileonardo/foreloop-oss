import Darwin
import Foundation

extension ProjectVersions {
    package struct Change: Identifiable, Sendable {
        package enum Kind: Sendable { case update, recreate, addition }
        package var id: String { path }
        package let path: String
        package let kind: Kind
        package let excerpt: String
    }

    package struct Review: Sendable {
        package let project: RegisteredProject
        package let checkpoint: Checkpoint
        package let changes: [Change]
        package let canSetAside: Bool
        fileprivate let current: [String: Entry]
        fileprivate let target: [String: Entry]
        fileprivate let repository: String?
        fileprivate let revision: Data?
    }

    package struct Receipt: Sendable {
        package let safety: Checkpoint
        package let setAside: URL?
        package let commit: Commit?
    }

    /// A commit must be approved separately, on the reviewed branch and exact restored bytes.
    package struct Commit: Sendable {
        package let project: RegisteredProject
        package let branch: String
        package let revision: String
        package let paths: [String]
        fileprivate let versions: ProjectVersions
        fileprivate let target: [String: Entry]
        fileprivate let repository: String

        package func isCurrent() -> Bool {
            (try? versions.withArchive(project) { archive in
                let current = try scan(archive, including: paths)
                guard current.repository == repository, current.branch == branch, let oid = current.revision,
                      String(decoding: oid, as: UTF8.self).trimmingCharacters(in: .newlines) == revision else { return false }
                for path in paths {
                    if let entry = target[path] {
                        guard current.files[path]?.sameContent(as: entry) == true else { return false }
                    } else if try exists(path, in: archive) { return false }
                }
                try validate(current, in: archive)
                return true
            }) == true
        }
    }

    package func review(project: RegisteredProject, id: UUID) throws -> Review {
        try withArchive(project) { archive in
            guard let target = archive.history.first(where: { $0.checkpoint.id == id }) else { throw Failure.stale }
            let current = try Self.scan(archive, including: Array(target.files.keys))
            guard target.checkpoint.branch == current.branch else { throw Failure.stale }
            var changes = [Change]()
            for path in Set(target.files.keys).union(current.files.keys).sorted() {
                let currentEntry = current.files[path]
                let targetEntry = target.files[path]
                if let currentEntry, targetEntry?.sameContent(as: currentEntry) == true { continue }
                if currentEntry == nil, try Self.exists(path, in: archive) { throw Failure.unsafe }
                let before = currentEntry.flatMap { current.content[$0.digest] } ?? Data()
                let after = try targetEntry.map { try Self.object($0, in: archive) } ?? Data()
                let kind: Change.Kind = currentEntry == nil ? .recreate : (targetEntry == nil ? .addition : .update)
                var excerpt = Self.excerpt(before: before, after: after)
                if let old = currentEntry?.mode, let new = targetEntry?.mode, old != new {
                    let mode = String(format: "%04o → %04o", old, new)
                    excerpt = excerpt.isEmpty ? mode : mode + "\n" + excerpt
                }
                changes.append(Change(path: path, kind: kind, excerpt: excerpt))
            }
            var projectInfo = stat(), archiveInfo = stat()
            let canMove = fstat(archive.projectFD, &projectInfo) == 0 && fstat(archive.archiveFD, &archiveInfo) == 0
                && projectInfo.st_dev == archiveInfo.st_dev
            return Review(project: project, checkpoint: target.checkpoint, changes: changes, canSetAside: canMove,
                          current: current.files, target: target.files, repository: current.repository, revision: current.revision)
        }
    }

    /// Keep additions by default. Moving any explicitly selected additions is an
    /// exclusive same-volume rename into the private archive, never a deletion.
    package func restore(_ review: Review, settingAside additions: Set<String> = []) throws -> Receipt {
        try withArchive(review.project) { archive in
            let extra = Set(review.changes.filter { $0.kind == .addition }.map(\.path))
            guard additions.isSubset(of: extra), additions.isEmpty || review.canSetAside,
                  let original = archive.history.first(where: { $0.checkpoint.id == review.checkpoint.id }),
                  original.files == review.target else { throw Failure.stale }
            let current = try Self.scan(archive, including: Array(review.target.keys))
            guard current.files == review.current, current.repository == review.repository, current.branch == review.checkpoint.branch,
                  current.revision == review.revision else { throw Failure.stale }
            let changes = review.changes.filter { $0.kind != .addition || additions.contains($0.path) }
            guard !changes.isEmpty else { throw Failure.stale }
            // Load every required blob and validate every missing path before changing even one file.
            var writes = [String: Data]()
            for change in changes {
                if change.kind == .recreate, try Self.exists(change.path, in: archive) { throw Failure.stale }
                if let wanted = review.target[change.path] {
                    writes[change.path] = try Self.object(wanted, in: archive)
                }
            }
            let safety = try Self.record(current, reason: .safety, in: archive)
            let moved = additions.isEmpty ? nil : try Self.directory(safety.id.uuidString, in: archive.archiveFD)
            defer { if let moved { close(moved) } }
            var applied = false
            do {
                for change in changes {
                    try Self.apply(change.path, current: current.files[change.path], target: review.target[change.path],
                                   data: writes[change.path], archive: archive, moved: moved)
                    applied = true
                }
            } catch {
                if applied { throw Failure.interrupted }
                throw error
            }
            let commit: Commit?
            if let repository = current.repository, let branch = current.branch, let revision = current.revision, !revision.isEmpty {
                commit = Commit(project: review.project, branch: branch,
                                revision: String(decoding: revision, as: UTF8.self).trimmingCharacters(in: .newlines),
                                paths: changes.map(\.path), versions: self, target: review.target, repository: repository)
            } else { commit = nil }
            let setAside = moved.map { _ in archive.folder.appendingPathComponent(safety.id.uuidString, isDirectory: true) }
            return Receipt(safety: safety, setAside: setAside, commit: commit)
        }
    }

    private static func exists(_ path: String, in archive: Archive) throws -> Bool {
        try withParent(path, root: archive.projectFD) { folder, name in
            if ProjectFileAccess.metadata(name, in: folder) != nil { return true }
            guard errno == ENOENT else { throw Failure.unsafe }
            return false
        } ?? false
    }

    private static func apply(_ path: String, current: Entry?, target: Entry?, data: Data?,
                              archive: Archive, moved: Int32?) throws {
        let result = try withParent(path, root: archive.projectFD, create: current == nil) { parent, name in
            func verifyParent() throws {
                let current = try ProjectFileAccess.withRoot(archive.root) { root in
                    try withParent(path, root: root) { fd, _ in
                        var original = stat(), checked = stat()
                        return fstat(parent, &original) == 0 && fstat(fd, &checked) == 0
                            && original.st_ino == checked.st_ino && original.st_dev == checked.st_dev
                    }
                }
                guard current == true else { throw Failure.stale }
            }
            try verifyParent()
            if let data, let target, current == nil {
                guard try ProjectFileAccess.create(name, data: data, in: parent, mode: target.mode) else { throw Failure.stale }
                return true
            }
            let fd = openat(parent, name, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
            guard fd >= 0 else { throw Failure.stale }
            defer { close(fd) }
            func verifySource() throws {
                try verifyParent()
                var info = stat()
                guard let current, let item = ProjectFileAccess.metadata(name, in: parent),
                      fstat(fd, &info) == 0, info.st_dev == item.st_dev, info.st_ino == item.st_ino,
                      try read(fd).0 == current else { throw Failure.stale }
            }
            guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw Failure.busy }
            // A concurrent process launch can retain this descriptor until exec.
            defer { flock(fd, LOCK_UN) }
            try verifySource()
            if let data, let target {
                try ProjectFileAccess.replace(name, data: data, in: parent, mode: target.mode,
                                              metadataFrom: fd, validate: verifySource)
            } else if let moved {
                let success = try withParent(path, root: moved, create: true) { destination, _ in
                    try verifySource()
                    return renameatx_np(parent, name, destination, name, UInt32(RENAME_EXCL)) == 0
                }
                guard success == true else { throw Failure.unavailable }
            } else { throw Failure.unsafe }
            return true
        }
        guard result == true else { throw Failure.stale }
    }

    /// A bounded preview of the first changed lines, never a full source file.
    private static func excerpt(before: Data, after: Data) -> String {
        guard before != after else { return "" }
        let old = before.split(separator: 10, omittingEmptySubsequences: false)
        let new = after.split(separator: 10, omittingEmptySubsequences: false)
        var start = 0
        while start < min(old.count, new.count), old[start] == new[start] { start += 1 }
        var tail = 0
        while start + tail < min(old.count, new.count), old[old.count - tail - 1] == new[new.count - tail - 1] {
            tail += 1
        }
        func lines(_ source: [Data], prefix: String) -> [String] {
            source.dropFirst(start).dropLast(tail).prefix(3).map { line in
                let text = String(decoding: line.prefix(512), as: UTF8.self)
                return prefix + (line.isEmpty ? "↵" : String(text.prefix(128)))
            }
        }
        return (lines(old, prefix: "- ") + lines(new, prefix: "+ ")).joined(separator: "\n")
    }
}
