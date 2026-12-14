import Darwin
import Foundation
import Testing
@testable import ForeloopCore

// The person's own Claude Code status line, shown alongside Foreloop's meters (#61). Every settings file here is a
// fixture in a temporary folder; no real settings file is read or written.

private struct Fixture {
    let root = URL.temporaryDirectory.appending(path: "foreloop-own-status-\(UUID().uuidString)", directoryHint: .isDirectory)
    var home: URL { root.appending(path: "home", directoryHint: .isDirectory) }
    var repository: URL { root.appending(path: "repo", directoryHint: .isDirectory) }
    var project: URL { repository.appending(path: "app", directoryHint: .isDirectory) }
    var config: URL { root.appending(path: "config", directoryHint: .isDirectory) }
    var environment: [String: String] { ["HOME": home.path, "CLAUDE_CONFIG_DIR": config.path] }

    init() throws {
        for folder in [home, project, config] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try FileManager.default.createDirectory(at: repository.appending(path: ".git"), withIntermediateDirectories: true)
    }

    func write(_ json: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: file)
    }

    func line(_ command: String) -> String { #"{"statusLine":{"type":"command","command":"\#(command)"}}"# }

    func resolved(allowSharedProjectSettings: Bool = false) -> ClaudeOwnStatusLine? {
        ClaudeOwnStatusLine.resolve(projectDirectory: project, environment: environment,
                                    allowSharedProjectSettings: allowSharedProjectSettings)
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
}

@Test func ownStatusLineSkipsSharedProjectFileByDefaultAndRespectsPrecedenceWhenTrusted() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    #expect(fixture.resolved() == nil)
    try fixture.write(fixture.line("user-line"), to: fixture.config.appending(path: "settings.json"))
    #expect(fixture.resolved()?.command == "user-line")
    // Untrusted repo-tracked .claude/settings.json is skipped by default; user settings still run.
    try fixture.write(fixture.line("shared-line"), to: fixture.project.appending(path: ".claude/settings.json"))
    #expect(fixture.resolved()?.command == "user-line")
    #expect(fixture.resolved(allowSharedProjectSettings: true)?.command == "shared-line")
    try fixture.write(fixture.line("launch-local-line"), to: fixture.project.appending(path: ".claude/settings.local.json"))
    #expect(fixture.resolved()?.command == "launch-local-line")
    // Since Claude Code v2.1.211 the local file sits at the repository's root, and wins over one left in the folder.
    try fixture.write(fixture.line("root-local-line"), to: fixture.repository.appending(path: ".claude/settings.local.json"))
    #expect(fixture.resolved()?.command == "root-local-line")
}

@Test func ownStatusLineRejectsSymlinkedSettingsFile() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let realTarget = fixture.root.appending(path: "outside.json")
    try fixture.write(fixture.line("symlink-line"), to: realTarget)
    try FileManager.default.createSymbolicLink(at: fixture.config.appending(path: "settings.json"),
                                               withDestinationURL: realTarget)
    #expect(fixture.resolved() == nil)
}

@Test func ownStatusLineReadsTheUserFolderFromClaudeConfigDirElseHome() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    try fixture.write(fixture.line("config-line"), to: fixture.config.appending(path: "settings.json"))
    try fixture.write(fixture.line("home-line"), to: fixture.home.appending(path: ".claude/settings.json"))
    #expect(fixture.resolved()?.command == "config-line")
    let withoutConfig = ClaudeOwnStatusLine.resolve(projectDirectory: fixture.project, environment: ["HOME": fixture.home.path])
    #expect(withoutConfig?.command == "home-line")
}

@Test func brokenEntriesAndForeloopsOwnRelayAreSkipped() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    try fixture.write(fixture.line("user-line"), to: fixture.config.appending(path: "settings.json"))
    // Broken JSON, another type, an empty command and Foreloop's own relay all fall through to the user's line.
    try fixture.write(#"{"statusLine":{"type":"command","command":"broken""#,
                      to: fixture.repository.appending(path: ".claude/settings.local.json"))
    try fixture.write(#"{"statusLine":{"type":"text","command":"other-type"}}"#,
                      to: fixture.project.appending(path: ".claude/settings.local.json"))
    try fixture.write(fixture.line("'/Applications/Foreloop.app/Contents/MacOS/Foreloop' --receive-claude-context X"),
                      to: fixture.project.appending(path: ".claude/settings.json"))
    #expect(fixture.resolved()?.command == "user-line")
    try fixture.write(fixture.line("  "), to: fixture.config.appending(path: "settings.json"))
    #expect(fixture.resolved() == nil)
}

