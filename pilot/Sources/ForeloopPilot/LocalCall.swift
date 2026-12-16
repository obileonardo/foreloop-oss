import AppKit
import ForeloopCore
import GhosttyTerminal

/// Each window owns a peer. Neither peer receives a terminal input handle from the transport.
@MainActor
final class LocalCall: ObservableObject {
    enum Phase { case idle, starting, inviting, joining, awaitingHost, admission, connected }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var invite: CallInvite?
    @Published private(set) var host = false
    @Published private(set) var name = ""
    @Published private(set) var other = ""
    @Published private(set) var speaking = false
    @Published private(set) var requesting = false
    @Published private(set) var peerMic = false
    @Published private(set) var preview: String?
    @Published private(set) var casting = false
    @Published private(set) var screen: String?
    @Published private(set) var notice: String?
    /// macOS asks for the microphone once. After a refusal only System Settings can change the answer.
    var microphoneRefused: Bool { notice == InterfaceLanguage.text("Microphone access denied") }
    private let audio = CallSound()
    private var link: LocalCallLink?
    private var timeout: Task<Void, Never>?
    private var sampler: Task<Void, Never>?
    private var nonce: UUID?
    private var paneID: UUID?
    private var previous: String?
    private var recordingID = UUID()
    private var epoch = UUID()

    // The native probe supplies synthetic input and receives audio in memory.
    var fixtureAudio: ((Int, Data) -> Void)?
    var microphonePermission: () async -> Bool = { await CallSound.mayRecord() }

    init() {
        audio.lostMicrophone = { [weak self] in
            self?.mute()
            self?.notice = InterfaceLanguage.text("Audio device unavailable")
        }
    }

    func start(_ displayName: String, joining code: CallInvite? = nil) {
        guard !BuildVariant.isDaily, phase == .idle else { return }
        name = CallMessage.name(displayName)
        host = code == nil
        invite = code
        phase = host ? .starting : .joining
        notice = nil
        let channel = LocalCallLink()
        link = channel
        channel.invitationReady = { [weak self] invite in
            guard let self, self.phase == .starting else { return }
            self.invite = invite
            self.phase = .inviting
        }
        channel.connected = { [weak self] in
            guard let self, self.host, let invite = self.invite else { return }
            let challenge = UUID()
            self.nonce = challenge
            self.link?.send(.challenge(challenge, invite.proof(challenge)))
            self.expire(after: 10)
        }
        channel.received = { [weak self] packet in self?.receive(packet) }
        channel.disconnected = { [weak self] in self?.end("Call disconnected") }
        if let code {
            expire(after: 12)
            channel.join(code)
        } else {
            expire(after: 300)
            do { try channel.listen() } catch { end("Could not start a local call") }
        }
    }

