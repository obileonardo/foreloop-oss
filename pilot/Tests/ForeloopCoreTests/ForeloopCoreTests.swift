import Foundation
import Testing
@testable import ForeloopCore

@Test func defaultSpacesContainAllEightInOrder() {
    let spaces = SpaceDefinition.defaultEight
    #expect(spaces.count == 8)
    #expect(spaces.map(\.slot) == [1, 2, 3, 4, 5, 6, 7, 8])
    #expect(spaces.map(\.id) == [
        "shell", "codex", "antigravity", "claude", "gemini", "mistral", "grok", "openclaw",
    ])
}

@Test func cliResolverFindsExecutableAndHandlesMissing() {
    let found = CLIResolver.resolve(
        candidates: ["vibe", "mistral-vibe"],
        searchPaths: ["/opt/homebrew/bin", "/usr/local/bin"],
        isExecutable: { $0 == "/opt/homebrew/bin/mistral-vibe" }
    )
    #expect(found.isInstalled)
    #expect(found.binaryPath == "/opt/homebrew/bin/mistral-vibe")

    let missing = CLIResolver.resolve(
        candidates: ["grok"],
        searchPaths: ["/opt/homebrew/bin"],
        isExecutable: { _ in false }
    )
    #expect(!missing.isInstalled)
    #expect(missing.binaryPath == nil)
}

@Test func agentLaunchPathFindsTheCLIsNodeUnderTheDocksBarePath() {
    // Opened from the Dock: launchd's PATH, without Homebrew or a version manager.
    let dock = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
    let homebrew = CLIResolver.launchPath(for: "/opt/homebrew/bin/codex", environment: dock, homeDirectory: "/Users/a")
    #expect(homebrew.split(separator: ":").first == "/opt/homebrew/bin")
    #expect(homebrew.split(separator: ":").contains("/Users/a/.local/bin"))

    // A version manager's CLI keeps its own node first; the app's PATH follows, with no folder twice.
    let fnm = CLIResolver.launchPath(for: "/Users/a/.fnm/node-versions/v24/bin/gemini", environment: dock,
                                     homeDirectory: "/Users/a")
    let folders = fnm.split(separator: ":").map(String.init)
    #expect(folders.first == "/Users/a/.fnm/node-versions/v24/bin")
    #expect(Array(folders.dropFirst().prefix(4)) == ["/usr/bin", "/bin", "/usr/sbin", "/sbin"])
    #expect(Set(folders).count == folders.count)
    #expect(folders.contains("/opt/homebrew/bin"))
}

@Test func neutralThemePresetsMeetContrastAndGreyscaleRules() {
    for preset in NeutralThemePreset.allPresets {
        let fgBg = ContrastChecker.contrastRatio(
            foregroundHex: preset.foregroundHex,
            backgroundHex: preset.backgroundHex
        )
        let mutedBg = ContrastChecker.contrastRatio(
            foregroundHex: preset.mutedForegroundHex,
            backgroundHex: preset.backgroundHex
        )
        let fgSurface = ContrastChecker.contrastRatio(
            foregroundHex: preset.foregroundHex,
            backgroundHex: preset.surfaceHex
        )
        #expect((fgBg ?? 0) >= 4.5, "Preset \(preset.id) foreground/background contrast failed")
        #expect((mutedBg ?? 0) >= 4.5, "Preset \(preset.id) muted/background contrast failed")
        #expect((fgSurface ?? 0) >= 4.5, "Preset \(preset.id) foreground/surface contrast failed")

        // Pilot rule: neutrals only (r == g == b) until Stage 04 picks.
        for hex in [preset.backgroundHex, preset.surfaceHex, preset.borderHex, preset.foregroundHex, preset.mutedForegroundHex, preset.cursorHex] + preset.ansiPalette {
            let rgb = ContrastChecker.rgbComponents(from: hex)
            #expect(rgb != nil)
            if let rgb {
                #expect(rgb.r == rgb.g && rgb.g == rgb.b, "Non-neutral hex \(hex) in \(preset.id)")
            }
        }
    }
}

