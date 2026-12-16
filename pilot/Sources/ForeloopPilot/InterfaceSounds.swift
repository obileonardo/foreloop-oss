import AVFoundation
import ForeloopCore
import SwiftUI

@MainActor
final class InterfaceSounds: ObservableObject {
    static let shared = InterfaceSounds()
    private let key = "foreloop.interfaceSounds"
    @Published private(set) var enabled: Bool
    private let output = CueOutput()
    private var sequence = 0
    private var gate = CueGate()
    private var takes: [RetroCue: Int] = [:]
    /// Follows the window, so a cue is always made from the layout on screen.
    var layout = WorkspaceLayout.workstation {
        didSet { if layout != oldValue || !prepared { prepare() } }
    }
    private var prepared = false
    private let probing = ProcessInfo.processInfo.arguments.contains("--probe-dir")

    private init() {
        enabled = BuildVariant.preferences.object(forKey: key) as? Bool ?? true
    }

    func toggle() {
        enabled.toggle()
        BuildVariant.preferences.set(enabled, forKey: key)
        if enabled {
            gate = CueGate()
            play(.enabled)
        } else {
            dispatch(nil)
        }
    }

    func play(_ cue: RetroCue) {
        guard gate.allow(cue, enabled: enabled || probing, now: ProcessInfo.processInfo.systemUptime) else { return }
        if probing { heard.append(cue) } else { dispatch(cue) }
    }

    /// What a check would have heard. Checks are silent.
    var heard: [RetroCue] = []

    /// Make the sounds heard most often once the window has settled, so a click never waits for one.
    private func prepare() {
        prepared = true
        guard !probing, enabled else { return }
        Task(priority: .utility) { [layout, output] in
            try? await Task.sleep(for: .seconds(2))
            for cue in RetroCue.allCases where cue.level == .frequent || cue.level == .navigation {
                guard self.layout == layout, enabled else { return }
                for take in 0..<cue.takes { await output.prepare(cue, layout: layout, take: take) }
            }
        }
    }

    private func dispatch(_ cue: RetroCue?) {
        sequence += 1
        var take = 0
        if let cue {
            take = takes[cue, default: 0] % cue.takes
            takes[cue] = take + 1
        }
        Task { [sequence, layout, take] in await output.play(cue, layout: layout, take: take, sequence: sequence) }
    }
}

// Keep device setup and sample synthesis off the terminal input path.
private actor CueOutput {
    private struct Clip: Hashable {
        let cue: RetroCue
        let layout: WorkspaceLayout
        let take: Int
    }

    /// A phrase may ring under the next one. More than this and the interface turns to mush.
    private static let voices = 3
    private var latest = 0
    private var playing: [AVAudioPlayer] = []
    private var clips: [Clip: Data] = [:]

    func play(_ cue: RetroCue?, layout: WorkspaceLayout, take: Int, sequence: Int) {
        guard sequence > latest else { return }
        latest = sequence
        guard let cue else {
            playing.forEach { $0.stop() }
            playing = []
            return
        }
        playing.removeAll { !$0.isPlaying }
        // The last sound steps back for the new one. Cutting it off would click.
        for player in playing { player.setVolume(0, fadeDuration: 0.09) }
        while playing.count >= Self.voices { playing.removeFirst().stop() }
        guard let next = try? AVAudioPlayer(data: data(cue, layout: layout, take: take)) else { return }
        playing.append(next)
        next.play()
    }

    func prepare(_ cue: RetroCue, layout: WorkspaceLayout, take: Int) {
        _ = data(cue, layout: layout, take: take)
    }

    private func data(_ cue: RetroCue, layout: WorkspaceLayout, take: Int) -> Data {
        if clips.keys.first(where: { $0.layout != layout }) != nil { clips = clips.filter { $0.key.layout == layout } }
        let clip = Clip(cue: cue, layout: layout, take: take)
        if let made = clips[clip] { return made }
        let made = cue.wave(layout, take: take)
        clips[clip] = made
        return made
    }
}

