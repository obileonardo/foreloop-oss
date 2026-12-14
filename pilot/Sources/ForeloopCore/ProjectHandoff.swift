import CryptoKit
import Darwin
import Foundation

public struct ProjectHandoff: Sendable {
    public struct Source: Sendable {
        public let relativePath: String
        public let contents: String
    }

    public struct Opened: Codable, Identifiable, Sendable {
        public let id: UUID
        public let from: String
        public let to: String
        public let date: Date
    }

    public static let defaultContext = ["docs/NOW.md", "PROJECT.md", "docs/DECISIONS.md", "AGENTS.md"]

    public static func contextPaths(from text: String) -> [String] {
        Array(text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.prefix(40))
    }

    public let id: UUID
    public let project: RegisteredProject
    public let from: String
    public let to: String
    public let timestamp: Date
    public let branch: String?
    public let workingTree: String?
    public let globalRules: String
    public let notes: String
    public let pullRequests: String
    public let sources: [Source]
    public let omitted: [String]

    public var markdown: String {
        var text = """
        # \(Self.clean(project.name)) handoff

        \(timestamp.ISO8601Format()) · \(Self.clean(from)) to \(Self.clean(to))
        Project folder: \(Self.clean(project.path))
        Git branch: \(branch.map(Self.clean) ?? "Not available")
        Working tree: \(workingTree.map(Self.clean) ?? "Not available")

        """
        if !notes.isEmpty { text += "\n## Handoff notes\n\n\(notes)\n" }
        if !pullRequests.isEmpty { text += "\n## Open pull requests\n\n\(pullRequests)\n" }
        if !globalRules.isEmpty { text += "\n## Global project rules\n\n\(globalRules)\n" }
        text += fileContext
        if !omitted.isEmpty { text += "\nContext files omitted: \(omitted.map(Self.clean).joined(separator: ", ")).\n" }
        return text + "\n"
    }

    /// The ordered, redacted file section inserted into the handoff.
    public var fileContext: String {
        sources.map { "\n## \(Self.clean($0.relativePath))\n\n\($0.contents)\n" }.joined()
    }

    public static func prepare(project: RegisteredProject, from source: String, to target: String,
                               paths: [String], branch: String?, workingTree: String?, notes: String,
                               globalRules: String = "", pullRequests: String = "",
                               now: Date = .now) throws -> Self {
        guard let folder = ProjectRegistry.existingFolder(URL(fileURLWithPath: project.path)) else {
            throw CocoaError(.fileReadNoPermission)
        }
        var context: [Source] = []
        var omitted: [String] = []
        var remaining = 160_000
        var visited: Set<URL> = []
        for path in paths.prefix(40) {
            let candidates: [String]
            switch path {
            case "docs/NOW.md": candidates = [path, "NOW.md"]
            case "docs/DECISIONS.md": candidates = [path, "DECISIONS.md"]
            default: candidates = [path]
            }
            guard let file = candidates.lazy.compactMap({ contextFile($0, under: folder) }).first else {
                omitted.append(path)
                continue
            }
            guard visited.insert(file).inserted else { continue }
            let isStatus = ["docs/NOW.md", "NOW.md"].contains(path)
            let budget = min(65_536, remaining)
            guard budget > 0,
                  let data = try? read(file, maxBytes: isStatus ? 8_388_608 : budget),
                  let contents = String(data: data, encoding: .utf8), !contents.contains("\0") else {
                omitted.append(path)
                continue
            }
            let redacted = clean(contents)
            let included: String
            if redacted.utf8.count <= budget {
                included = redacted
            } else if isStatus, let excerpt = ProjectStatusExcerpt.make(redacted, budget: budget) {
                included = excerpt
            } else {
                omitted.append(path)
                continue
            }
            remaining -= included.utf8.count
            let relativePath = file.pathComponents.dropFirst(folder.pathComponents.count).joined(separator: "/")
            context.append(Source(relativePath: relativePath, contents: included))
        }
        return Self(id: UUID(), project: project, from: source, to: target, timestamp: now, branch: branch,
                    workingTree: workingTree, globalRules: String(clean(globalRules).prefix(32_768)),
                    notes: String(clean(notes).prefix(16_384)), pullRequests: clean(pullRequests),
                    sources: context, omitted: omitted)
    }

