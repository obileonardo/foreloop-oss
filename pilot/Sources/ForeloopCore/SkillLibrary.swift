import Foundation

public struct SkillLibrary: Sendable {
    public struct Root: Sendable {
        public let url: URL
        public let label: String
        public let project: String?

        public init(url: URL, label: String, project: String? = nil) {
            self.url = url
            self.label = label
            self.project = project
        }
    }

    public struct Skill: Identifiable, Sendable {
        public let folder: URL
        public let name: String
        public let summary: String?
        public fileprivate(set) var locations: [Location]

        public var id: URL { folder }
        public var source: URL { folder.appendingPathComponent("SKILL.md") }
    }

    public struct Location: Equatable, Identifiable, Sendable {
        public let folder: URL
        public let label: String
        public let project: String?

        public var id: URL { folder }
    }

    public static func providers(at location: Location) -> [String] {
        switch location.label {
        case "Shared": location.project == nil ? ["Codex", "Gemini CLI"] : ["Antigravity", "Codex", "Gemini CLI"]
        case "Gemini configuration": ["Antigravity"]
        case "Codex configuration": ["Codex"]
        case "Claude Code", "Gemini CLI": [location.label]
        default: []
        }
    }

    public static func localRoots(home: URL, projects: [RegisteredProject]) -> [Root] {
        let personal = [
            (".agents/skills", "Shared"),
            (".claude/skills", "Claude Code"),
            (".gemini/skills", "Gemini CLI"),
            (".gemini/config/skills", "Gemini configuration"),
            (".codex/skills", "Codex configuration")
        ].map { Root(url: home.appendingPathComponent($0.0), label: $0.1) }
        return personal + projects.flatMap { project in
            let folder = URL(fileURLWithPath: project.path, isDirectory: true)
            return [("skills", "Project"), (".agents/skills", "Shared"), (".claude/skills", "Claude Code"),
                    (".gemini/skills", "Gemini CLI")].map {
                Root(url: folder.appendingPathComponent($0.0), label: $0.1, project: project.name)
            }
        }
    }

    public static func scan(_ roots: [Root]) throws -> [Skill] {
        var index: [URL: Skill] = [:]
        for root in roots {
            try Task.checkCancellation()
            guard ProjectRegistry.existingFolder(root.url) != nil,
                  let entries = try? FileManager.default.contentsOfDirectory(at: root.url, includingPropertiesForKeys: nil,
                                                                            options: [.skipsHiddenFiles]) else { continue }
            for entry in entries {
                try Task.checkCancellation()
                guard let folder = ProjectRegistry.existingFolder(entry) else { continue }
                let location = Location(folder: entry, label: root.label, project: root.project)
                if index[folder] != nil {
                    if index[folder]?.locations.contains(location) == false { index[folder]?.locations.append(location) }
                } else if let text = try? openMarkdown(in: folder, limit: 16_384) {
                    let fields = readFrontmatter(text)
                    let name = fields["name"].flatMap { $0.isEmpty ? nil : $0 } ?? entry.lastPathComponent
                    index[folder] = Skill(folder: folder, name: name, summary: fields["description"], locations: [location])
                }
            }
        }
        return index.values.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.folder.path < $1.folder.path : order == .orderedAscending
        }
    }

    public static func markdown(for skill: Skill) throws -> String {
        try openMarkdown(in: skill.folder, limit: 131_072)
    }

    private static func openMarkdown(in folder: URL, limit: Int) throws -> String {
        try ProjectFileAccess.withRoot(folder) { directory in
            guard let data = try ProjectFileAccess.read("SKILL.md", in: directory, maxBytes: limit, allowPrefix: true),
                  !data.contains(0) else { throw CocoaError(.fileReadCorruptFile) }
            return SafetyGuards.redactSecrets(in: String(decoding: data, as: UTF8.self))
        }
    }

    private static func readFrontmatter(_ markdown: String) -> [String: String] {
        let lines = markdown.split(whereSeparator: \.isNewline)
        guard lines.first == "---" else { return [:] }
        var fields: [String: String] = [:]
        for line in lines.dropFirst() {
            if line == "---" { break }
            let pair = line.split(separator: ":", maxSplits: 1)
            guard pair.count == 2, pair[0] == "name" || pair[0] == "description" else { continue }
            let value = pair[1].trimmingCharacters(in: .whitespaces)
            if [">", "|", ">-", "|-", ">+", "|+"].contains(value) { continue }
            if let first = value.first, first == value.last, first == "'" || first == "\"" {
                fields[String(pair[0])] = String(value.dropFirst().dropLast())
            } else {
                fields[String(pair[0])] = value
            }
        }
        return fields
    }
}
