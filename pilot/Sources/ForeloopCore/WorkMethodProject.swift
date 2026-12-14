import Foundation

public enum WorkMethodProject {
    public enum Size: String, CaseIterable, Identifiable, Sendable {
        case tiny, small, medium, large, critical
        public var id: Self { self }
        public var title: String { rawValue.capitalized }
    }

    public struct Draft: Sendable {
        public var name = ""
        public var size: Size = .small
        public var what = ""
        public var outcome = ""
        public var rules = ""

        public init() {}
    }

    public struct Plan: Sendable {
        public struct Document: Identifiable, Sendable {
            public let path: String
            public let text: String
            public var id: String { path }
        }

        public let name: String
        public let size: Size
        public let documents: [Document]
    }

    public struct Seat: Identifiable, Sendable {
        public let id: String
        public let name: String
        public let instructions: String

        public var draft: AgentProfile {
            var profile = AgentProfile()
            profile.name = name
            profile.role = name
            profile.instructions = instructions
            if id.contains("review") || id.hasPrefix("qa-") { profile.avatar = .review }
            if id.hasPrefix("release-") { profile.avatar = .release }
            return profile
        }
    }

    public enum TemplateError: Error, Equatable { case invalidName, unavailableTemplates, existingFolder }

    private struct Manifest: Decodable {
        struct Stage: Decodable {
            let id: String
            let sizes: [String]
        }
        let sizes: [String]
        let stages: [Stage]
        let files: [String: String]
        let conditional: [String: String]
    }

    public static func profileRules(in templates: URL) throws -> String {
        let directory = templates.appendingPathComponent("profile", isDirectory: true)
        return try ProjectFileAccess.withRoot(directory) { folder in
            guard let data = try ProjectFileAccess.read("always.md", in: folder, maxBytes: 32_768),
                  let rules = String(data: data, encoding: .utf8), !rules.contains("\0") else {
                throw TemplateError.unavailableTemplates
            }
            return clean(rules, limit: 32_768)
        }
    }

    public static func seats(in templates: URL) throws -> [Seat] {
        let directory = templates.appendingPathComponent("core/seats", isDirectory: true)
        let names = ["product-lead", "reviewer", "licensing-reviewer", "qa-engineer", "frontend-engineer", "release-engineer"]
        return try ProjectFileAccess.withRoot(directory) { folder in
            try names.compactMap { id in
                guard let bytes = try ProjectFileAccess.read(id + ".md", in: folder, maxBytes: 32_768),
                      let text = String(data: bytes, encoding: .utf8),
                      let first = text.split(whereSeparator: \.isNewline).first, first.hasPrefix("# ") else { return nil }
                let name = clean(String(first.dropFirst(2)), limit: 128)
                return Seat(id: id, name: name, instructions: clean(text, limit: 32_768))
            }
        }
    }

    public static func prepare(_ draft: Draft, templates directory: URL, now: Date = .now) throws -> Plan {
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let controls = CharacterSet.controlCharacters
        guard !name.isEmpty, name.utf8.count <= 160, !name.hasPrefix("."), !name.contains("/"), !name.contains(":"),
              !name.unicodeScalars.contains(where: controls.contains), !SafetyGuards.isExcludedPath("/" + name),
              SafetyGuards.redactSecrets(in: name) == name else {
            throw TemplateError.invalidName
        }

        let core = directory.appendingPathComponent("core", isDirectory: true)
        let manifest = try ProjectFileAccess.withRoot(core) { folder in
            guard let data = try ProjectFileAccess.read("stages.json", in: folder, maxBytes: 65_536) else {
                throw TemplateError.unavailableTemplates
            }
            return try JSONDecoder().decode(Manifest.self, from: data)
        }
        guard let size = manifest.sizes.firstIndex(of: draft.size.rawValue) else { throw TemplateError.unavailableTemplates }
        let stages = manifest.stages.map { stage in
            let label = stage.id.split(separator: "-", maxSplits: 1)
            let included = stage.sizes.contains(draft.size.rawValue)
            let conditional = manifest.conditional[stage.id]?.hasPrefix(draft.size.rawValue) == true
            let required = included ? (conditional ? "if needed" : "yes") : "no"
            let state = included ? "not started" : "skipped"
            return "| \(label.first ?? "") | \(label.last ?? "") | \(required) | \(state) |"
        }.joined(separator: "\n")
        let date = now.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "en_GB")))
        let values = [
            "name": clean(name), "size": draft.size.rawValue, "what": clean(draft.what), "outcome": clean(draft.outcome),
            "date": date, "packs": "(none yet)", "stage_rows": stages, "agent": "the agent", "person": "the owner",
            "agents": "one session", "money": "none", "rules": clean(draft.rules, limit: 32_768),
            "read_more": draft.size == .tiny || draft.size == .small ? "" : ", `docs/DECISIONS.md` and `AGENTS.md`"
        ]
        let documents = try ProjectFileAccess.withRoot(core.appendingPathComponent("templates", isDirectory: true)) { folder in
            try manifest.files.keys.sorted().compactMap { path -> Plan.Document? in
                guard let threshold = manifest.files[path].flatMap({ manifest.sizes.firstIndex(of: $0) }),
                      threshold <= size else { return nil }
                guard path.range(of: #"^(?:docs/)?[A-Za-z0-9_-]+\.md$"#, options: .regularExpression) != nil,
                      let basename = path.split(separator: "/").last,
                      let data = try ProjectFileAccess.read(String(basename), in: folder, maxBytes: 65_536),
                      let template = String(data: data, encoding: .utf8) else { throw TemplateError.unavailableTemplates }
                return Plan.Document(path: path, text: fill(template, values: values))
            }
        }
        guard documents.contains(where: { $0.path == "PROJECT.md" }) else { throw TemplateError.unavailableTemplates }
        return Plan(name: name, size: draft.size, documents: documents)
    }

    public static func create(_ plan: Plan, in parent: URL) throws -> URL {
        do {
            return try ProjectFileAccess.publishFolder(named: plan.name, in: parent) { stage in
                for doc in plan.documents {
                    let file = stage.appendingPathComponent(doc.path)
                    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try Data(doc.text.utf8).write(to: file, options: .withoutOverwriting)
                }
            }
        } catch let error as CocoaError where error.code == .fileWriteFileExists {
            throw TemplateError.existingFolder
        }
    }

    private static func fill(_ template: String, values: [String: String]) -> String {
        let expression = try? NSRegularExpression(pattern: #"\{\{(\w+)\}\}"#)
        let range = NSRange(template.startIndex..., in: template)
        var result = template
        for match in (expression?.matches(in: template, range: range) ?? []).reversed() {
            guard let key = Range(match.range(at: 1), in: template), let range = Range(match.range, in: result) else { continue }
            let field = String(template[key])
            let value = values[field].flatMap { $0.isEmpty && field != "read_more" ? nil : $0 }
            result.replaceSubrange(range, with: value ?? "(to fill)")
        }
        return result.replacingOccurrences(of: "\u{2014}", with: "-")
    }

    private static func clean(_ text: String, limit: Int = 4_096) -> String {
        let content = String(text.prefix(limit).unicodeScalars.filter {
            $0 == "\n" || $0 == "\t" || !CharacterSet.controlCharacters.contains($0)
        })
        return SafetyGuards.redactSecrets(in: content).replacingOccurrences(of: "\u{2014}", with: "-")
    }
}