    public func save(in directory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let file = directory.appendingPathComponent(id.uuidString + ".md")
        let data = Data(markdown.utf8)
        if let existing = try Self.read(file, maxBytes: data.count), existing == data { return file }
        let staging = directory.appendingPathComponent(".\(UUID()).draft")
        defer { try? FileManager.default.removeItem(at: staging) }
        try data.write(to: staging, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: staging.path)
        try FileManager.default.moveItem(at: staging, to: file)
        return file
    }

    public func recordOpened(in directory: URL, projectPath: String, at date: Date = .now) throws {
        let record = Opened(id: id, from: Self.clean(from), to: Self.clean(to), date: date)
        let data = try JSONEncoder().encode(record)
        _ = try ProjectFileAccess.withRoot(directory) { folder in
            try ProjectFileAccess.withDirectory("activity", in: folder, create: true) { activity in
                try ProjectFileAccess.withDirectory(Self.activityKey(projectPath), in: activity, create: true) { project in
                    try ProjectFileAccess.create(id.uuidString + ".json", data: data, in: project, mode: 0o600)
                }
            }
        }
    }

    public static func opened(in directory: URL, projectPath: String) throws -> [Opened] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let records: [Opened] = try ProjectFileAccess.withRoot(directory) { folder in
            try ProjectFileAccess.withDirectory("activity", in: folder, create: false) { activity in
                try ProjectFileAccess.withDirectory(activityKey(projectPath), in: activity, create: false) { project in
                    let names = try ProjectFileAccess.names(in: project).compactMap { name -> (String, Int)? in
                        guard name.hasSuffix(".json"), UUID(uuidString: String(name.dropLast(5))) != nil,
                              let info = ProjectFileAccess.metadata(name, in: project), ProjectFileAccess.isRegularFile(info) else { return nil }
                        return (name, info.st_mtimespec.tv_sec)
                    }
                    .sorted { $0.1 > $1.1 }
                    let decoder = JSONDecoder()
                    return names.prefix(150).compactMap { name, _ -> Opened? in
                        guard let data = try? ProjectFileAccess.read(name, in: project, maxBytes: 8_192) else { return nil }
                        return try? decoder.decode(Opened.self, from: data)
                    }
                } ?? []
            } ?? []
        }
        return records.sorted { $0.date > $1.date }
    }

    private static func activityKey(_ projectPath: String) -> String {
        SHA256.hash(data: Data(projectPath.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func contextFile(_ path: String, under folder: URL) -> URL? {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.split(separator: "/").contains(".."),
              !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        let original = folder.appendingPathComponent(path)
        let file = original.resolvingSymlinksInPath()
        guard isAllowed(original), isAllowed(file), file.pathComponents.starts(with: folder.pathComponents),
              (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
        return file
    }

    package static func isAllowed(_ file: URL, allowJSONLines: Bool = false) -> Bool {
        let name = file.lastPathComponent.lowercased()
        let suffix = file.pathExtension.lowercased()
        let sensitive = [".netrc", ".npmrc", ".git-credentials", "credentials.json", "auth.json"]
        return !SafetyGuards.isExcludedPath(file.path) && !name.hasPrefix(".env") && !sensitive.contains(name)
            && !file.pathComponents.contains(where: { $0.lowercased() == ".git" })
            && !["pem", "key", "p12", "pfx", "keystore"].contains(suffix)
            && (allowJSONLines || suffix != "jsonl")
    }

    private static func read(_ file: URL, maxBytes: Int) throws -> Data? {
        guard maxBytes > 0 else { return nil }
        let descriptor = file.withUnsafeFileSystemRepresentation { path in
            path.map { open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) } ?? -1
        }
        guard descriptor >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, ProjectFileAccess.isRegularFile(info), info.st_nlink == 1,
              info.st_size > 0, info.st_size <= maxBytes else { return nil }
        guard let data = try handle.read(upToCount: maxBytes + 1), data.count <= maxBytes else { return nil }
        return data
    }

    private static func clean(_ text: String) -> String {
        SafetyGuards.redactSecrets(in: String(text.unicodeScalars.filter {
            $0 == "\n" || $0 == "\t" || !CharacterSet.controlCharacters.contains($0)
        }))
    }
}
