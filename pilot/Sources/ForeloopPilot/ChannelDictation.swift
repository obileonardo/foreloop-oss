import AVFoundation
@preconcurrency import Speech
import SwiftUI

/// Records only after a button press. A transcription stays here until the user inserts it.
@MainActor
final class ChannelDictation: ObservableObject {
    @Published private(set) var listening = false
    @Published private(set) var text = ""
    @Published private(set) var notice: String?
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var session = UUID()
    private var deadline: Task<Void, Never>?
    var fixture: (() -> String?)?

    var pending: Bool { listening || !text.isEmpty }

    func start() {
        guard !pending else { return }
        notice = nil
        listening = true
        let id = session
        if let fixture {
            if let result = fixture() { text = result; stop() }
            else { failed("Microphone access denied") }
            return
        }
        Task { [weak self] in
            guard self?.session == id else { return }
            guard let recognizer = SFSpeechRecognizer(locale: .current), recognizer.supportsOnDeviceRecognition,
                  recognizer.isAvailable else { self?.failed("On-device dictation unavailable"); return }
            let authorized = await Self.authorize()
            guard self?.session == id else { return }
            guard authorized else { self?.failed("Speech access denied"); return }
            let granted = await CallSound.mayRecord()
            guard let self, self.session == id else { return }
            guard granted else { failed("Microphone access denied"); return }
            begin(recognizer, id: id)
        }
    }

    private nonisolated static func authorize() async -> Bool {
        await withCheckedContinuation { reply in
            SFSpeechRecognizer.requestAuthorization { status in reply.resume(returning: status == .authorized) }
        }
    }

    private func begin(_ recognizer: SFSpeechRecognizer, id: UUID) {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              recognizer.supportsOnDeviceRecognition else { failed("On-device dictation unavailable"); return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        self.engine = engine
        self.request = request
        recognition = Self.capture(input, request, recognizer) { [weak self] phrase, ended, error in
            Task { @MainActor in
                guard let self, self.session == id else { return }
                if let phrase, !phrase.isEmpty { self.text = phrase }
                if error && self.text.isEmpty { self.failed("On-device dictation unavailable") }
                else if ended || error { self.stop() }
            }
        }
        do { try engine.start() } catch { failed("Audio device unavailable"); return }
        deadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            self?.stop()
        }
    }

    private nonisolated static func capture(_ input: AVAudioInputNode, _ request: SFSpeechAudioBufferRecognitionRequest,
        _ recognizer: SFSpeechRecognizer, receive: @escaping @Sendable (String?, Bool, Bool) -> Void) -> SFSpeechRecognitionTask {
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in request.append(buffer) }
        return recognizer.recognitionTask(with: request) { result, error in
            receive(result?.bestTranscription.formattedString, result?.isFinal == true, error != nil)
        }
    }

    private func failed(_ key: String) {
        stop()
        notice = InterfaceLanguage.text(key)
    }

    func stop() {
        session = UUID()
        deadline?.cancel()
        deadline = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        request?.endAudio()
        request = nil
        recognition?.cancel()
        recognition = nil
        listening = false
    }

    func discard() {
        stop()
        text = ""
        notice = nil
    }
}

struct ChannelVoiceControls: View {
    @ObservedObject var dictation: ChannelDictation
    let style: WorkspaceStyle
    let insert: (String) -> Void

    var body: some View {
        HStack(spacing: 9) {
            if let notice = dictation.notice {
                Text(notice).foregroundStyle(style.alert)
            }
            if dictation.pending {
                Text(verbatim: dictation.text.isEmpty ? InterfaceLanguage.text("Listening…") : dictation.text)
                    .lineLimit(2).truncationMode(.head)
                Button(InterfaceLanguage.text("Discard")) { dictation.discard() }
                if dictation.listening {
                    Button(InterfaceLanguage.text("Stop")) { dictation.stop() }
                } else {
                    Button(InterfaceLanguage.text("Insert draft")) {
                        insert(dictation.text)
                        dictation.discard()
                    }
                    .accessibilityIdentifier("channel.insert-speech")
                }
            } else {
                Button { dictation.start() } label: {
                    HStack(spacing: 6) {
                        CapsaGlyph(icon: .activity, style: style.look.icons, size: 14).accessibilityHidden(true)
                        Text(InterfaceLanguage.text("Dictate"))
                    }
                }
                .help(InterfaceLanguage.text("On-device dictation for up to one minute"))
                .accessibilityIdentifier("channel.dictate")
            }
        }
        .font(style.uiFont(size: 12))
    }
}
