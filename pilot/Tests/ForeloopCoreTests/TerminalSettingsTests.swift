import ForeloopCore
import Foundation
import Testing

@Test func sessionSummaryConsentSurvivesRelaunchAndIsAbsentInLegacySettings() throws {
    let old = Data(#"{"copyOnSelect":false,"profiles":[]}"#.utf8)
    var settings = try JSONDecoder().decode(TerminalSettings.self, from: old)
    #expect(settings.sessionSummaryMode == nil)
    let file = URL.temporaryDirectory.appendingPathComponent("summary-preference-\(UUID()).json")
    defer { try? FileManager.default.removeItem(at: file) }
    for mode in SessionSummaryMode.allCases {
        settings.sessionSummaryMode = mode
        try settings.write(to: file)
        let restored = try TerminalSettings.read(from: file)
        #expect(restored.sessionSummaryMode == mode)
        #expect(!restored.copyOnSelect)
    }
}

@Test func automaticSummariesStayWithTheSelectedSource() {
    for id in ["codex", "claude", "custom-codex", "other"] {
        #expect(SessionSummaryMode.ask.automaticProvider(for: id) == nil)
        #expect(SessionSummaryMode.off.automaticProvider(for: id) == nil)
        #expect(SessionSummaryMode.onDevice.automaticProvider(for: id) == .local)
    }
    #expect(SessionSummaryMode.agentPlan.automaticProvider(for: "codex") == .codex)
    #expect(SessionSummaryMode.agentPlan.automaticProvider(for: "claude") == .claude)
    for id in ["shell", "custom-codex", "Claude Code", "antigravity", "other"] {
        #expect(SessionSummaryMode.agentPlan.automaticProvider(for: id) == nil)
    }
}

@Test func profileValidatesExecutableAndProtectsReservedEnvironment() throws {
    var profile = ShellProfile()
    profile.name = "  Project shell  "
    profile.environment = try ShellProfile.parseEnvironment("PROJECT_MODE =work=fixture\n\nCOLOR=neutral")
    let validated = try profile.validated()
    #expect(validated.name == "Project shell")
    #expect(validated.environment["PROJECT_MODE"] == "work=fixture")
    #expect(throws: ShellProfile.ValidationError.self) { try ShellProfile.parseEnvironment("A=1\nA=2") }
    profile.environment["FORELOOP_SPACE"] = "override"
    #expect(throws: ShellProfile.ValidationError.self) { try profile.validated() }
    profile.environment.removeValue(forKey: "FORELOOP_SPACE")
    profile.environment["EXAMPLE_TOKEN"] = "fixture-value"
    #expect(throws: ShellProfile.ValidationError.self) { try profile.validated() }
    profile.environment = [:]
    profile.shell = "/bin"
    #expect(throws: ShellProfile.ValidationError.self) { try profile.validated() }
}

@Test func terminalSettingsUpdatesProfileWithoutChangingItsIdentity() throws {
    var profile = ShellProfile()
    profile.name = "Work"
    var settings = TerminalSettings()
    try settings.saveProfile(profile)
    profile.name = "Personal"
    try settings.saveProfile(profile)
    #expect(settings.profiles.count == 1)
    #expect(settings.profiles.first?.id == profile.id)
    #expect(settings.profiles.first?.name == "Personal")
}
