import AppKit
import ForeloopCore

@MainActor
struct DiscussionProbe {
    typealias Failure = TerminalInteractionProbe.Failure
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    func run(capture: (String) throws -> Void) async throws {
        var registry = ProjectRegistry()
        var draft = AgentProfile()
        draft.name = "Builder"
        guard let project = registry.register(directory), let store = model.channelStore,
              let agent = try model.saveAgent(draft) else { throw Failure("Discussion fixtures unavailable") }
        let channel = try store.create(name: "Build", for: project)
        try store.setMember(agent.id, in: channel, included: true)
        try store.post("@Builder Check the empty state at the smallest window size.", to: channel, roster: model.agentRoster)
        guard let task = try store.discussion(in: channel).first else { throw Failure("Missing task") }
        let voice = model.channelVoice
        defer { voice.discard(); voice.fixture = nil }
        voice.fixture = { nil }
        model.selectLayout(.workstation)
        model.selectLook(.paperStudio)
        window.setContentSize(NSSize(width: 1440, height: 900))
        model.inspectProject(.channels, for: project)
        try await Task.sleep(for: .milliseconds(600))
        await ProbeControls.exposeNativeHierarchy()
        let controls = ProbeControls(window: window)
        try await controls.press(InterfaceLanguage.text("Discussion"))
        try await controls.press("reply." + task.id)
        try await controls.press("channel.dictate")
        guard voice.notice != nil, !voice.pending else { throw Failure("Denial left an active mic") }
        voice.fixture = { "Check the long project name too." }
        try await controls.press("channel.dictate")
        try await Task.sleep(for: .milliseconds(300))
        try capture("discussion-dictation")
        try await controls.press("channel.insert-speech")
        try await Task.sleep(for: .milliseconds(300))
        guard !voice.pending, try store.discussion(in: channel).count == 1 else { throw Failure("Dictation was posted") }
        try capture("discussion-draft")
        try await controls.press("channel.add-note")
        try await Task.sleep(for: .milliseconds(450))
        let rows = try store.discussion(in: channel)
        guard rows.count == 2, rows.last?.quote == task.text, rows.last?.text == "Check the long project name too.",
              try store.tickets(in: channel).count == 1, try store.commands(in: channel).isEmpty else {
            throw Failure("Incorrect reply or unexpected dispatch")
        }
        try capture("discussion")
        model.selectLayout(.roadster)
        window.setContentSize(NSSize(width: 1024, height: 680))
        try await Task.sleep(for: .milliseconds(500))
        await ProbeControls.exposeNativeHierarchy()
        try await controls.press(InterfaceLanguage.text("Discussion"))
        _ = try await controls.element("reply." + rows[1].id)
        try await Task.sleep(for: .milliseconds(350))
        try capture("discussion-compact")
        for layout in [WorkspaceLayout.severance, .silo] {
            model.selectLayout(layout)
            try await Task.sleep(for: .milliseconds(500))
            await ProbeControls.exposeNativeHierarchy()
            try await controls.press(InterfaceLanguage.text("Discussion"))
            _ = try await controls.element("reply." + rows[1].id)
            try await Task.sleep(for: .milliseconds(350))
            if layout == .severance {
                // Full-window pages replace the terminal status strip and Space keys.
                // The footer must be wholly inside the glass, above its lower rule.
                let band = WindowLights.bandHeight(compact: model.look.compactTitleBar == true)
                let roomy = WindowChrome.severanceRoomy(height: window.frame.height - band)
                let bezel = WindowChrome.severanceBezel(roomy: roomy)
                let aperture = CGRect(x: window.frame.minX, y: window.frame.minY, width: window.frame.width,
                                      height: window.frame.height - band)
                    .insetBy(dx: bezel.sides + 38 + 8 * roomy, dy: bezel.bottom + 23 + 7 * roomy)
                try capture("discussion-severance-controls")
                for name in ["channel.dictate", "channel.add-note"] {
                    let control = try await controls.element(name)
                    guard control.responds(to: NSSelectorFromString("accessibilityFrame")),
                          let rect = (control.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue,
                          !rect.isEmpty, aperture.contains(rect) else {
                        throw Failure("Discussion control outside the compact display: \(name)")
                    }
                }
            }
            try capture(layout == .silo ? "discussion-silo" : "discussion-severance")
        }
        try "Native discussion in four layouts. Both footer controls inside compact Severance display. Injected denial and speech. Explicit insert, separate post, linked reply. No extra tasks or commands. No microphone access.".write(
            to: directory.appendingPathComponent("discussion-report.txt"), atomically: true, encoding: .utf8)
    }
}
