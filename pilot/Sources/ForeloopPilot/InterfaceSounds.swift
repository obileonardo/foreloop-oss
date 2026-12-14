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
        guard !probing, gate.allow(cue, enabled: enabled, now: ProcessInfo.processInfo.systemUptime) else { return }
        dispatch(cue)
    }

    private func dispatch(_ cue: RetroCue?) {
        sequence += 1
        Task { [sequence] in await output.play(cue, sequence: sequence) }
    }
}

// Keep device setup and sample synthesis off the terminal input path.
private actor CueOutput {
    private var latest = 0
    private var player: AVAudioPlayer?
    private var clips: [RetroCue: Data] = [:]

    func play(_ cue: RetroCue?, sequence: Int) {
        guard sequence > latest else { return }
        latest = sequence
        player?.stop()
        player = nil
        guard let cue else { return }
        if clips[cue] == nil { clips[cue] = cue.wave() }
        guard let data = clips[cue], let next = try? AVAudioPlayer(data: data) else { return }
        player = next
        next.play()
    }
}

struct SoundControl: View {
    @ObservedObject private var audio = InterfaceSounds.shared
    let style: WorkspaceStyle
    private static let on = icon("volume-2")
    private static let off = icon("volume-x")

    private static func icon(_ name: String) -> NSImage? {
        Bundle.module.url(forResource: name, withExtension: "svg", subdirectory: "Glyphs")
            .flatMap { NSImage(contentsOf: $0) }
    }

    var body: some View {
        Button {
            audio.toggle()
        } label: {
            Group {
                if let image = audio.enabled ? Self.on : Self.off {
                    Image(nsImage: image).renderingMode(.template).resizable().scaledToFit()
                        .frame(width: 17, height: 17)
                } else {
                    Text(audio.enabled ? InterfaceLanguage.text("On") : InterfaceLanguage.text("Off")).font(style.uiFont(size: 10))
                }
            }
            .foregroundStyle(audio.enabled ? style.ink : style.secondary)
            .frame(width: 30, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(InterfaceLanguage.text("Sound effects"))
        .accessibilityIdentifier("foreloop.sound")
        .accessibilityValue(audio.enabled ? InterfaceLanguage.text("On") : InterfaceLanguage.text("Off"))
        .help(audio.enabled ? InterfaceLanguage.text("Mute sound effects") : InterfaceLanguage.text("Turn on sound effects"))
    }
}
