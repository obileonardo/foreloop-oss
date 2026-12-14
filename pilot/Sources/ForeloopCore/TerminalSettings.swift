import Foundation

public struct ShellProfile: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var name = ""
    public var shell = "/bin/zsh"
    public var workingDirectory = ""
    public var environment: [String: String] = [:]
    public var startupCommand = ""

    public init() {}

    public func validated() throws -> Self {
        var profile = self
        profile.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !profile.name.isEmpty else { throw ValidationError.missingName }
        let executable = URL(fileURLWithPath: shell).resolvingSymlinksInPath()
        guard shell.hasPrefix("/"), !SafetyGuards.isExcludedPath(shell), !SafetyGuards.isExcludedPath(executable.path),
              (try? executable.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              FileManager.default.isExecutableFile(atPath: executable.path) else { throw ValidationError.invalidShell }
        if !workingDirectory.isEmpty {
            guard workingDirectory.hasPrefix("/"),
                  let folder = ProjectRegistry.existingFolder(URL(fileURLWithPath: workingDirectory)) else {
                throw ValidationError.invalidFolder
            }
            profile.workingDirectory = folder.path
        }
        for (name, value) in environment {
            guard name.range(of: #"^[A-Za-z_][A-Za-z_0-9]*$"#, options: .regularExpression) != nil,
                  !name.hasPrefix("FORELOOP_"), !value.contains("\0"), !value.contains(where: \.isNewline) else {
                throw ValidationError.invalidEnvironment
            }
            guard SafetyGuards.redactSecrets(in: "\(name)=\(value)") == "\(name)=\(value)" else {
                throw ValidationError.containsSecret
            }
        }
        guard !startupCommand.contains("\0"), SafetyGuards.redactSecrets(in: startupCommand) == startupCommand else {
            throw ValidationError.containsSecret
        }
        return profile
    }

    public static func parseEnvironment(_ text: String) throws -> [String: String] {
        var values: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            guard let separator = line.firstIndex(of: "=") else { throw ValidationError.invalidEnvironment }
            let name = String(line[..<separator]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, values[name] == nil else { throw ValidationError.invalidEnvironment }
            values[name] = String(line[line.index(after: separator)...])
        }
        return values
    }

    public enum ValidationError: LocalizedError {
        case missingName, invalidShell, invalidFolder, invalidEnvironment, containsSecret

        public var errorDescription: String? {
            switch self {
            case .missingName: "Enter a profile name."
            case .invalidShell: "Choose an executable shell using its absolute path."
            case .invalidFolder: "Choose an available working directory."
            case .invalidEnvironment: "Use one unique NAME=value per line. FORELOOP_ names are reserved."
            case .containsSecret: "Keep credentials in Keychain and reference them from your shell."
            }
        }
    }
}

public enum WorkspaceMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case studio, classic, focus

    public var id: Self { self }
    public var name: String { rawValue.capitalized }
}

public enum SessionSummaryProvider: String, CaseIterable, Sendable {
    case local = "On this Mac", codex = "Codex plan", claude = "Claude plan"
}

/// A single saved choice prevents an incomplete preference from authorizing a provider turn.
public enum SessionSummaryMode: String, Codable, CaseIterable, Sendable {
    case ask, onDevice, agentPlan, off

    public func automaticProvider(for spaceID: String) -> SessionSummaryProvider? {
        switch self {
        case .ask, .off: nil
        case .onDevice: .local
        case .agentPlan:
            switch spaceID {
            case "codex": .codex
            case "claude": .claude
            default: nil
            }
        }
    }
}

public struct TerminalSettings: Codable, Equatable, Sendable {
    public var copyOnSelect = true
    /// Older settings have no saved choice. Showing the action never requires clipboard access.
    public var quoteOnSelect: Bool?
    public var showsQuoteOnSelect: Bool { quoteOnSelect != false }
    public var trackProjectTasks: Bool?
    public var automaticCheckpoints: Bool?
    public var tracksTasks: Bool { trackProjectTasks != false }
    public var keepsCheckpoints: Bool { automaticCheckpoints != false }
    public var recordShellHistory: Bool?
    public var captureCommandOutput: Bool?
    public var profiles: [ShellProfile] = []
    public var shortcuts: [String: TerminalShortcut]?
    public var followSystemAppearance: Bool?
    public var lightLook: WorkspaceLook?
    public var darkLook: WorkspaceLook?
    public var customSpaces: [CustomSpace]?
    /// Space IDs in the Space bar, in order. `nil` until the person first changes the bar (see `SpaceBar`).
    public var spaceBar: [String]?
    public var spacePair: SpacePair?
    public var workspaceMode: WorkspaceMode?
    public var globalRulesOverride: String?
    public var notifyOnLongCommands: Bool?
    public var notifyOnClaudeTurns: Bool?
    public var notifyOnAgentAttention: Bool?
    public var longCommandSeconds: Int?
    public var restoreShellWorkspace: Bool?
    public var restoresWorkspace: Bool { restoreShellWorkspace != false }
    public var retainShellOutput: Bool?
    public var retainsShellOutput: Bool {
        restoresWorkspace && captureCommandOutput == true && retainShellOutput == true
    }
    public var confirmQuitWithSessions: Bool?
    public var sessionSummaryMode: SessionSummaryMode?
    public var usageWarningPercent: Int?
    /// Claude Code's "Usage and context meters". `nil`, no choice saved yet, means on.
    public var claudeMeters: Bool?
    /// Antigravity's "Usage and context meters". `nil`, no choice saved yet, means on.
    public var antigravityMeters: Bool?
    /// "Show when a Space needs you": a Space tab out of sight pulses when its agent needs an approval, asks a question
    /// or finishes (D-046). `nil`, no choice saved yet, means on.
    public var spaceAttention: Bool?
    /// "Screen glow" in Severance, in percent: the phosphor bloom and scanlines on the CRT (#94). `nil`, no choice saved
    /// yet, means 100, as the show draws it. Increase Contrast and Reduce Transparency turn the glow off whatever it is.
    public var severanceGlow: Int?
    public var globalQuickTerminal: Bool?
    public var setupCompleted: Bool?
    public var codexMCPKeychain: Bool?
    public var excludedCodexMCPServers: [String]?

    public init() {}

    public mutating func saveProfile(_ profile: ShellProfile) throws {
        let profile = try profile.validated()
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index] = profile
        } else {
            profiles.append(profile)
        }
    }

    public static func read(from url: URL) throws -> Self {
        let settings = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        let spaces = settings.customSpaces ?? []
        guard Set(settings.profiles.map(\.id)).count == settings.profiles.count,
              Set(spaces.map(\.id)).count == spaces.count, spaces.allSatisfy(\.hasValidConfiguration),
              settings.spaceBar.map(SpaceBar.isValidSaved) != false,
              settings.globalRulesOverride.map({ $0.utf8.count <= 32_768 && !$0.contains("\0") }) != false,
              settings.longCommandSeconds.map({ (5...120).contains($0) }) != false,
              settings.usageWarningPercent.map({ (5...100).contains($0) }) != false,
              settings.severanceGlow.map({ (0...100).contains($0) }) != false,
              settings.excludedCodexMCPServers.map({ $0.count <= 100 && $0.allSatisfy(MCPInventory.isCodexOverrideName) }) != false,
              settings.lightLook.map({ $0.isValid && !$0.preset.isDark }) != false,
              settings.darkLook.map({ $0.isValid && $0.preset.isDark }) != false else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return settings
    }

    public func write(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
