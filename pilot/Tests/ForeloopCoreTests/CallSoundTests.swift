import AVFoundation
import Foundation
import Testing
@testable import ForeloopCore

/// Stands in for the Mac's sound devices. Nothing here opens a microphone or a speaker.
@MainActor
private final class FakeDevices {
    final class FakeEngine: CallSound.Player {
        var isRunning = true
        var buffers = 0
        func stop() { isRunning = false }
        func schedule(_ buffer: AVAudioPCMBuffer, played: @escaping @MainActor () -> Void) {
            buffers += 1
            played()
        }
    }

    var recorders: [FakeEngine] = []
    var players: [(engine: FakeEngine, rate: Double)] = []
    var available = true
    var inputChanged: @MainActor () -> Void = {}
    var outputChanged: @MainActor () -> Void = {}

    var devices: CallSound.Devices {
        .init(record: { [unowned self] _ in
            guard available else { throw CocoaError(.fileReadUnknown) }
            recorders.append(FakeEngine())
            return recorders[recorders.count - 1]
        }, play: { [unowned self] format in
            guard available else { throw CocoaError(.fileReadUnknown) }
            players.append((FakeEngine(), format.sampleRate))
            return players[players.count - 1].engine
        }, watch: { [unowned self] in (inputChanged, outputChanged) = ($0, $1) })
    }
}

private let second = Data(repeating: 1, count: 960)

@MainActor private func wait(_ ready: () -> Bool) async throws {
    for _ in 0..<200 where !ready() { try await Task.sleep(for: .milliseconds(5)) }
}

@MainActor @Test func aCallKeepsPlayingWhenTheSoundDeviceChanges() throws {
    let fake = FakeDevices()
    let sound = CallSound(devices: fake.devices, patience: .milliseconds(40))
    try sound.play(rate: 48_000, data: second)
    // Headphones go in: the engine stops with its device, or the Mac's default output becomes another one.
    fake.players[0].engine.isRunning = false
    try sound.play(rate: 48_000, data: second)
    #expect(fake.players.count == 2 && fake.players[1].engine.buffers == 1)
    fake.outputChanged()
    #expect(!fake.players[1].engine.isRunning)
    try sound.play(rate: 48_000, data: second)
    // The other person moves to a headset that records at another rate.
    try sound.play(rate: 24_000, data: second)
    #expect(fake.players.map(\.rate) == [48_000, 48_000, 48_000, 24_000] && fake.players[3].engine.buffers == 1)
}

@MainActor @Test func aCallWaitsForADeviceBeforeItGivesUp() async throws {
    let fake = FakeDevices()
    let sound = CallSound(devices: fake.devices, patience: .milliseconds(60))
    try sound.play(rate: 48_000, data: second)
    fake.available = false
    fake.outputChanged()
    try sound.play(rate: 48_000, data: second)
    fake.available = true
    try sound.play(rate: 48_000, data: second)
    #expect(fake.players.count == 2 && fake.players[1].engine.buffers == 1)
    fake.available = false
    fake.outputChanged()
    try sound.play(rate: 48_000, data: second)
    try await Task.sleep(for: .milliseconds(90))
    #expect(throws: (any Error).self) { try sound.play(rate: 48_000, data: second) }
}

@MainActor @Test func theMicrophoneMovesToTheNewDeviceAndStaysOffWhenMuted() async throws {
    let fake = FakeDevices()
    let sound = CallSound(devices: fake.devices, patience: .milliseconds(80))
    var lost = 0
    sound.lostMicrophone = { lost += 1 }
    try sound.start { _, _ in }
    for _ in 0..<3 { fake.inputChanged() }
    try await wait { fake.recorders.count > 1 }
    #expect(fake.recorders.count == 2 && !fake.recorders[0].isRunning && fake.recorders[1].isRunning && lost == 0)

    // A change that arrives just before Mute must not open the microphone again.
    fake.inputChanged()
    sound.mute()
    try await Task.sleep(for: .milliseconds(120))
    #expect(fake.recorders.count == 2 && !fake.recorders[1].isRunning && lost == 0)
    fake.inputChanged()
    try await Task.sleep(for: .milliseconds(60))
    #expect(fake.recorders.count == 2)

    try sound.start { _, _ in }
    fake.available = false
    fake.inputChanged()
    try await wait { lost > 0 }
    #expect(lost == 1 && fake.recorders.count == 3 && !fake.recorders[2].isRunning)
}
