import Foundation

/// How a layout turns a cue's phrase into sound. Each voice is made from what the layout looks built from.
package struct CueVoice: Sendable {
    /// One ringing mode of the struck material: a multiple of the note, its level and how long it rings.
    struct Mode: Sendable { let ratio, level, decay: Double }

    let modes: [Mode]
    /// Semitones added to the written phrase, then moved to the nearest degree of the scale.
    let transpose: Double
    let scale: [Int]
    let attack: Double
    /// How far apart the notes start, against their written length. Below one they overlap.
    let spread: Double
    /// Brief frequency fall at the start of a note, in semitones.
    let droop: Double
    /// A tube's hum heard through the note: cycles a second and depth.
    let flutter: (rate: Double, depth: Double)
    /// The touch of the control itself: level, centre frequency and length of a filtered noise burst.
    let touch: (level: Double, frequency: Double, decay: Double)
    /// The weight behind a surface that opens or closes.
    let body: (level: Double, frequency: Double, decay: Double)
    let drive: Double
    let lowCut, highCut: Double
    /// Early reflections as left delay, right delay and level.
    let room: [(Double, Double, Double)]
    let width: Double

    package static func of(_ layout: WorkspaceLayout) -> CueVoice {
        switch layout {
        case .severance: severance
        case .silo: silo
        case .workstation: workstation
        case .roadster: roadster
        }
    }

    /// Thick glass over a tube: clear, slightly sour, humming faintly as it settles.
    private static let severance = CueVoice(
        modes: [Mode(ratio: 1, level: 1, decay: 0.120), Mode(ratio: 2.32, level: 0.46, decay: 0.085),
                Mode(ratio: 4.25, level: 0.26, decay: 0.048), Mode(ratio: 6.63, level: 0.10, decay: 0.022)],
        transpose: 0, scale: [0, 2, 3, 5, 7, 8, 11], attack: 0.0035, spread: 1.1, droop: 0.30, flutter: (60, 0.22),
        touch: (0.20, 3_100, 0.005), body: (0.46, 124, 0.052), drive: 1.1, lowCut: 105, highCut: 6_800,
        room: [(0.011, 0.017, 0.26), (0.029, 0.023, 0.17), (0.047, 0.053, 0.10)], width: 0.35)

    /// Relays and worn steel keys heard through an old speaker.
    private static let silo = CueVoice(
        modes: [Mode(ratio: 1, level: 1, decay: 0.052), Mode(ratio: 2.756, level: 0.42, decay: 0.030),
                Mode(ratio: 5.404, level: 0.20, decay: 0.015)],
        transpose: -10, scale: [0, 2, 3, 5, 7, 9, 10], attack: 0.0012, spread: 1.0, droop: 0.05, flutter: (0, 0),
        touch: (0.85, 2_300, 0.0045), body: (0.80, 165, 0.032), drive: 2.4, lowCut: 190, highCut: 3_900,
        room: [(0.007, 0.007, 0.22), (0.019, 0.019, 0.12)], width: 0.06)

    /// A calibrated instrument: exact, dry and bright.
    private static let workstation = CueVoice(
        modes: [Mode(ratio: 1, level: 1, decay: 0.064), Mode(ratio: 2, level: 0.16, decay: 0.030),
                Mode(ratio: 3, level: 0.07, decay: 0.018)],
        transpose: 4, scale: [0, 2, 4, 5, 7, 9, 11], attack: 0.0018, spread: 0.95, droop: 0, flutter: (0, 0),
        touch: (0.42, 4_300, 0.0026), body: (0.26, 240, 0.020), drive: 1.0, lowCut: 140, highCut: 9_500,
        room: [(0.005, 0.008, 0.10)], width: 0.18)

    /// Cabin chimes in a quiet electric car: low, soft and wide.
    private static let roadster = CueVoice(
        modes: [Mode(ratio: 1, level: 1, decay: 0.210), Mode(ratio: 1.5, level: 0.17, decay: 0.150),
                Mode(ratio: 2, level: 0.12, decay: 0.085), Mode(ratio: 0.5, level: 0.34, decay: 0.170)],
        transpose: -8, scale: [0, 2, 4, 6, 7, 9, 11], attack: 0.0095, spread: 1.35, droop: 0, flutter: (0, 0),
        touch: (0.05, 900, 0.012), body: (0.75, 62, 0.085), drive: 1.0, lowCut: 45, highCut: 3_600,
        room: [(0.013, 0.021, 0.22), (0.037, 0.031, 0.15), (0.061, 0.071, 0.09)], width: 0.55)
}