@Test func secretRedactorScrubsKnownTokenFormats() {
    let sample = """
    OPENAI_API_KEY=sk-proj-1234567890abcdefghijklmnop
    GITHUB_TOKEN=gho_1234567890abcdefghij123456
    GOOGLE_KEY=AIzaSyAbCdEfGhIjKlMnOpQrStUvWxYz1234
    XAI_KEY=xai-1234567890abcdefghijklmnop
    Authorization: Bearer supersecretjwtvalue12345
    DATABASE_PASSWORD=my-local-password-99
    """
    let redacted = SafetyGuards.redactSecrets(in: sample)
    #expect(!redacted.contains("sk-proj-1234567890"))
    #expect(!redacted.contains("gho_1234567890"))
    #expect(!redacted.contains("AIzaSyAbCdEf"))
    #expect(!redacted.contains("xai-1234567890"))
    #expect(!redacted.contains("supersecretjwtvalue12345"))
    #expect(!redacted.contains("my-local-password-99"))
}

@Test func excludedFolderGuardBlocksProtectedDirectories() {
    #expect(SafetyGuards.isExcludedPath("/Users/alice/Library/CloudStorage/OneDrive-Contoso.example/Docs"))
    #expect(SafetyGuards.isExcludedPath("/Users/alice/Library/CloudStorage/OneDrive/Docs"))
    #expect(SafetyGuards.isExcludedPath("/Users/alice/Secrets.noindex/keys.env"))
    #expect(SafetyGuards.isExcludedPath("/Users/alice/.ssh/id_ed25519"))
    #expect(SafetyGuards.isExcludedPath("/Users/alice/.gnupg/secring"))
    #expect(SafetyGuards.isExcludedPath("/Users/alice/PrivateVault/notes.md", extraExcludedNames: ["PrivateVault"]))
    #expect(!SafetyGuards.isExcludedPath("/Volumes/External/Projects/Foreloop"))
}

@Test func workspacePresetsHaveReadableTerminalTextAndSelection() {
    for preset in LookPreset.allCases {
        var look = WorkspaceLook(preset)
        #expect(look.contrast >= 4.5)
        #expect(look.selectionContrast >= 4.5)
        look.selectionForeground = look.selectionBackground
        #expect(look.selectionContrast == 1)
        #expect(look.contrast >= 4.5)
    }
}

@Test func workspaceLookPersistsEditsAndRejectsAnInvalidConfig() throws {
    let url = URL.temporaryDirectory.appendingPathComponent("foreloop-look-test-\(UUID()).json")
    defer { try? FileManager.default.removeItem(at: url) }
    var look = WorkspaceLook(.paperStudio)
    look.fontSize = 18
    look.cursor = .bar
    look.icons = .line
    try look.write(to: url)
    #expect(try WorkspaceLook.read(from: url) == look)
    #expect(try WorkspaceLook.read(from: url).layout == nil)

    look.layout = .silo
    try look.write(to: url)
    #expect(try WorkspaceLook.read(from: url) == look)

    look.foreground = "#12 XX34"
    try look.write(to: url)
    #expect(throws: CocoaError.self) { try WorkspaceLook.read(from: url) }
    #expect(WorkspaceLook.normalizedHex(" f2f5fa ") == "#F2F5FA")
}

@Test func privilegePasteApprovalRecognizesSudoAsAWord() {
    #expect(SafetyGuards.requiresPrivilegePasteApproval(" sudo -n true"))
    #expect(SafetyGuards.requiresPrivilegePasteApproval("printf ok; /usr/bin/sudo -n true"))
    #expect(SafetyGuards.requiresPrivilegePasteApproval("printf ok\nsudo -n true"))
    #expect(!SafetyGuards.requiresPrivilegePasteApproval("printf sudoku sudo_hint"))
    #expect(!SafetyGuards.requiresPrivilegePasteApproval("git status"))
}
