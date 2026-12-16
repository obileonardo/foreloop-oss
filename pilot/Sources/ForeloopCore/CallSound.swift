import AVFoundation
import CoreAudio

/// A call's sound. Capture stays independent of playback so muting removes the input tap immediately. Either side
/// carries on when its device changes: headphones plugged in or out, or another choice in Sound settings.
@MainActor
package final class CallSound {
    /// One running engine. It stops by itself when its device goes away.
    @MainActor package protocol Engine: AnyObject {
        var isRunning: Bool { get }
        func stop()
    }

    @MainActor package protocol Player: Engine {
        func schedule(_ buffer: AVAudioPCMBuffer, played: @escaping @MainActor () -> Void)
    }

    /// Makes engines on the current devices, and says when the current input or output becomes another one.
    package struct Devices {
        package var record: @MainActor (_ submit: @escaping @Sendable (Int, Data) -> Void) throws -> any Engine
        package var play: @MainActor (_ format: AVAudioFormat) throws -> any Player
        package var watch: @MainActor (_ input: @escaping @MainActor () -> Void, _ output: @escaping @MainActor () -> Void) -> Void

        package init(record: @escaping @MainActor (@escaping @Sendable (Int, Data) -> Void) throws -> any Engine,
                     play: @escaping @MainActor (AVAudioFormat) throws -> any Player,
                     watch: @escaping @MainActor (@escaping @MainActor () -> Void, @escaping @MainActor () -> Void) -> Void) {
            (self.record, self.play, self.watch) = (record, play, watch)
        }
    }

    /// The microphone could not be brought back on any device.
    package var lostMicrophone: () -> Void = {}

    private let devices: Devices
    /// A device that is being swapped can refuse for a moment, so a failure has to last this long to count.
    private let patience: Duration
    private var recording: (any Engine)?
    private var submit: (@Sendable (Int, Data) -> Void)?
    private var restart: Task<Void, Never>?
    private var player: (any Player)?
    private var currentRate = 0
    /// Sounds handed to the player that it has not finished.
    package private(set) var scheduled = 0
    private var failingSince: ContinuousClock.Instant?
    private var watching = false

    package init(devices: Devices = .system, patience: Duration = .seconds(4)) {
        self.devices = devices
        self.patience = patience
    }

    package static func mayRecord() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .audio)
        default: false
        }
    }

    package func start(_ submit: @escaping @Sendable (Int, Data) -> Void) throws {
        mute()
        watch()
        recording = try devices.record(submit)
        self.submit = submit
    }

    private func watch() {
        guard !watching else { return }
        watching = true
        devices.watch({ [weak self] in self?.inputChanged() }, { [weak self] in self?.stopPlaying() })
    }

    private func inputChanged() {
        guard submit != nil else { return }
        recording?.stop()
        recording = nil
        restart?.cancel()
        restart = Task { [weak self, patience] in
            let start = ContinuousClock.now
            repeat {
                // Changes come in bursts while a device settles.
                do { try await Task.sleep(for: min(.milliseconds(250), patience / 4)) } catch { return }
                guard let self, let submit = self.submit else { return }
                if let engine = try? self.devices.record(submit) {
                    self.recording = engine
                    return
                }
            } while .now - start < patience
            self?.mute()
            self?.lostMicrophone()
        }
    }

    package func play(rate: Int, data: Data) throws {
        guard scheduled < 4 else { return }
        guard let buffer = Self.decode(rate: rate, data: data) else { throw CocoaError(.fileReadCorruptFile) }
        // The engine stopped with its device, or the other person moved to a microphone with another rate.
        if let player, !player.isRunning || currentRate != rate { stopPlaying() }
        if player == nil {
            watch()
            do {
                player = try devices.play(buffer.format)
                currentRate = rate
                failingSince = nil
            } catch {
                let since = failingSince ?? .now
                failingSince = since
                guard .now - since < patience else { throw error }
                return
            }
        }
        guard let player else { return }
        scheduled += 1
        player.schedule(buffer) { [weak self, weak player] in
            guard let self, let player, self.player === player else { return }
            self.scheduled = max(0, self.scheduled - 1)
        }
    }

    package func mute() {
        restart?.cancel()
        restart = nil
        submit = nil
        recording?.stop()
        recording = nil
    }

    private func stopPlaying() {
        player?.stop()
        player = nil
        scheduled = 0
    }

    package func silence() {
        stopPlaying()
        failingSince = nil
    }

    package nonisolated static func encode(_ buffer: AVAudioPCMBuffer) -> Data? {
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

    package nonisolated static func decode(rate: Int, data: Data) -> AVAudioPCMBuffer? {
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
}

extension CallSound.Devices {
    /// The Mac's default input and output.
    package static var system: Self {
        Self(record: { try Recorder($0) }, play: { try Speaker($0) }, watch: { input, output in
            for (selector, change) in [(kAudioHardwarePropertyDefaultInputDevice, input), (kAudioHardwarePropertyDefaultOutputDevice, output)] {
                var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                         mElement: kAudioObjectPropertyElementMain)
                AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { _, _ in
                    MainActor.assumeIsolated { change() }
                }
            }
            // A device that stays can still change its rate or channels, which stops the engine that records from it.
            NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { if Recorder.current?.isRunning == false { input() } }
            }
        })
    }

    private final class Recorder: CallSound.Engine {
        static weak var current: Recorder?
        private let engine = AVAudioEngine()
        var isRunning: Bool { engine.isRunning }

        init(_ submit: @escaping @Sendable (Int, Data) -> Void) throws {
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.channelCount > 0, format.commonFormat == .pcmFormatFloat32, !format.isInterleaved,
                  (8_000...192_000).contains(format.sampleRate) else { throw CocoaError(.fileReadUnknown) }
            Self.tap(input, submit: submit)
            do { try engine.start() } catch {
                input.removeTap(onBus: 0)
                throw error
            }
            Self.current = self
        }

        // AVAudioEngine invokes the tap on an audio thread, never assume main-actor isolation here.
        private nonisolated static func tap(_ input: AVAudioInputNode, submit: @escaping @Sendable (Int, Data) -> Void) {
            input.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
                if let pcm = CallSound.encode(buffer) { submit(Int(buffer.format.sampleRate), pcm) }
            }
        }

        func stop() {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
    }

    private final class Speaker: CallSound.Player {
        private let engine = AVAudioEngine()
        private let node = AVAudioPlayerNode()
        var isRunning: Bool { engine.isRunning }

        init(_ format: AVAudioFormat) throws {
            guard engine.outputNode.outputFormat(forBus: 0).channelCount > 0 else { throw CocoaError(.fileReadUnknown) }
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            try engine.start()
            node.play()
        }

        func schedule(_ buffer: AVAudioPCMBuffer, played: @escaping @MainActor () -> Void) {
            node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { _ in Task { @MainActor in played() } }
        }

        func stop() {
            node.stop()
            engine.stop()
        }
    }
}
