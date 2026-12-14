import Foundation

public enum WorkspaceSearch {
    public enum Source: String, CaseIterable, Hashable, Sendable {
        case history = "Shell History"
        case transcript = "Transcripts"
        case memory = "Memory"
        case file = "Files"
    }

    public struct Match: Identifiable, Sendable {
        public let id: String
        public let source: Source
        public let title: String
        public let projectPath: String
        public let text: String
        public let file: ProjectFiles.Entry?
    }

    public struct Results: Sendable {
        public fileprivate(set) var matches: [Match] = []
        public fileprivate(set) var unavailable: Set<Source> = []
        public fileprivate(set) var limited = false

        public init() {}
    }

    @concurrent
    public static func find(_ query: String, projects: [RegisteredProject], history: URL?,
                            historyProject: String? = nil) async throws -> Results {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return Results() }
        let limit = 40
        var results = Results()
        if let history {
            do {
                let commands = try await ShellHistory.search(in: history, query: query, project: historyProject, limit: limit + 1)
                results.limited = commands.count > limit
                results.matches = commands.prefix(limit).compactMap { entry in
                    guard SafetyGuards.redactSecrets(in: entry.command) == entry.command else { return nil }
                    return Match(id: "history:" + entry.id.uuidString, source: .history, title: entry.command,
                          projectPath: entry.project, text: entry.command, file: nil)
                }
            } catch {
                try Task.checkCancellation()
                results.unavailable.insert(.history)
            }
        }

        var transcripts: [Match] = []
        var notes: [Match] = []
        var files: [Match] = []
        var remainingFolders = 4_000
        var remainingBytes = 16 * 1_024 * 1_024
        let projectRoots = Set(projects.map(\.path))
        let generatedFolders: Set<String> = ["build", "node_modules", "deriveddata", "dist", "target", "exports"]
        for project in projects {
            try Task.checkCancellation()
            let root = URL(fileURLWithPath: project.path, isDirectory: true)
            if transcripts.count < limit {
                do {
                    for session in try ProjectTranscripts.sessions(in: root) {
                        try Task.checkCancellation()
                        let title = SafetyGuards.redactSecrets(in: session.title)
                        let body = SafetyGuards.redactSecrets(in: session.text)
                        guard title.localizedStandardContains(query) || body.localizedStandardContains(query) else { continue }
                        transcripts.append(Match(id: "transcript:" + session.id.uuidString + project.path, source: .transcript,
                                                 title: title, projectPath: project.path,
                                                 text: excerpt(body, query: query), file: nil))
                        if transcripts.count == limit { results.limited = true; break }
                    }
                } catch {
                    try Task.checkCancellation()
                    results.unavailable.insert(.transcript)
                }
            }
            if notes.count < limit {
                do {
                    for note in try ProjectMemory.notes(in: root) {
                        try Task.checkCancellation()
                        guard note.title.localizedStandardContains(query) || note.markdown.localizedStandardContains(query) else { continue }
                        notes.append(Match(id: "memory:" + root.appendingPathComponent(note.relativePath).path, source: .memory, title: note.title,
                                           projectPath: project.path, text: excerpt(note.markdown, query: query), file: nil))
                        if notes.count == limit { results.limited = true; break }
                    }
                } catch {
                    try Task.checkCancellation()
                    results.unavailable.insert(.memory)
                }
            }
            if files.count < limit, remainingFolders > 0 {
                do {
                    let tree = try ProjectFiles(project: project)
                    var folders = [""]
                    while let folder = folders.popLast(), remainingFolders > 0, files.count < limit {
                        try Task.checkCancellation()
                        remainingFolders -= 1
                        let children: [ProjectFiles.Entry]
                        do { children = try tree.children(in: folder) }
                        catch {
                            results.unavailable.insert(.file)
                            continue
                        }
                        for entry in children {
                            try Task.checkCancellation()
                            if entry.isDirectory {
                                if !generatedFolders.contains(entry.name.lowercased()) && !projectRoots.contains(entry.url.path) {
                                    folders.append(entry.relativePath)
                                }
                                continue
                            }
                            let text: String
                            if entry.relativePath.localizedStandardContains(query) {
                                text = entry.relativePath
                            } else {
                                guard let contents = try? tree.searchContents(of: entry, remaining: &remainingBytes),
                                      contents.localizedStandardContains(query) else { continue }
                                let safe = SafetyGuards.redactSecrets(in: contents)
                                guard let range = safe.localizedStandardRange(of: query) else { continue }
                                let line = 1 + safe[..<range.lowerBound].count(where: \.isNewline)
                                text = "\(entry.relativePath):\(line)\n\n" + excerpt(safe, query: query)
                            }
                            files.append(Match(id: "file:" + entry.url.path, source: .file, title: entry.name,
                                               projectPath: project.path, text: text, file: entry))
                            if files.count == limit { break }
                        }
                    }
                    if remainingFolders == 0 || remainingBytes == 0 || files.count == limit { results.limited = true }
                } catch {
                    try Task.checkCancellation()
                    results.unavailable.insert(.file)
                }
            }
        }
        results.matches += transcripts + notes + files
        return results
    }

    private static func excerpt(_ text: String, query: String) -> String {
        guard let match = text.localizedStandardRange(of: query) else { return String(text.prefix(1_200)) }
        let start = text.index(match.lowerBound, offsetBy: -400, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(match.upperBound, offsetBy: 800, limitedBy: text.endIndex) ?? text.endIndex
        return (start == text.startIndex ? "" : "…") + text[start..<end] + (end == text.endIndex ? "" : "…")
    }
}