    private func expire(after seconds: Int) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.end("Invite expired")
        }
    }

    private func receive(_ message: CallMessage) {
        switch (phase, message) {
        case (.joining, .challenge(let nonce, let proof)):
            guard let invite, invite.verifies(proof, nonce: nonce) else { return end("Invalid invite") }
            phase = .awaitingHost
            expire(after: 90)
            link?.send(.join(name, invite.proof(nonce, guest: name)))
            self.invite = nil
        case (.inviting, .join(let candidate, let proof)):
            guard let invite, let nonce, CallMessage.name(candidate) == candidate,
                  invite.verifies(proof, nonce: nonce, guest: candidate) else { return end("Invalid invite") }
            other = candidate
            self.invite = nil
            self.nonce = nil
            phase = .admission
            expire(after: 90)
        case (.awaitingHost, .admitted(let label)) where CallMessage.name(label) == label:
            other = label
            phase = .connected
            timeout?.cancel()
        case (.awaitingHost, .declined):
            end("The host declined your request")
        case (.connected, .mic(let active)):
            peerMic = active
            if !active { audio.silence() }
        case (.connected, .sound(let rate, let data)) where peerMic && CallMessage.validAudio(rate: rate, pcm: data):
            if let fixtureAudio { fixtureAudio(rate, data) }
            else {
                do { try audio.play(rate: rate, data: data) }
                catch { end("Audio device unavailable") }
            }
        case (.connected, .cast(let text)) where !host:
            screen = CallMessage.preview(text.components(separatedBy: "\n"), secure: false, atBottom: true)
        case (.connected, .stopped) where !host:
            screen = nil
        default:
            end("Call disconnected")
        }
    }

    func admit() {
        guard host, phase == .admission else { return }
        phase = .connected
        timeout?.cancel()
        link?.send(.admitted(name))
    }

    func unmute() async {
        guard phase == .connected, !speaking, !requesting else { return }
        let attempt = recordingID
        requesting = true
        let granted = await microphonePermission()
        guard phase == .connected, recordingID == attempt else { return }
        requesting = false
        guard granted else { notice = InterfaceLanguage.text("Microphone access denied"); return }
        do {
            if fixtureAudio == nil {
                try audio.start { [weak self] rate, data in
                    Task { @MainActor in
                        guard let self, self.recordingID == attempt else { return }
                        self.transmit(rate: rate, data: data)
                    }
                }
            }
            notice = nil
            speaking = true
            link?.send(.mic(true))
        } catch { notice = InterfaceLanguage.text("Audio device unavailable") }
    }

    func transmit(rate: Int, data: Data) {
        guard phase == .connected, speaking, CallMessage.validAudio(rate: rate, pcm: data) else { return }
        link?.send(.sound(rate: rate, pcm: data))
    }

    func mute() {
        recordingID = UUID()
        requesting = false
        audio.mute()
        if speaking { link?.send(.mic(false)) }
        speaking = false
    }

    private func currentFrame(_ model: PilotModel) -> String? {
        guard !model.secureKeyboardEntry, !model.showSpaceOverview,
              model.workspaceSheet == nil, model.confirmation == nil,
              let pane = model.activeSpace.activePane, pane.id == paneID,
              let view = pane.state.attachedPlatformView as? ForeloopTerminalView,
              view.window?.isVisible == true, !view.isHiddenOrHasHiddenAncestor,
              let scroll = pane.state.scrollbar, scroll.offset >= scroll.total - min(scroll.total, scroll.len),
              let rows = view.screenRows?()?.rows else { return nil }
        return CallMessage.preview(rows, secure: model.secureKeyboardEntry, atBottom: true)
    }

    func prepareCast(_ model: PilotModel) {
        guard host, phase == .connected, !casting else { return }
        paneID = model.activeSpace.activePane?.id
        preview = currentFrame(model)
        notice = preview == nil ? InterfaceLanguage.text("Return to the bottom of a visible, non-secure pane") : nil
    }

    func share(_ model: PilotModel) {
        guard host, phase == .connected, !casting, let preview else { return }
        guard let first = currentFrame(model), first == preview else {
            prepareCast(model)
            if self.preview != nil { notice = InterfaceLanguage.text("Pane changed. Check the new preview.") }
            return
        }
        self.preview = nil
        notice = nil
        casting = true
        previous = first
        link?.send(.cast(first))
        let session = epoch
        sampler = Task { [weak self, weak model] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
                guard let self, self.epoch == session, self.casting else { return }
                guard let model, let frame = self.currentFrame(model) else { self.stopCast(); return }
                if frame != self.previous {
                    self.previous = frame
                    self.link?.send(.cast(frame))
                }
            }
        }
    }

    func checkSource(_ model: PilotModel) {
        guard paneID != nil else { return }
        if paneID != model.activeSpace.activePane?.id || model.showSpaceOverview || model.secureKeyboardEntry {
            stopCast()
        }
    }

    func stopCast() {
        sampler?.cancel()
        sampler = nil
        if casting { link?.send(.stopped) }
        casting = false
        paneID = nil
        preview = nil
        previous = nil
    }

    func end(_ reason: String? = nil) {
        timeout?.cancel()
        timeout = nil
        epoch = UUID()
        // Tell a guest who was turned away, so it does not look like a lost connection.
        if host, phase == .admission { link?.close(saying: .declined) } else { link?.close() }
        link = nil
        stopCast()
        mute()
        audio.silence()
        peerMic = false
        screen = nil
        nonce = nil
        invite = nil
        phase = .idle
        other = ""
        name = ""
        notice = reason.map(InterfaceLanguage.text)
    }
}
