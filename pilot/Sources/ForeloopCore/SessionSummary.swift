import Darwin
import Foundation

/// A single close event. Retrying a partial save uses the same id for both destinations.
public struct SessionSummary: Sendable {
    public let id: UUID
    public let agent: String
    public let date: Date

    public init(id: UUID = UUID(), agent: String, date: Date = .now) {
        self.id = id
        self.agent = agent
        self.date = date
    }

    public func saveAutomatically(_ text: String, to project: URL) throws {
        try save(text, to: project, automatic: true)
    }

    /// A session outside a project must never create a status file in its working directory.
    public func saveLocally(_ text: String, in directory: URL) throws {
        let content = try contents(text, automatic: true)
        guard directory.isFileURL, !SafetyGuards.isExcludedPath(directory.path),
              !["", ".", "..", "/"].contains(directory.lastPathComponent) else { throw CocoaError(.fileWriteNoPermission) }
        try ProjectFileAccess.withRoot(directory.deletingLastPathComponent()) { parent in
            try ProjectFileAccess.withDirectory(directory.lastPathComponent, in: parent, create: true) { archive in
                _ = try ensureNote(content.note, in: archive)
            }
        }
    }

    public func save(reviewed: String, to project: URL) throws {
        try save(reviewed, to: project, automatic: false)
    }

    private var name: String { "session-" + id.uuidString.lowercased() + ".md" }

    private func contents(_ text: String, automatic: Bool) throws -> (note: Data, heading: String, body: String) {
        let clean = CommandOutputParser.plainText(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw ProjectMemory.SaveError.emptyNote }
        let title = SafetyGuards.redactSecrets(in: agent.split(whereSeparator: \.isWhitespace).joined(separator: " "))
        guard !title.isEmpty, title.utf8.count <= 160, clean.utf8.count <= 16_384 else { throw ProjectMemory.SaveError.noteTooLarge }
        let stamp = ISO8601DateFormatter().string(from: date)
        // Keep unreviewed Markdown inert, including fake status headings and session markers.
        let body: String
        if automatic {
            let lines = clean.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            body = "Automatic summary (unreviewed)\n\n" + lines.map { $0.isEmpty ? "" : "    " + $0 }.joined(separator: "\n")
        } else { body = clean }
        let note = Data(("# " + title + " session\n\n" + stamp + "\n\n" + body + "\n").utf8)
        guard note.count <= 32_768 else { throw ProjectMemory.SaveError.noteTooLarge }
        return (note, "## " + title + " session · " + stamp, body)
    }

    private func ensureNote(_ note: Data, in folder: Int32) throws -> Bool {
        let created = try ProjectFileAccess.create(name, data: note, in: folder, mode: 0o600)
        guard created || (try? ProjectFileAccess.read(name, in: folder, maxBytes: 32_768)) == note else {
            throw CocoaError(.fileWriteFileExists)
        }
        return created
    }

    private func save(_ text: String, to project: URL, automatic: Bool) throws {
        let content = try contents(text, automatic: automatic)
        // An unattended close must not stall every later summary behind a locked project.
        let lockMode = automatic ? LOCK_EX | LOCK_NB : LOCK_EX
        let marker = "<!-- foreloop-session-" + id.uuidString + " -->"
        let update = "\n\n" + content.heading + "\n\n" + content.body + "\n" + marker + "\n"
        try ProjectFileAccess.withRoot(project) { root in
            try ProjectFileAccess.withDirectory(".foreloop", in: root, create: true) { state in
                try ProjectFileAccess.withDirectory("memory", in: state, create: true) { memory in
                    guard try ProjectFileAccess.ensureGitIgnore(in: memory) else { throw ProjectMemory.SaveError.customIgnoreFile }
                    guard flock(memory, lockMode) == 0 else { throw CocoaError(.fileWriteUnknown) }
                    defer { flock(memory, LOCK_UN) }
                    func write(_ parent: Int32) throws {
                        var createdNote = false
                        do {
                            if ProjectFileAccess.metadata("NOW.md", in: parent) == nil {
                                createdNote = try ensureNote(content.note, in: memory)
                                if try ProjectFileAccess.create("NOW.md", data: Data(("# Now" + update).utf8), in: parent, mode: 0o644) { return }
                            }
                            let fd = openat(parent, "NOW.md", O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
                            guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
                            defer { close(fd) }
                            guard flock(fd, lockMode) == 0 else { throw CocoaError(.fileWriteUnknown) }
                            defer { flock(fd, LOCK_UN) }
                            var info = stat()
                            guard fstat(fd, &info) == 0, ProjectFileAccess.isRegularFile(info), info.st_nlink == 1,
                                  info.st_size <= 8_388_608 else { throw CocoaError(.fileWriteNoPermission) }
                            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
                            let prior = try handle.readToEnd() ?? Data()
                            guard let priorText = String(data: prior, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
                            if !createdNote { createdNote = try ensureNote(content.note, in: memory) }
                            if !priorText.components(separatedBy: "\n").contains(marker) {
                                let updated = prior + Data(((prior.isEmpty ? "# Now" : "") + update).utf8)
                                try ProjectFileAccess.replace("NOW.md", data: updated, in: parent, mode: info.st_mode & 0o7777,
                                                              metadataFrom: fd) {
                                    guard let current = ProjectFileAccess.metadata("NOW.md", in: parent),
                                          current.st_ino == info.st_ino, current.st_dev == info.st_dev,
                                          current.st_size == info.st_size, current.st_mtimespec.tv_sec == info.st_mtimespec.tv_sec,
                                          current.st_mtimespec.tv_nsec == info.st_mtimespec.tv_nsec else { throw CocoaError(.fileWriteUnknown) }
                                }
                            }
                        } catch {
                            if createdNote, (try? ProjectFileAccess.read(name, in: memory, maxBytes: 32_768)) == content.note {
                                _ = unlinkat(memory, name, 0)
                            }
                            throw error
                        }
                    }
                    // Follow the same docs/NOW.md then root NOW.md precedence as Project Handoff.
                    let handled = try ProjectFileAccess.withDirectory("docs", in: root, create: false) { docs in
                        guard ProjectFileAccess.metadata("NOW.md", in: docs) != nil ||
                                ProjectFileAccess.metadata("NOW.md", in: root) == nil else { return false }
                        try write(docs)
                        return true
                    } ?? false
                    if !handled { try write(root) }
                }
            }
        }
    }
}