/// What a cue does, which shapes its touch and weight the same way in every layout.
package enum CueGesture: Sendable {
    /// Heard constantly, so it stays the shortest and quietest.
    case tick
    case open, close, choose, add, remove, commit, alert, finish
}

/// Loudness aims in decibels after ear weighting, so quiet and prominent cues keep their distance in every voice.
package enum CueLevel: Double, Sendable {
    case frequent = -40.5, navigation = -37.5, outcome = -32, arrival = -28, attention = -27
}

package enum CueSynth {
    package static let sampleRate = 44_100
    /// No cue may peak above this, however sharp its touch.
    package static let ceiling = 0.24

    /// Left and right samples for one phrase. `take` gives repeats a slightly different touch.
    package static func render(
        _ notes: [(midi: Double, milliseconds: Double)], gesture: CueGesture, level: CueLevel,
        voice: CueVoice, seed: UInt64, take: Int = 0
    ) -> (left: [Double], right: [Double]) {
        let rate = Double(sampleRate)
        var random = Noise(state: seed &* 0x9E37_79B9_7F4A_7C15 &+ UInt64(take) &* 0xBF58_476D_1CE4_E5B9 &+ 1)
        let cents = take == 0 ? 0 : random.next() * 9
        let written = notes.reduce(0) { $0 + $1.milliseconds } / 1000
        let ring = gesture == .tick ? 0.5 : gesture == .alert || gesture == .finish ? 1.35 : 1.0
        let tail = min(0.42, (voice.modes.map(\.decay).max() ?? 0.1) * ring * 3.2 + 0.03)
        let count = Int(rate * (written * voice.spread + tail))
        var dry = [Double](repeating: 0, count: count)

        var start = 0.0
        var last = 0.0
        for (index, note) in notes.enumerated() {
            defer { start += note.milliseconds / 1000 * voice.spread }
            guard note.midi > 0 else { continue }
            last = start
            let frequency = 440 * pow(2, (voice.pitch(note.midi) + cents / 100 - 69) / 12)
            // Later notes carry the phrase, so the ear lands on the last one.
            let weight = 0.72 + 0.28 * Double(index + 1) / Double(notes.count)
            strike(&dry, at: start, frequency: frequency, weight: weight, ring: ring, voice: voice)
            if gesture != .tick || index == 0 {
                touch(&dry, at: start, level: voice.touch.level * (index == 0 ? 1 : 0.45), voice: voice, random: &random)
            }
        }
        switch gesture {
        case .open: thump(&dry, at: 0, from: 0.82, to: 1.18, level: voice.body.level, voice: voice)
        case .close: thump(&dry, at: last, from: 1.22, to: 0.74, level: voice.body.level * 1.1, voice: voice)
        case .add: touch(&dry, at: last + 0.024, level: voice.touch.level * 0.8, voice: voice, random: &random)
        case .remove: thump(&dry, at: last, from: 1.5, to: 0.6, level: voice.body.level * 0.55, voice: voice)
        case .commit:
            thump(&dry, at: last, from: 1.05, to: 0.9, level: voice.body.level * 0.9, voice: voice)
            touch(&dry, at: last + 0.038, level: voice.touch.level * 0.6, voice: voice, random: &random)
        case .alert: thump(&dry, at: 0, from: 1, to: 1, level: voice.body.level * 0.7, voice: voice)
        case .finish: thump(&dry, at: last, from: 1, to: 0.95, level: voice.body.level * 0.6, voice: voice)
        case .tick, .choose: break
        }

        for index in dry.indices { dry[index] = tanh(dry[index] * voice.drive * 0.5) / voice.drive * 2 }
        var left = dry
        var right = dry
        for (near, far, gain) in voice.room {
            let a = Int(near * rate), b = Int(far * rate)
            for index in dry.indices {
                if index >= a { left[index] += dry[index - a] * gain * (1 - voice.width * 0.4) }
                if index >= b { right[index] += dry[index - b] * gain * (1 + voice.width * 0.2) }
            }
        }
        for pass in [true, false] {
            var channel = pass ? left : right
            Filter.highPass(voice.lowCut, rate).run(&channel)
            Filter.lowPass(voice.highCut, rate).run(&channel)
            let release = min(count, Int(rate * 0.028))
            for index in 0..<release {
                let x = Double(index) / Double(release)
                channel[count - 1 - index] *= x * x * (3 - 2 * x)
            }
            channel[0] = 0
            channel[count - 1] = 0
            if pass { left = channel } else { right = channel }
        }
        let trim = take == 0 ? 0 : random.next() * 0.7
        let gain = pow(10, (level.rawValue + trim - loudness(left, right)) / 20)
        let peak = max(left.map(abs).max() ?? 0, right.map(abs).max() ?? 0)
        let safe = min(gain, ceiling / max(peak, 1e-9))
        return (left.map { $0 * safe }, right.map { $0 * safe })
    }

    /// The loudest 50 ms after ear weighting, in decibels. Short cues are judged by their strongest moment.
    package static func loudness(_ left: [Double], _ right: [Double]) -> Double {
        let rate = Double(sampleRate)
        var mid = zip(left, right).map { ($0 + $1) / 2 }
        Filter.highPass(180, rate).run(&mid)
        Filter.shelf(1_700, gain: 4, rate).run(&mid)
        let window = min(mid.count, Int(rate * 0.05))
        var sum = mid.prefix(window).reduce(0) { $0 + $1 * $1 }
        var best = sum
        for index in stride(from: window, to: mid.count, by: 1) {
            sum += mid[index] * mid[index] - mid[index - window] * mid[index - window]
            best = max(best, sum)
        }
        return 10 * log10(max(best / Double(max(window, 1)), 1e-12))
    }

    private static func strike(
        _ out: inout [Double], at start: Double, frequency: Double, weight: Double, ring: Double, voice: CueVoice
    ) {
        let rate = Double(sampleRate)
        let first = Int(start * rate)
        for mode in voice.modes where frequency * mode.ratio < voice.highCut * 1.6 {
            let decay = mode.decay * ring
            var phase = 0.0
            for frame in 0..<min(out.count - first, Int(decay * 7 * rate)) {
                let time = Double(frame) / rate
                let bend = voice.droop == 0 ? 1 : pow(2, voice.droop * exp(-time / 0.018) / 12)
                phase += 2 * Double.pi * frequency * mode.ratio * bend / rate
                let rise = time < voice.attack ? 0.5 - 0.5 * cos(Double.pi * time / voice.attack) : 1
                let hum = 1 - voice.flutter.depth * (0.5 - 0.5 * cos(2 * Double.pi * voice.flutter.rate * time))
                out[first + frame] += sin(phase) * rise * hum * exp(-time / decay) * mode.level * weight
            }
        }
    }

    private static func touch(
        _ out: inout [Double], at start: Double, level: Double, voice: CueVoice, random: inout Noise
    ) {
        let rate = Double(sampleRate)
        let first = Int(start * rate)
        guard first < out.count else { return }
        var burst = (0..<min(out.count - first, Int(voice.touch.decay * 8 * rate))).map { frame in
            random.next() * exp(-Double(frame) / rate / voice.touch.decay)
        }
        Filter.bandPass(voice.touch.frequency, rate).run(&burst)
        for (frame, value) in burst.enumerated() { out[first + frame] += value * level * 2.2 }
    }

    private static func thump(
        _ out: inout [Double], at start: Double, from: Double, to: Double, level: Double, voice: CueVoice
    ) {
        let rate = Double(sampleRate)
        let first = Int(start * rate)
        let decay = voice.body.decay
        var phase = 0.0
        for frame in 0..<max(0, min(out.count - first, Int(decay * 7 * rate))) {
            let time = Double(frame) / rate
            let glide = to + (from - to) * exp(-time / (decay * 0.8))
            phase += 2 * Double.pi * voice.body.frequency * glide / rate
            out[first + frame] += sin(phase) * min(1, time / 0.003) * exp(-time / decay) * level
        }
    }

    /// Repeatable noise, so a cue sounds the same on every Mac and in every test.
    private struct Noise {
        var state: UInt64
        mutating func next() -> Double {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Double(Int64(bitPattern: state)) / Double(Int64.max)
        }
    }

    private struct Filter {
        let b0, b1, b2, a1, a2: Double

        func run(_ samples: inout [Double]) {
            var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
            for index in samples.indices {
                let x = samples[index]
                let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
                (x2, x1, y2, y1) = (x1, x, y1, y)
                samples[index] = y
            }
        }

        private static func angle(_ frequency: Double, _ rate: Double, q: Double) -> (Double, Double) {
            let w = 2 * Double.pi * min(frequency, rate * 0.45) / rate
            return (cos(w), sin(w) / (2 * q))
        }

        static func lowPass(_ frequency: Double, _ rate: Double) -> Filter {
            let (c, a) = angle(frequency, rate, q: 0.707)
            return Filter(b0: (1 - c) / 2 / (1 + a), b1: (1 - c) / (1 + a), b2: (1 - c) / 2 / (1 + a),
                          a1: -2 * c / (1 + a), a2: (1 - a) / (1 + a))
        }

        static func highPass(_ frequency: Double, _ rate: Double) -> Filter {
            let (c, a) = angle(frequency, rate, q: 0.707)
            return Filter(b0: (1 + c) / 2 / (1 + a), b1: -(1 + c) / (1 + a), b2: (1 + c) / 2 / (1 + a),
                          a1: -2 * c / (1 + a), a2: (1 - a) / (1 + a))
        }

        static func bandPass(_ frequency: Double, _ rate: Double) -> Filter {
            let (c, a) = angle(frequency, rate, q: 1.1)
            return Filter(b0: a / (1 + a), b1: 0, b2: -a / (1 + a), a1: -2 * c / (1 + a), a2: (1 - a) / (1 + a))
        }

        static func shelf(_ frequency: Double, gain: Double, _ rate: Double) -> Filter {
            let (c, a) = angle(frequency, rate, q: 0.707)
            let g = pow(10, gain / 40), r = 2 * g.squareRoot() * a
            let n = (g + 1) - (g - 1) * c + r
            return Filter(b0: g * ((g + 1) + (g - 1) * c + r) / n, b1: -2 * g * ((g - 1) + (g + 1) * c) / n,
                          b2: g * ((g + 1) + (g - 1) * c - r) / n,
                          a1: 2 * ((g - 1) - (g + 1) * c) / n, a2: ((g + 1) - (g - 1) * c - r) / n)
        }
    }
}

extension CueVoice {
    /// Move a written note into this layout's register and key, keeping its direction in the phrase.
    func pitch(_ midi: Double) -> Double {
        let target = midi + transpose
        let octave = (target / 12).rounded(.down) * 12
        let options = (scale + scale.map { $0 + 12 } + scale.map { $0 - 12 }).map { octave + Double($0) }
        return options.min { abs($0 - target) < abs($1 - target) } ?? target
    }
}
