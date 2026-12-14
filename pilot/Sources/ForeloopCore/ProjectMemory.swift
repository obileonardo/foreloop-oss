import Foundation

public struct ProjectMemory: Sendable {
    public struct Note: Identifiable, Sendable {
        public let filename: String
        public let title: String
        public let markdown: String
        public let modified: Date

        public var id: String { filename }
        public var relativePath: String { ".foreloop/memory/" + filename }
    }

    public enum SaveError: Error, Equatable { case emptyNote, noteTooLarge, customIgnoreFile }

    private static let maxBytes = 65_536

    public static func notes(in project: URL) throws -> [Note] {
        try ProjectFileAccess.withLocalCollection("memory", in: project, create: false) { folder in
            let candidates = try ProjectFileAccess.names(in: folder).compactMap { name -> (String, Date)? in
                guard !name.hasPrefix("."), name.lowercased().hasSuffix(".md"),
                      let info = ProjectFileAccess.metadata(name, in: folder),
                      ProjectFileAccess.isRegularFile(info), info.st_size <= maxBytes else { return nil }
                let modified = Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1_000_000_000
                return (name, Date(timeIntervalSince1970: modified))
            }
            .sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }
            return Array(candidates.prefix(200)).compactMap { name, date in
                guard let data = try? ProjectFileAccess.read(name, in: folder, maxBytes: maxBytes),
                      let text = String(data: data, encoding: .utf8), !text.contains("\0") else { return nil }
                let heading = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
                let title = heading.hasPrefix("# ") ? String(heading.dropFirst(2)) : String(name.dropLast(3))
                return Note(filename: name, title: SafetyGuards.redactSecrets(in: title),
                            markdown: SafetyGuards.redactSecrets(in: text), modified: date)
            }
        } ?? []
    }

    public static func add(title: String, body: String, to project: URL) throws -> Note {
        let title = SafetyGuards.redactSecrets(in: title.split(whereSeparator: \.isWhitespace).joined(separator: " "))
        let body = SafetyGuards.redactSecrets(in: body.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !title.isEmpty, !body.isEmpty else { throw SaveError.emptyNote }
        let markdown = "# \(title)\n\n\(body)\n"
        let data = Data(markdown.utf8)
        guard title.utf8.count <= 160, data.count <= maxBytes, !markdown.contains("\0") else { throw SaveError.noteTooLarge }

        let filename = UUID().uuidString.lowercased() + ".md"
        let note = try ProjectFileAccess.withLocalCollection("memory", in: project, create: true) { folder in
            guard try ProjectFileAccess.ensureGitIgnore(in: folder) else {
                throw SaveError.customIgnoreFile
            }
            guard try ProjectFileAccess.create(filename, data: data, in: folder, mode: 0o600) else {
                throw CocoaError(.fileWriteFileExists)
            }
            return Note(filename: filename, title: title, markdown: markdown, modified: .now)
        }
        guard let note else { throw CocoaError(.fileWriteNoPermission) }
        return note
    }

}
