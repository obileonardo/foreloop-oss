import ForeloopCore
import Foundation

struct MCPLoginPlan: Sendable {
    static let keychainSetting = "mcp_oauth_credentials_store=\"keyring\""

    let entry: MCPInventory.Entry
    let binary: String
    let projectPath: String
    var arguments: [String] { ["mcp", "login", "-c", Self.keychainSetting, entry.name] }
    var command: String { "cd " + Self.quote(projectPath) + " && " + ([binary] + arguments).map(Self.quote).joined(separator: " ") }

    init?(entry: MCPInventory.Entry, binary: String, projectPath: String) {
        guard entry.platform == .codex, entry.transport == .remote, !entry.disabled, entry.host != nil,
              MCPInventory.isCodexOverrideName(entry.name),
              FileManager.default.isExecutableFile(atPath: binary),
              ProjectRegistry.existingFolder(URL(fileURLWithPath: projectPath)) != nil,
              SafetyGuards.redactSecrets(in: projectPath) == projectPath else { return nil }
        self.entry = entry
        self.binary = binary
        self.projectPath = projectPath
    }

    private static func quote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
