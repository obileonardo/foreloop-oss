import AVFoundation
@testable import ForeloopCore
import Foundation
import Testing

private func channels(_ wave: Data) -> (left: [Double], right: [Double]) {
    let samples = wave.dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
    let scaled = samples.map { Double($0) / 32767 }
    return (stride(from: 0, to: scaled.count, by: 2).map { scaled[$0] }, stride(from: 1, to: scaled.count, by: 2).map { scaled[$0] })
}

/// Every cue in every layout, made once. Sound is slow to make without optimisation.
private let waves: [WorkspaceLayout: [RetroCue: Data]] = Dictionary(uniqueKeysWithValues: WorkspaceLayout.allCases.map { layout in
    (layout, Dictionary(uniqueKeysWithValues: RetroCue.allCases.map { ($0, $0.wave(layout)) }))
})

@Test(arguments: WorkspaceLayout.allCases)
func everyCueIsSafeBalancedAndItsOwn(layout: WorkspaceLayout) throws {
    let made = try #require(waves[layout])
    for cue in RetroCue.allCases {
        let bytes = try #require(made[cue])
        let player = try AVAudioPlayer(data: bytes)
        #expect((0.05...0.95).contains(player.duration), "\(cue)")
        let (left, right) = channels(bytes)
        #expect(left.first == 0 && right.first == 0 && left.last == 0 && right.last == 0, "\(cue)")
        let peak = max(left.map(abs).max() ?? 0, right.map(abs).max() ?? 0)
        #expect(peak > 0.005 && peak <= CueSynth.ceiling + 0.001, "\(cue)")
        // A sharp touch can reach the ceiling first, which leaves a cue quieter than its aim and never louder.
        let heard = CueSynth.loudness(left, right)
        #expect(heard <= cue.level.rawValue + 0.3 && heard >= cue.level.rawValue - 3, "\(cue) \(heard)")
    }
    #expect(Set(made.values).count == RetroCue.allCases.count)
    #expect(made[.send] == RetroCue.send.wave(layout), "A cue must sound the same every time it is made")
}

@Test func layoutsNeverShareASound() {
    for cue in RetroCue.allCases {
        #expect(Set(waves.values.compactMap { $0[cue] }).count == WorkspaceLayout.allCases.count, "\(cue)")
    }
}

@Test func frequentCuesVaryWithoutGettingLouder() {
    for cue in RetroCue.allCases where cue.takes > 1 {
        let takes = (0..<cue.takes).map { cue.wave(.severance, take: $0) }
        #expect(Set(takes).count == cue.takes, "\(cue)")
        for take in takes {
            let (left, right) = channels(take)
            #expect(abs(CueSynth.loudness(left, right) - cue.level.rawValue) < 1.1, "\(cue)")
        }
    }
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
