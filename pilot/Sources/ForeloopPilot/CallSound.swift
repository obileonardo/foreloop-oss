import AVFoundation
import ForeloopCore

/// Keep capture independent of playback so muting removes the input tap immediately.
@MainActor
final class CallSound {
    private var recording: AVAudioEngine?
    private var playback: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var currentRate = 0
    private var scheduled = 0

    static func mayRecord() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .audio)
        default: false
        }
    }

    func start(_ submit: @escaping @Sendable (Int, Data) -> Void) throws {
        mute()
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.commonFormat == .pcmFormatFloat32, !format.isInterleaved,
              (8_000...192_000).contains(format.sampleRate) else { throw CocoaError(.fileReadUnknown) }
        Self.tap(input, submit: submit)
        do {
            try engine.start()
            recording = engine
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
    }

    // AVAudioEngine invokes the tap on an audio thread, never assume main-actor isolation here.
    private nonisolated static func tap(_ input: AVAudioInputNode, submit: @escaping @Sendable (Int, Data) -> Void) {
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
            if let pcm = encode(buffer) { submit(Int(buffer.format.sampleRate), pcm) }
        }
    }

    nonisolated static func encode(_ buffer: AVAudioPCMBuffer) -> Data? {
        let count = Int(buffer.frameLength)
        guard count > 0, count <= 16_384, let channel = buffer.floatChannelData?[0] else { return nil }
        var pcm = Data(count: count * 2)
        pcm.withUnsafeMutableBytes { raw in
            let samples = raw.bindMemory(to: Int16.self)
            for index in 0..<count {
                let value = channel[index]
                samples[index] = Int16((value.isFinite ? max(-1, min(1, value)) : 0) * 32767).littleEndian
            }
        }
        return pcm
    }

    nonisolated static func decode(rate: Int, data: Data) -> AVAudioPCMBuffer? {
        guard CallMessage.validAudio(rate: rate, pcm: data),
              let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(data.count / 2)),
              let out = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = buffer.frameCapacity
        data.withUnsafeBytes { raw in
            for i in 0..<Int(buffer.frameLength) {
                let sample = raw.loadUnaligned(fromByteOffset: 2 * i, as: Int16.self)
                out[i] = Float(Int16(littleEndian: sample)) / 32768
            }
        }
        return buffer
    }

    func play(rate: Int, data: Data) throws {
        guard scheduled < 4 else { return }
        guard let buffer = Self.decode(rate: rate, data: data) else { throw CocoaError(.fileReadCorruptFile) }
        if playback == nil {
            let engine = AVAudioEngine()
            let node = AVAudioPlayerNode()
            guard engine.outputNode.outputFormat(forBus: 0).channelCount > 0 else { throw CocoaError(.fileReadUnknown) }
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: buffer.format)
            try engine.start()
            playback = engine
            player = node
            currentRate = rate
            node.play()
        }
        guard let player, currentRate == rate, playback?.isRunning == true else { throw CocoaError(.fileReadUnknown) }
        scheduled += 1
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self, weak player] _ in
            Task { @MainActor in
                guard let self, let player, self.player === player else { return }
                self.scheduled = max(0, self.scheduled - 1)
            }
        }
    }

    func mute() {
        recording?.inputNode.removeTap(onBus: 0)
        recording?.stop()
        recording = nil
    }

    func silence() {
        player?.stop()
        playback?.stop()
        player = nil
        playback = nil
        scheduled = 0
    }
}
