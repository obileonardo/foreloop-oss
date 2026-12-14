import Foundation

public struct AgentContextSync: Sendable {
    public enum Dialect: String, CaseIterable, Identifiable, Sendable {
        case claude, gemini

        public var id: Self { self }
        public var filename: String { self == .claude ? "CLAUDE.md" : "GEMINI.md" }
        public var contents: String {
            let path = self == .claude ? "@AGENTS.md" : "@./AGENTS.md"
            return "<!-- Created by Foreloop. Edit AGENTS.md to update the shared project rules. -->\n\n" + path + "\n"
        }
    }

    public enum Status: Equatable, Sendable { case missing, present }

    public struct Entry: Identifiable, Sendable {
        public let dialect: Dialect
        public let status: Status
        public var id: Dialect { dialect }
    }

    public struct Preview: Sendable {
        public let sourceAvailable: Bool
        public let entries: [Entry]
    }

    public static func preview(in project: URL) throws -> Preview {
        try ProjectFileAccess.withRoot(project) { folder in
            let sourceAvailable = hasSource(in: folder)
            let entries = Dialect.allCases.map { dialect in
                let exists = ProjectFileAccess.metadata(dialect.filename, in: folder) != nil
                return Entry(dialect: dialect, status: exists ? .present : .missing)
            }
            return Preview(sourceAvailable: sourceAvailable, entries: entries)
        }
    }

    @discardableResult
    public static func create(_ dialect: Dialect, in project: URL) throws -> Bool {
        try ProjectFileAccess.withRoot(project) { folder in
            guard hasSource(in: folder) else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            guard ProjectFileAccess.metadata(dialect.filename, in: folder) == nil else { return false }
            return try ProjectFileAccess.create(dialect.filename, data: Data(dialect.contents.utf8), in: folder, mode: 0o644)
        }
    }

    private static func hasSource(in folder: Int32) -> Bool {
        ProjectFileAccess.metadata("AGENTS.md", in: folder).map(ProjectFileAccess.isRegularFile) == true
    }
}
