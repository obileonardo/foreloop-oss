import AppKit
import AVFoundation
import ForeloopCore

/// Real loopback and local PTY. The sound boundary is in memory and cannot access a mic or output device.
@MainActor
struct LocalCallProbe {
    let model: PilotModel
    let directory: URL
    typealias Failure = TerminalInteractionProbe.Failure

    private func wait(_ reason: String, until ready: () -> Bool) async throws {
        for _ in 0..<80 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw Failure(reason)
    }

    func run(capture: (NSWindow, String) throws -> Void) async throws {
        let windows = model.calls
        let host = windows.host, guest = windows.guest
        var receivedHost = [Data](), receivedGuest = [Data]()
        host.fixtureAudio = { _, bytes in receivedHost.append(bytes) }
        guest.fixtureAudio = { _, bytes in receivedGuest.append(bytes) }
        host.microphonePermission = { false }
        guest.microphonePermission = { true }
        defer { windows.guestWindow?.close(); windows.hostWindow?.close() }
        model.selectLayout(.workstation)
        model.selectLook(.paperStudio)
        guard let menu = NSApp.mainMenu?.item(withTitle: InterfaceLanguage.text("Workspace"))?.submenu else {
            throw Failure("Missing Workspace menu")
        }
        for label in ["Local Call", "Join Local Call"] {
            guard let item = menu.item(withTitle: InterfaceLanguage.text(label) + "…"), item.isEnabled else {
                throw Failure("Missing local call item")
            }
            menu.performActionForItem(at: menu.index(of: item))
        }
        guard let left = windows.hostWindow, let right = windows.guestWindow else { throw Failure("Call windows did not open") }
        try await Task.sleep(for: .milliseconds(400))
        try capture(left, "call-start")
        host.start("Ari")
        try await wait("No disposable loopback invite") { host.invite != nil }
        guard let one = host.invite else { throw Failure("No invite") }
        guest.start("", joining: one)
        try await wait("First request did not reach the host") { host.phase == .admission && guest.phase == .awaitingHost }
        host.end()
        try await wait("Rejection did not close the guest") { guest.phase == .idle }
        guest.start("Sam", joining: one)
        try await wait("Expired invitation was reusable") { guest.phase == .idle }
        host.start("Ari")
        try await wait("No second invite") { host.invite != nil }
        guard let invite = host.invite, invite != one else { throw Failure("Session ID reused") }
        guest.start("Sam", joining: invite)
        try await wait("Missing explicit admission") { host.phase == .admission && guest.phase == .awaitingHost }
        guard guest.screen == nil, !guest.speaking, !host.speaking, host.other == "Sam" else { throw Failure("Early media") }
        try await Task.sleep(for: .milliseconds(300))
        try capture(left, "call-admission")
        host.admit()
        try await wait("Guest did not connect") { guest.phase == .connected }
        await host.unmute()
        guard !host.speaking, host.notice != nil else { throw Failure("Denied microphone became active") }
        host.microphonePermission = { true }
        await host.unmute()
        await guest.unmute()
        try await wait("Missing unmute indicator") { guest.peerMic && host.peerMic }

        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1),
              let tone = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 960) else { throw Failure("Audio fixture") }
        tone.frameLength = tone.frameCapacity
        for i in 0..<960 { tone.floatChannelData?[0][i] = 0.3 * sin(Float(i) * 0.05) }
        guard let pcm = CallSound.encode(tone) else { throw Failure("Could not encode audio") }
        host.transmit(rate: 48000, data: pcm)
        guest.transmit(rate: 48000, data: pcm)
        try await wait("Audio data did not travel both ways") { receivedHost == [pcm] && receivedGuest == [pcm] }
        guard let decoded = CallSound.decode(rate: 48000, data: receivedGuest[0]),
              let samples = decoded.floatChannelData, withExtendedLifetime(decoded, { abs(samples[0][20] - 0.3 * sin(Float(1))) < 0.0001 }) else { throw Failure("PCM mismatch") }
        host.mute()
        guest.mute()
        host.transmit(rate: 48000, data: pcm)
        try await wait("Mute not received") { !guest.peerMic && !host.peerMic }
        guard receivedGuest.count == 1, guest.screen == nil else { throw Failure("Mute or pre-share privacy failed") }

        model.selectSpace(id: "shell")
        guard let terminal = model.activeSpace.terminalState,
              let view = terminal.attachedPlatformView as? ForeloopTerminalView,
              terminal.paste(text: " PS1='Orchard > '; clear; printf 'Build complete\\nFIXTURE_TOKEN=local-sample\\nReady for review\\n'"),
              terminal.sendKey(.enter) else { throw Failure("Local shell unavailable") }
        try await wait("No local sample in pane") { view.screenRows?()?.rows.contains(where: { $0.trimmingCharacters(in: .whitespaces) == "Ready for review" }) == true }
        guest.prepareCast(model)
        guard guest.preview == nil else { throw Failure("Guest could preview an unrelated pane") }
        host.prepareCast(model)
        guard let preview = host.preview, preview.contains("Ready for review"), !preview.contains("local-sample"),
              guest.screen == nil else { throw Failure("No safe preview or guest saw preview early") }
        try await Task.sleep(for: .milliseconds(400))
        try capture(left, "call-preview")
        host.share(model)
        try await wait("Guest did not receive the approved snapshot") { guest.screen == preview }
        try await Task.sleep(for: .milliseconds(400))
        try capture(right, "call-viewer")
        guard terminal.paste(text: "printf 'Tests passed\\n'"), terminal.sendKey(.enter) else { throw Failure("Live update") }
        try await wait("No live update") { guest.screen?.contains("Tests passed") == true }
        host.stopCast()
        try await wait("Explicit stop kept the guest screen") { guest.screen == nil }
        host.prepareCast(model)
        host.share(model)
        try await wait("Second share failed") { guest.screen != nil }
        model.selectSpace(id: "codex")
        model.selectSpace(id: "shell")
        guard !host.casting else { throw Failure("Fast Space switch did not stop sharing immediately") }
        try await wait("Changing Space did not stop sharing") { guest.screen == nil }
        try await Task.sleep(for: .milliseconds(300))
        host.prepareCast(model)
        guard host.preview != nil, terminal.paste(text: "printf 'Updated after preview\\n'"), terminal.sendKey(.enter)
        else { throw Failure("Could not exercise a stale preview") }
        try await wait("Test pane did not change") {
            view.screenRows?()?.rows.contains(where: { $0.contains("Updated after preview") }) == true
        }
        host.share(model)
        guard !host.casting, guest.screen == nil, host.notice != nil else { throw Failure("Stale preview accepted") }
        right.close()
        try await wait("Closing viewer did not disconnect") { guest.phase == .idle && host.phase == .idle }
        host.start("Ari")
        try await wait("Missing final invite") { host.invite != nil }
        guard let last = host.invite else { throw Failure("No final invite") }
        windows.show(model, guest: true)
        guest.start("Sam", joining: last)
        try await wait("No final admission") { host.phase == .admission }
        host.admit()
        try await wait("No final connection") { guest.phase == .connected }
        left.close()
        try await wait("Closing host did not disconnect") { guest.phase == .idle && host.phase == .idle }
        try """
        Test-only local call, two native windows. Decline, expired invite and fresh admission passed.
        Both muted at entry. Injected denial, unmute, bidirectional 48 kHz PCM, decoding and mute passed.
        No physical audio capture or playback. No microphone permission request.
        PTY preview stayed local. Fixture token redacted. Host-only sharing, live update, explicit stop,
        rapid Space change, stale preview refusal, host close and viewer close passed.
        """.write(to: directory.appendingPathComponent("call-report.txt"), atomically: true, encoding: .utf8)
    }
}