@Test func ownStatusLineKeepsItsLayoutAndDropsInvalidValues() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    try fixture.write(#"{"statusLine":{"type":"command","command":"x","padding":2,"refreshInterval":5,"hideVimModeIndicator":true}}"#,
                      to: fixture.config.appending(path: "settings.json"))
    #expect(fixture.resolved() == ClaudeOwnStatusLine(command: "x", padding: 2, refreshInterval: 5, hideVimModeIndicator: true))
    try fixture.write(#"{"statusLine":{"type":"command","command":"x","padding":-1,"refreshInterval":0.5}}"#,
                      to: fixture.config.appending(path: "settings.json"))
    #expect(fixture.resolved() == ClaudeOwnStatusLine(command: "x"))

    let id = UUID()
    let own = ClaudeOwnStatusLine(command: "x", padding: 2, refreshInterval: 5, hideVimModeIndicator: true)
    let json = try ClaudeContext.settings(executable: "/Apps/Foreloop", sessionID: id, ownStatusLine: own)
    let settings = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: [String: Any]])
    let line = try #require(settings["statusLine"])
    #expect(line["command"] as? String == "'/Apps/Foreloop' --receive-claude-context \(id.uuidString)")
    #expect(line["padding"] as? Int == 2 && line["refreshInterval"] as? Int == 5 && line["hideVimModeIndicator"] as? Bool == true)
}

@Test func ownStatusLineIsFoundFromTheSessionsLaunchFolder() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    try fixture.write(fixture.line("shared-line"), to: fixture.project.appending(path: ".claude/settings.json"))
    let input = Data(#"{"cwd":"/elsewhere","workspace":{"current_dir":"/elsewhere","project_dir":"\#(fixture.project.path)"}}"#.utf8)
    #expect(ClaudeOwnStatusLine.resolve(input: input, environment: fixture.environment, currentDirectory: "/") == nil)
    let trusted = ClaudeOwnStatusLine.resolve(input: input, environment: fixture.environment, currentDirectory: "/",
                                              allowSharedProjectSettings: true)
    #expect(trusted?.command == "shared-line")
    var envWithOptIn = fixture.environment
    envWithOptIn["FORELOOP_TRUST_PROJECT_STATUSLINE"] = "1"
    let envTrusted = ClaudeOwnStatusLine.resolve(input: input, environment: envWithOptIn, currentDirectory: "/")
    #expect(envTrusted?.command == "shared-line")
}

@Test func ownCommandGetsTheSameInputAndEnvironmentAndItsOutputIsKept() {
    let line = ClaudeOwnStatusLine(command: #"read session; printf 'own %s %s\n' "$session" "$COLUMNS""#)
    let output = line.run(input: Data("ready\n".utf8), environment: ["PATH": "/usr/bin:/bin", "COLUMNS": "77"])
    #expect(output == Data("own ready 77\n".utf8))
    // A command that never reads a large input still finishes.
    let ignoring = ClaudeOwnStatusLine(command: "echo done")
    #expect(ignoring.run(input: Data(repeating: 65, count: 300_000), environment: ["PATH": "/usr/bin:/bin"]) == Data("done\n".utf8))
}

@Test func aFailingOrOversizedOwnCommandLeavesTheLineBlank() {
    #expect(ClaudeOwnStatusLine(command: "echo partial; exit 3").run(input: Data()) == nil)
    #expect(ClaudeOwnStatusLine(command: "/nonexistent/statusline.sh").run(input: Data()) == nil)
    #expect(ClaudeOwnStatusLine(command: "head -c 70000 /dev/zero").run(input: Data()) == nil)
}

@Test func aSlowOwnCommandIsStoppedAtTheTimeLimitWithEverythingItStarted() throws {
    let marker = URL.temporaryDirectory.appending(path: "foreloop-own-status-pid-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: marker) }
    let started = Date.now
    let line = ClaudeOwnStatusLine(command: "sleep 37 & echo $! > '\(marker.path)'; echo early; wait")
    #expect(line.run(input: Data(), timeout: 0.5) == nil)
    #expect(Date.now.timeIntervalSince(started) < 3)
    let text = try String(contentsOf: marker, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    let child = try #require(pid_t(text))
    var gone = false
    for _ in 0..<40 where !gone {
        gone = kill(child, 0) == -1 && errno == ESRCH
        if !gone { usleep(50_000) }
    }
    #expect(gone)
}

@Test func anOwnCommandThatLeavesABackgroundJobIsNotWaitedOn() {
    let started = Date.now
    let output = ClaudeOwnStatusLine(command: "sleep 4 & echo ready").run(input: Data(), timeout: 10)
    #expect(output == Data("ready\n".utf8))
    #expect(Date.now.timeIntervalSince(started) < 3)
}
