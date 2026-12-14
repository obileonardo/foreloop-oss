import Foundation

public struct SpaceDefinition: Identifiable, Hashable, Sendable {
    public let id: String
    public let slot: Int
    public let name: String
    public let shortLabel: String
    public let binaryCandidates: [String]
    public let launchArguments: [String]
    public let usageHint: String
    public let installHint: String
    /// What the agent is, in one line, for the Explore agents panel and the not-installed card.
    public let summary: String
    /// The CLI's product name, as its maker writes it.
    public let cliName: String

    public init(
        id: String,
        slot: Int,
        name: String,
        shortLabel: String,
        binaryCandidates: [String],
        launchArguments: [String] = [],
        usageHint: String,
        installHint: String,
        summary: String = "",
        cliName: String? = nil
    ) {
        self.id = id
        self.slot = slot
        self.name = name
        self.shortLabel = shortLabel
        self.binaryCandidates = binaryCandidates
        self.launchArguments = launchArguments
        self.usageHint = usageHint
        self.installHint = installHint
        self.summary = summary
        self.cliName = cliName ?? name
    }

    /// The command the Space runs, as typed in a shell.
    public var commandName: String {
        binaryCandidates.first.map { ($0 as NSString).lastPathComponent } ?? name
    }

    /// The launched CLI can read a local clipboard image when it receives Control-V in its composer.
    public var hasNativeClipboardImagePaste: Bool {
        switch id {
        case "codex", "antigravity", "claude", "gemini", "mistral", "grok": true
        default: false
        }
    }

    public static let defaultEight: [SpaceDefinition] = [
        SpaceDefinition(
            id: "shell",
            slot: 1,
            name: "Shell",
            shortLabel: "SH",
            binaryCandidates: ["zsh"],
            launchArguments: ["-l"],
            usageHint: "Local shell",
            installHint: "Built into macOS (/bin/zsh)",
            summary: "Your login shell, always in the bar",
            cliName: "zsh"
        ),
        SpaceDefinition(
            id: "codex",
            slot: 2,
            name: "Codex",
            shortLabel: "CX",
            binaryCandidates: ["codex"],
            usageHint: "/status",
            installHint: "brew install --cask codex or npm install -g @openai/codex",
            summary: "OpenAI’s coding agent for the terminal",
            cliName: "Codex CLI"
        ),
        SpaceDefinition(
            id: "antigravity",
            slot: 3,
            name: "Antigravity",
            shortLabel: "AG",
            binaryCandidates: ["agy"],
            usageHint: "Session meter",
            installHint: "Install the Antigravity CLI (agy)",
            summary: "Google’s coding agent CLI from Antigravity",
            cliName: "Antigravity CLI"
        ),
        SpaceDefinition(
            id: "claude",
            slot: 4,
            name: "Claude",
            shortLabel: "CL",
            binaryCandidates: ["claude"],
            usageHint: "/usage",
            installHint: "Install Claude Code from claude.ai/code",
            summary: "Anthropic’s coding agent for the terminal",
            cliName: "Claude Code"
        ),
        SpaceDefinition(
            id: "gemini",
            slot: 5,
            name: "Gemini",
            shortLabel: "GM",
            binaryCandidates: ["gemini"],
            usageHint: "/stats",
            installHint: "brew install gemini-cli or npm install -g @google/gemini-cli",
            summary: "Google’s Gemini CLI. Free and Google One accounts now use Antigravity",
            cliName: "Gemini CLI"
        ),
        SpaceDefinition(
            id: "mistral",
            slot: 6,
            name: "Mistral",
            shortLabel: "MV",
            binaryCandidates: ["vibe", "mistral-vibe"],
            usageHint: "Local or API",
            installHint: "Install Mistral Vibe CLI (vibe)",
            summary: "Mistral’s coding agent for the terminal",
            cliName: "Mistral Vibe"
        ),
        SpaceDefinition(
            id: "grok",
            slot: 7,
            name: "Grok",
            shortLabel: "GK",
            binaryCandidates: ["grok"],
            usageHint: "/usage, /context",
            installHint: "Install Grok CLI (grok)",
            summary: "xAI’s coding agent for the terminal",
            cliName: "Grok CLI"
        ),
        SpaceDefinition(
            id: "openclaw",
            slot: 8,
            name: "OpenClaw",
            shortLabel: "OC",
            binaryCandidates: ["openclaw"],
            usageHint: "Gateway status",
            installHint: "Install OpenClaw local gateway (openclaw)",
            summary: "A local gateway that runs agents from your chat apps",
            cliName: "OpenClaw"
        ),
    ]
}

public struct CLIResolution: Hashable, Sendable {
    public let binaryPath: String?

    public var isInstalled: Bool {
        binaryPath != nil
    }

    public init(binaryPath: String?) {
        self.binaryPath = binaryPath
    }
}

public enum CLIResolver {
    public static func defaultSearchPaths(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: String = NSHomeDirectory()
    ) -> [String] {
        var paths: [String] = []
        if let envPath = environment["PATH"] {
            paths.append(contentsOf: envPath.split(separator: ":").map(String.init))
        }
        let standardPaths = [
            "\(homeDirectory)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
        ]
        for candidate in standardPaths where !paths.contains(candidate) {
            paths.append(candidate)
        }
        return paths
    }

    /// The PATH an agent CLI runs with: the CLI's own folder first, so an npm CLI's `#!/usr/bin/env node` finds the
    /// node that installed it (Homebrew, fnm and nvm alike), then the folders Foreloop searches. An app opened from
    /// the Dock or Finder gets launchd's bare PATH, where that node is missing (#28).
    public static func launchPath(
        for binaryPath: String,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: String = NSHomeDirectory()
    ) -> String {
        let folder = (binaryPath as NSString).deletingLastPathComponent
        var paths = folder.hasPrefix("/") ? [folder] : []
        for path in defaultSearchPaths(environment: environment, homeDirectory: homeDirectory) where !paths.contains(path) {
            paths.append(path)
        }
        return paths.joined(separator: ":")
    }

    public static func resolve(
        candidates: [String],
        searchPaths: [String] = defaultSearchPaths(),
        isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> CLIResolution {
        for binary in candidates {
            if binary.hasPrefix("/"), isExecutable(binary) {
                return CLIResolution(binaryPath: binary)
            }
            for dir in searchPaths {
                let full = (dir as NSString).appendingPathComponent(binary)
                if isExecutable(full) {
                    return CLIResolution(binaryPath: full)
                }
            }
        }
        return CLIResolution(binaryPath: nil)
    }
}
