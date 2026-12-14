import AVFoundation
import ForeloopCore
import Foundation
import Testing

@Test func cuesDecodeWithSoftEdgesHeadroomAndDistinctPhrases() throws {
    var waves = Set<Data>()
    for cue in RetroCue.allCases {
        let bytes = cue.wave()
        let player = try AVAudioPlayer(data: bytes)
        #expect((0.02...0.35).contains(player.duration))
        let samples = bytes.dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        #expect(samples.first == 0)
        #expect(samples.last == 0)
        let peak = samples.map { abs(Int($0)) }.max() ?? 0
        #expect((1...4200).contains(peak))
        waves.insert(bytes)
    }
    #expect(waves.count == RetroCue.allCases.count)
}

@Test func muteDeduplicationAndAttentionPriority() {
    var gate = CueGate()
    func play(_ cue: RetroCue, _ time: Double, enabled: Bool = true) -> Bool {
        gate.allow(cue, enabled: enabled, now: time)
    }
    for cue in RetroCue.allCases { #expect(!play(cue, 0, enabled: false)) }
    #expect(play(.send, 0))
    #expect(!play(.send, 0.24))
    #expect(play(.approval, 0.25))
    #expect(!play(.space, 0.30))
    #expect(!play(.approval, 0.77))
    #expect(play(.question, 1))
    #expect(play(.warning, 1.6))
    #expect(play(.send, 2))
    #expect(play(.complete, 2.01))
    #expect(!play(.complete, 2.45))
    #expect(play(.complete, 3))
}
