import ForeloopCore
import Testing

/// D-048: the Shell and the Quick Terminal say what Terminal.app says; agent CLIs keep Ghostty's own type.
@Test func theShellAnnouncesTheTerminalTypeEveryMacKnows() {
    #expect(TerminalType.override(interactiveShell: true) == "xterm-256color")
    #expect(TerminalType.override(interactiveShell: false) == nil, "agent CLI Spaces keep xterm-ghostty")
}
