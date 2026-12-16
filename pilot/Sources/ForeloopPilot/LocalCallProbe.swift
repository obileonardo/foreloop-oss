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

    /// The shared screen's own scroll view: the one as wide as the guest's window inside its margins.
    private func sharedScreen(in view: NSView?) -> NSScrollView? {
        guard let view, let width = model.windowSizes[.joinCall]?.width else { return nil }
        if let scroll = view as? NSScrollView {
            return abs(scroll.frame.width - (width - 2 * model.workspaceStyle.gaps.group)) < 2 ? scroll : nil
        }
        for child in view.subviews { if let scroll = sharedScreen(in: child) { return scroll } }
        return nil
    }

    func run(capture: (NSWindow, String) throws -> Void) async throws {
        let windows = model.calls
        let host = windows.host, guest = windows.guest
        var receivedHost = [Data](), receivedGuest = [Data]()
        host.fixtureAudio = { _, bytes in receivedHost.append(bytes) }
        guest.fixtureAudio = { _, bytes in receivedGuest.append(bytes) }
        host.microphonePermission = { false }
        guest.microphonePermission = { true }
        defer {
            host.end(); guest.end()
            model.closeFloatingWindow(.joinCall); model.closeFloatingWindow(.call)
        }
        model.selectLayout(.workstation)
        model.selectLook(.paperStudio)
        guard let menu = NSApp.mainMenu?.item(withTitle: InterfaceLanguage.text("Workspace"))?.submenu else {
            throw Failure("Missing Workspace menu")
        }
        for label in ["Join Local Call", "Local Call"] {
            guard let item = menu.item(withTitle: InterfaceLanguage.text(label) + "…"), item.isEnabled else {
                throw Failure("Missing local call item")
            }
            menu.performActionForItem(at: menu.index(of: item))
        }
        guard model.openWindows == [.joinCall, .call], model.terminalIsFree,
              let window = model.activeSpace.terminalState?.attachedPlatformView?.window else { throw Failure("Calls did not open inside the window") }
        try await Task.sleep(for: .milliseconds(400))
        try capture(window, "call-start")
        host.start("Ari")
        try await wait("No disposable loopback invite") { host.invite != nil }
        guard let one = host.invite else { throw Failure("No invite") }
        guest.start("", joining: one)
        try await wait("First request did not reach the host") { host.phase == .admission && guest.phase == .awaitingHost }
        host.end()
        try await wait("Rejection did not close the guest") { guest.phase == .idle }
        guard guest.notice == InterfaceLanguage.text("The host declined your request") else { throw Failure("A declined guest read: \(guest.notice ?? "nothing")") }
        try await Task.sleep(for: .milliseconds(300))
        try capture(window, "call-declined")
        guest.start("Sam", joining: one)
        try await wait("Expired invitation was reusable") { guest.phase == .idle }
        host.start("Ari")
        try await wait("No second invite") { host.invite != nil }
        guard let invite = host.invite, invite != one else { throw Failure("Session ID reused") }
        guest.start("Sam", joining: invite)
        try await wait("Missing explicit admission") { host.phase == .admission && guest.phase == .awaitingHost }
        guard guest.screen == nil, !guest.speaking, !host.speaking, host.other == "Sam" else { throw Failure("Early media") }
        try await Task.sleep(for: .milliseconds(300))
        try capture(window, "call-admission")
        host.admit()
        try await wait("Guest did not connect") { guest.phase == .connected }
        await host.unmute()
        guard !host.speaking, host.microphoneRefused else { throw Failure("Denied microphone became active") }
        try await Task.sleep(for: .milliseconds(300))
        await ProbeControls.exposeNativeHierarchy()
        _ = try await ProbeControls(window: window).element("call.microphone.settings")
        try capture(window, "call-microphone-refused")
        host.microphonePermission = { true }
        await host.unmute()
        await guest.unmute()
        // Silence through this Mac's real output. Changing the device itself is left to a person with headphones.
        let sound = CallSound()
        for _ in 0..<8 {
            try sound.play(rate: 48_000, data: Data(count: 1_920))
            try await Task.sleep(for: .milliseconds(25))
        }
        try await wait("The real output did not play") { sound.scheduled == 0 }
        sound.silence()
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
        try capture(window, "call-preview")
        host.share(model)
        try await wait("Guest did not receive the approved snapshot") { guest.screen == preview }
        try await Task.sleep(for: .milliseconds(400))
        try capture(window, "call-viewer")
        guard terminal.paste(text: "printf 'Tests passed\\n'"), terminal.sendKey(.enter) else { throw Failure("Live update") }
        try await wait("No live update") { guest.screen?.contains("Tests passed") == true }
        // A full screen of wide output: the guest has to see the last line and both ends of it.
        guard terminal.paste(text: "for i in $(seq 1 60); do printf '%03d %0110d end\\n' $i 0; done; printf 'Newest line\\n'"),
              terminal.sendKey(.enter) else { throw Failure("No wide output") }
        try await wait("No full screen on the guest side") { guest.screen?.contains("Newest line") == true && guest.screen?.contains("060 ") == true }
        try await Task.sleep(for: .milliseconds(600))
        try capture(window, "call-viewer-full")
        guard let opened = model.windowSizes[.joinCall], opened.width > 800 else { throw Failure("The guest window did not grow for the pane") }
        guard let text = sharedScreen(in: window.contentView) else { throw Failure("No shared screen") }
        guard text.documentVisibleRect.maxY >= (text.documentView?.frame.height ?? 0) - 2 else { throw Failure("The newest line is out of view") }
        guard (text.documentView?.frame.width ?? .infinity) <= text.contentSize.width + 1 else { throw Failure("The shared screen is wider than its window") }
        model.windowSizes[.joinCall] = CGSize(width: 1000, height: 600)
        try await Task.sleep(for: .milliseconds(600))
        guard terminal.paste(text: "printf 'After growing\\n'"), terminal.sendKey(.enter) else { throw Failure("The guest window did not grow") }
        try await wait("No update after growing") { guest.screen?.contains("After growing") == true }
        try await Task.sleep(for: .milliseconds(600))
        guard model.windowSizes[.joinCall]?.width == 1000 else { throw Failure("New output took the window back to its first size") }
        try capture(window, "call-viewer-large")
        host.stopCast()
        try await wait("Explicit stop kept the guest screen") { guest.screen == nil }
        try await wait("The guest window kept its wide size after sharing") { model.windowSizes[.joinCall].map { $0.width < 600 } == true }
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
        model.closeFloatingWindow(.joinCall)
        model.closeFloatingWindow(.call)
        guard guest.phase == .connected, host.phase == .connected else { throw Failure("Closing a window ended a call under way") }
        try await Task.sleep(for: .milliseconds(600))
        try capture(window, "call-strip")
        guest.end()
        try await wait("Leaving did not disconnect") { guest.phase == .idle && host.phase == .idle }
        windows.show(model)
        host.start("Ari")
        try await wait("Missing final invite") { host.invite != nil }
        guard let last = host.invite else { throw Failure("No final invite") }
        windows.show(model, guest: true)
        guest.start("Sam", joining: last)
        try await wait("No final admission") { host.phase == .admission }
        host.admit()
        try await wait("No final connection") { guest.phase == .connected }
        host.end()
        try await wait("Ending the call did not disconnect") { guest.phase == .idle && host.phase == .idle }
        guard guest.notice == InterfaceLanguage.text("Call disconnected") else { throw Failure("A host who left read: \(guest.notice ?? "nothing")") }
        host.start("Ari")
        try await wait("No invite to give up") { host.invite != nil }
        model.closeFloatingWindow(.call)
        guard host.phase == .idle else { throw Failure("Closing the window left an open invitation") }
        try """
        Test-only local call, in two of the app's own windows. Decline, expired invite and fresh admission passed.
        Both muted at entry. Injected denial, unmute, bidirectional 48 kHz PCM, decoding and mute passed.
        Silence played through the real output. No audio capture and no microphone permission request.
        PTY preview stayed local. Fixture token redacted. Host-only sharing, live update, explicit stop,
        rapid Space change, stale preview refusal, closed windows on a running call, leaving and ending passed.
        """.write(to: directory.appendingPathComponent("call-report.txt"), atomically: true, encoding: .utf8)
    }
}
