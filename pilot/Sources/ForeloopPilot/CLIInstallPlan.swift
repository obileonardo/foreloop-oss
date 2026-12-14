import ForeloopCore
import Foundation

/// One install command for an agent CLI, shown in full before the person approves it.
/// Each command matches the maker's own install guide (checked 6 Dec 2026), linked from `guide`.
struct CLIInstallPlan {
    let platform: String
    let command: String
    var spaceID: String? = nil
    /// The command the install provides, for example `vibe`.
    var binary: String? = nil
    /// Where the command comes from, in a few words.
    var source: String? = nil
    var guide: URL? = nil

    static func guide(for id: String) -> URL? {
        let links = [
            "codex": "https://github.com/openai/codex#quickstart",
            "claude": "https://code.claude.com/docs/en/overview",
            "gemini": "https://geminicli.com/docs/get-started/installation/",
            "antigravity": "https://antigravity.google/docs/getting-started/?tab=cli",
            "mistral": "https://docs.mistral.ai/vibe/code/cli",
            "grok": "https://docs.grok.com/build/overview",
            "openclaw": "https://docs.openclaw.ai/install"
        ]
        return links[id].flatMap(URL.init(string:))
    }

    static func available(for definition: SpaceDefinition, resolve: (String) -> String? = Self.resolve) -> Self? {
        func package(_ binary: String, _ args: [String], source: String) -> Self? {
            resolve(binary).map { plan(definition, command: ([$0] + args).map(shellWord).joined(separator: " "), source: source) }
        }
        func script(_ url: String, shell: String = "/bin/bash", arguments: String = "", source: String) -> Self {
            plan(definition, command: "/usr/bin/curl -fsSL \(url) | \(shell)\(arguments)", source: source)
        }
        switch definition.id {
        case "codex":
            return package("brew", ["install", "--cask", "codex"], source: "Homebrew cask codex")
                ?? package("npm", ["install", "-g", "@openai/codex"], source: "npm package @openai/codex")
                ?? script("https://chatgpt.com/codex/install.sh", shell: "/bin/sh", source: "OpenAI install script")
        case "claude":
            // Anthropic recommends the native installer; it updates itself.
            return script("https://claude.ai/install.sh", source: "Anthropic install script")
        case "gemini":
            return package("brew", ["install", "gemini-cli"], source: "Homebrew formula gemini-cli")
                ?? package("npm", ["install", "-g", "@google/gemini-cli"], source: "npm package @google/gemini-cli")
        case "antigravity":
            return script("https://antigravity.google/cli/install.sh", source: "Google Antigravity install script")
        case "mistral":
            return package("uv", ["tool", "install", "--python", "3.14", "mistral-vibe"], source: "PyPI package mistral-vibe, through uv")
                ?? script("https://mistral.ai/vibe/install.sh", source: "Mistral install script, which also installs uv")
        case "grok":
            return script("https://x.ai/cli/unified/install.sh", source: "xAI install script")
        case "openclaw":
            // --allow-scripts needs npm 11.16 or later; the script needs no npm and skips onboarding.
            return package("npm", ["install", "-g", "openclaw@latest", "--allow-scripts=openclaw"], source: "npm package openclaw")
                ?? script("https://openclaw.ai/install.sh", arguments: " -s -- --no-onboard", source: "OpenClaw install script")
        default:
            return nil
        }
    }

    private static func plan(_ definition: SpaceDefinition, command: String, source: String) -> Self {
        Self(platform: definition.cliName, command: command, spaceID: definition.id, binary: definition.commandName,
             source: source, guide: guide(for: definition.id))
    }

    private static func resolve(_ binary: String) -> String? {
        CLIResolver.resolve(candidates: [binary]).binaryPath
    }

    /// A shell word, quoted only when it needs to be, so the confirmation reads like the guide.
    static func shellWord(_ value: String) -> String {
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789@%+=:,./_-")
        if !value.isEmpty, value.unicodeScalars.allSatisfy(plain.contains) { return value }
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// The command as Foreloop runs it: the approved command under `pipefail`, then its exit status written to `marker`.
    /// The wrapper itself exits 0 and never in under 250 ms: the status travels through the marker. Foreloop turns off
    /// the engine's failed-launch notice (#28), and the pause keeps the wrapper clear of it under any engine default.
    /// `path` is where Foreloop looks for CLIs, so tools such as npm find their runtime when Foreloop was opened from Finder.
    func runnable(marker: URL, path: String = CLIResolver.defaultSearchPaths().joined(separator: ":")) -> String {
        let script = """
        export PATH=\(Self.shellWord(path))
        printf '\\nForeloop is running the install command you approved:\\n%s\\n\\n' \(Self.shellWord(command))
        set -o pipefail
        \(command)
        foreloop_status=$?
        printf '%s' "$foreloop_status" > \(Self.shellWord(marker.path))
        if [ "$foreloop_status" -eq 0 ]; then printf '\\nThe install command finished.\\n'; \
        else printf '\\nThe install command exited with status %s.\\n' "$foreloop_status"; fi
        /bin/sleep 0.3
        exit 0
        """
        return "/bin/bash -c " + Self.shellWord(script)
    }
}
