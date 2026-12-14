import Foundation

public enum MCPInventory {
    public enum Platform: String, CaseIterable, Sendable {
        case claude = "Claude"
        case codex = "Codex"
        case gemini = "Gemini"

        public var spaceID: String { rawValue.lowercased() }
    }

    public enum Transport: String, Sendable {
        case stdio = "Local process"
        case remote = "Remote endpoint"
        case unknown = "Unspecified"
    }

    public struct Entry: Identifiable, Equatable, Sendable {
        public let name: String
        public let platform: Platform
        public let scope: String
        public let transport: Transport
        public let disabled: Bool
        public let host: String?
        public let allowedTools: [String]
        public internal(set) var diagnosticEndpoint: URL? = nil
        public var id: String { "\(platform.rawValue)/\(scope)/\(name)" }
    }

    public static func isCodexOverrideName(_ name: String) -> Bool {
        name.range(of: #"^[A-Za-z0-9][A-Za-z0-9_-]{0,100}\z"#, options: .regularExpression) != nil
    }

    public static func read(home: URL, project: RegisteredProject?, codexHome: URL? = nil) -> [Entry] {
        let projectFolder = project.map { URL(fileURLWithPath: $0.path, isDirectory: true) }
        let claude = configuration(home.appendingPathComponent(".claude.json"))
        var entries = jsonEntries(claude?["mcpServers"], platform: .claude, scope: "User")
        entries += geminiEntries(configuration(home.appendingPathComponent(".gemini/settings.json")), scope: "User")
        let codex = codexHome ?? home.appendingPathComponent(".codex", isDirectory: true)
        entries += tomlEntries(data(codex.appendingPathComponent("config.toml")), scope: "User")
        if let projectFolder, let project {
            let projects = claude?["projects"] as? [String: [String: Any]]
            let local = projects?.first { key, _ in
                URL(fileURLWithPath: key).standardizedFileURL.path == project.path
            }?.value
            entries += jsonEntries(local?["mcpServers"], platform: .claude, scope: "Private project")
            let settings = configuration(projectFolder.appendingPathComponent(".claude/settings.json"))
            let disabled = Set(settings?["disabledMcpjsonServers"] as? [String] ?? [])
            let manifest = configuration(projectFolder.appendingPathComponent(".mcp.json"))
            entries += jsonEntries(manifest?["mcpServers"], platform: .claude, scope: "Project", excluded: disabled)
            entries += geminiEntries(configuration(projectFolder.appendingPathComponent(".gemini/settings.json")), scope: "Project")
            entries += tomlEntries(data(projectFolder.appendingPathComponent(".codex/config.toml")), scope: "Project")
        }
        return entries.sorted {
            let byName = $0.name.localizedStandardCompare($1.name)
            return byName == .orderedSame ? $0.id < $1.id : byName == .orderedAscending
        }
    }

    private static func geminiEntries(_ root: [String: Any]?, scope: String) -> [Entry] {
        let rules = root?["mcp"] as? [String: Any]
        return jsonEntries(root?["mcpServers"], platform: .gemini, scope: scope,
                           excluded: Set(rules?["excluded"] as? [String] ?? []))
    }

    private static func jsonEntries(_ servers: Any?, platform: Platform, scope: String, excluded: Set<String> = []) -> [Entry] {
        (servers as? [String: Any] ?? [:]).compactMap { name, definition in
            guard let item = definition as? [String: Any], let name = safeIdentifier(name) else { return nil }
            let endpoint = item["httpUrl"] as? String ?? item["url"] as? String
            let transport: Transport = endpoint != nil ? .remote : (item["command"] is String ? .stdio : .unknown)
            let tools = (item["includeTools"] as? [String] ?? []).compactMap(safeIdentifier)
            return Entry(name: name, platform: platform, scope: scope, transport: transport,
                         disabled: excluded.contains(name) || item["enabled"] as? Bool == false,
                         host: endpoint.flatMap(safeHost), allowedTools: tools,
                         diagnosticEndpoint: endpoint.flatMap(MCPHealth.endpoint))
        }
    }

    private static func tomlEntries(_ bytes: Data?, scope: String) -> [Entry] {
        guard let bytes, let text = String(data: bytes, encoding: .utf8) else { return [] }
        var name: String?
        var fields: [String: String] = [:]
        var entries: [Entry] = []

        func finish() {
            guard let name else { return }
            let endpoint = fields["url"].flatMap { literal -> String? in
                guard let quote = literal.first, quote == "\"" || quote == "'",
                      let end = literal.dropFirst().firstIndex(of: quote) else { return nil }
                let rest = literal[literal.index(after: end)...].trimmingCharacters(in: .whitespaces)
                guard rest.isEmpty || rest.hasPrefix("#") else { return nil }
                return String(literal[literal.index(after: literal.startIndex)..<end])
            }
            let transport: Transport = endpoint != nil ? .remote : (fields["command"] != nil ? .stdio : .unknown)
            let tools = fields["enabled_tools"]?.split(separator: ",").compactMap {
                safeIdentifier($0.trimmingCharacters(in: CharacterSet(charactersIn: "[]\"' ").union(.whitespaces)))
            } ?? []
            entries.append(Entry(name: name, platform: .codex, scope: scope, transport: transport,
                                 disabled: fields["enabled"] == "false", host: endpoint.flatMap(safeHost), allowedTools: tools,
                                 diagnosticEndpoint: endpoint.flatMap(MCPHealth.endpoint)))
        }

        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                finish()
                fields = [:]
                let prefix = "[mcp_servers."
                let table = line.split(separator: "#", maxSplits: 1).first?.trimmingCharacters(in: .whitespaces) ?? ""
                if table.hasPrefix(prefix), table.hasSuffix("]") {
                    let key = String(table.dropFirst(prefix.count).dropLast()).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                    name = safeIdentifier(key)
                } else { name = nil }
                continue
            }
            guard name != nil, !line.hasPrefix("#") else { continue }
            let pair = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard pair.count == 2, ["command", "url", "enabled", "enabled_tools"].contains(pair[0]) else { continue }
            fields[pair[0]] = pair[0] == "url" ? pair[1] : pair[1].split(separator: "#", maxSplits: 1).first?.trimmingCharacters(in: .whitespaces)
        }
        finish()
        return entries
    }

    private static func configuration(_ file: URL) -> [String: Any]? {
        data(file).flatMap { try? ConfigurationJSON.object($0) as? [String: Any] }
    }

    private static func data(_ file: URL) -> Data? {
        let original = file.standardizedFileURL
        let resolved = original.resolvingSymlinksInPath()
        guard !SafetyGuards.isExcludedPath(original.path), !SafetyGuards.isExcludedPath(resolved.path) else { return nil }
        return try? ProjectFileAccess.withRoot(resolved.deletingLastPathComponent()) { folder in
            try ProjectFileAccess.read(resolved.lastPathComponent, in: folder, maxBytes: 2_000_000)
        }
    }

    private static func safeIdentifier(_ input: String) -> String? {
        guard input.range(of: #"^[A-Za-z0-9][A-Za-z0-9_:/-]{0,100}\z"#, options: .regularExpression) != nil,
              SafetyGuards.redactSecrets(in: input) == input else { return nil }
        return input
    }

    private static func safeHost(_ endpoint: String) -> String? {
        guard let url = URL(string: endpoint), ["https", "http"].contains(url.scheme ?? ""),
              let host = url.host, host.utf8.count <= 255,
              SafetyGuards.redactSecrets(in: host) == host else { return nil }
        return host
    }
}
