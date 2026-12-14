import ForeloopCore
import Foundation
import Testing

@Test func mcpInventoryReadsProviderMetadataWithoutKeepingCredentialsOrArguments() throws {
    let home = URL.temporaryDirectory.appendingPathComponent("foreloop-mcp-\(UUID())", isDirectory: true)
    let project = home.appendingPathComponent("project", isDirectory: true)
    for folder in [home.appendingPathComponent(".codex"), home.appendingPathComponent(".gemini"), project] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    defer { try? FileManager.default.removeItem(at: home) }
    try #"""
    {"mcpServers":{"docs":{"type":"http","url":"https://docs.example.test/token-path?key=fixture","headers":{"Authorization":"private fixture"}}}}
    """#.write(to: project.appendingPathComponent(".mcp.json"), atomically: true, encoding: .utf8)
    try """
    [mcp_servers.docs]
    url = "https://docs.example.test/local"
    enabled = false
    enabled_tools = ["read_docs"]
    """.write(to: home.appendingPathComponent(".codex/config.toml"), atomically: true, encoding: .utf8)
    try #"""
    {"mcp":{"excluded":["figures"]},"mcpServers":{"figures":{"command":"python","args":["fixture-private-argument"],"includeTools":["find_figures"]}}}
    """#.write(to: home.appendingPathComponent(".gemini/settings.json"), atomically: true, encoding: .utf8)
    var registry = ProjectRegistry()
    let registration = registry.register(project)
    let entry = try #require(registration)
    let result = MCPInventory.read(home: home, project: entry)
    #expect(result.count == 3)
    let claude = try #require(result.first { $0.platform == .claude })
    #expect(claude.scope == "Project" && claude.host == "docs.example.test" && claude.transport == .remote)
    let codex = try #require(result.first { $0.platform == .codex })
    #expect(codex.disabled && codex.allowedTools == ["read_docs"])
    let gemini = try #require(result.first { $0.platform == .gemini })
    #expect(gemini.disabled && gemini.host == nil && gemini.allowedTools == ["find_figures"] && gemini.transport == .stdio)
}
