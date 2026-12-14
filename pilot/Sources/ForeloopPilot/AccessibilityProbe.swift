import AppKit
import Carbon.HIToolbox
import ForeloopCore
import SwiftUI

/// Checks the canon's accessibility floor in the running app: text contrast of at least 4.5:1 on every opaque
/// and frosted surface, focus rings of at least 3:1, and a VoiceOver name on every control and image in each layout.
/// Names are read from outside the app, as VoiceOver reads them: at each state the probe writes `ax-ready-<n>`
/// and waits for `scripts/ax-audit.swift` to write `ax-done-<n>`. It writes `accessibility-report.txt` and fails
/// when anything falls below the floor.
@MainActor
struct AccessibilityProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    private struct RGB { var r, g, b: Double }

    private func contrastResults() -> (report: [String], failures: [String]) {
        var report = ["Contrast (minimum 4.5:1 for text, 3:1 for focus rings)"]
        var failures: [String] = []
        for preset in LookPreset.allCases {
            for layout in WorkspaceLayout.allCases {
                var look = WorkspaceLook(preset)
                look.layout = layout
                let style = WorkspaceStyle(look: look)
                let name = "\(preset.name), \(layout.name)"
                let fill = resolve(style.collaborationFill, over: RGB(r: 1, g: 1, b: 1))
                let label = resolve(style.collaborationInk, over: fill)
                var checks = contrastPairs(style, look: look, layout: layout)
                checks.append(("selected collaboration control", ratio(label, fill), 4.5))
                for (pair, ratio, minimum) in checks {
                    let line = "\(name) | \(pair) | \(String(format: "%.2f", ratio)):1"
                    report.append(line)
                    if ratio < minimum { failures.append("Contrast below \(minimum):1: " + line) }
                }
            }
        }
        return (report, failures)
    }

    func checkContrast() throws {
        let (report, failures) = contrastResults()
        let lines = report + (failures.isEmpty ? ["Passed."] : failures)
        try lines.joined(separator: "\n").write(to: directory.appendingPathComponent("contrast-report.txt"),
                                               atomically: true, encoding: .utf8)
        if !failures.isEmpty {
            throw CocoaError(.validationMultipleErrors, userInfo: [
                NSLocalizedDescriptionKey: "Contrast below the floor in \(failures.count) pairs. See contrast-report.txt."
            ])
        }
    }

    func run() async throws {
        var (report, failures) = contrastResults()
        let startLayout = model.workspaceLayout
        let startPreset = model.look.preset
        var step = 0
        for preset in [LookPreset.midnightGlass, .paperStudio, .monoGrid] {
            model.selectLook(preset)
            let layouts = preset == .monoGrid ? [WorkspaceLayout.workstation] : WorkspaceLayout.allCases
            for layout in layouts {
                model.selectLayout(layout)
                for state in states(for: layout) {
                    state.apply(model)
                    try await Task.sleep(for: .milliseconds(350))
                    try await handOff(step, place: "\(preset.name), \(layout.name), \(state.name)")
                    state.reset(model)
                    step += 1
                }
            }
        }
        model.selectLook(startPreset)
        model.selectLayout(startLayout)
        try "\(step)".write(to: directory.appendingPathComponent("ax-finished"), atomically: true, encoding: .utf8)

        let findings = directory.appendingPathComponent("ax-findings.txt")
        for _ in 0..<50 where !FileManager.default.fileExists(atPath: findings.path) {
            try await Task.sleep(for: .milliseconds(100))
        }
        let names = try String(contentsOf: findings, encoding: .utf8)
        report.append("")
        report.append(contentsOf: names.split(separator: "\n", omittingEmptySubsequences: false).map(String.init))
        failures += names.split(separator: "\n").filter { $0.hasPrefix("Unnamed") || $0.hasPrefix("Unspoken") }
            .map(String.init)
        try await keyboardWalk(into: &report, failures: &failures)
        report.append("")
        report.append(failures.isEmpty ? "Passed." : "Failed: \(failures.count) findings.")
        try report.joined(separator: "\n").write(to: directory.appendingPathComponent("accessibility-report.txt"),
                                                 atomically: true, encoding: .utf8)
        guard failures.isEmpty else {
            throw CocoaError(.validationMultipleErrors, userInfo: [
                NSLocalizedDescriptionKey: "Accessibility floor not met: \(failures.count) findings. See accessibility-report.txt."
            ])
        }
    }

    // MARK: Contrast

    private func contrastPairs(_ style: WorkspaceStyle, look: WorkspaceLook, layout: WorkspaceLayout)
        -> [(String, Double, Double)] {
        if layout == .roadster {
            // The HUD draws only these pairs (`PilotTones`, the car's in every Look), each measured as it is drawn.
            let tones = PilotTones.roadster
            var pairs = tones.textPairs.map { ($0.0, hexRatio($0.1, $0.2), 4.5) }
            pairs += tones.boundaryPairs.map { ($0.0, hexRatio($0.1, $0.2), 3.0) }
            pairs += terminalPairs(tones.terminalLook(from: look))
            return pairs
        }
        let surfaces: [(String, Color)] = [("rail", style.rail), ("sidebar", style.sidebar), ("shell", style.shell),
                                           ("elevated", style.elevated), ("readout", style.consoleReadout)]
        var pairs: [(String, Double, Double)] = []
        for (surfaceName, surface) in surfaces {
            let base = resolve(surface, over: RGB(r: 1, g: 1, b: 1))
            pairs.append(("ink on \(surfaceName)", ratio(resolve(style.ink, over: base), base), 4.5))
            pairs.append(("secondary on \(surfaceName)", ratio(resolve(style.secondary, over: base), base), 4.5))
            pairs.append(("focus ring on \(surfaceName)", ratio(resolve(style.focus, over: base), base), 3))
        }
        for (surfaceName, surface) in [("sidebar", style.sidebar), ("elevated", style.elevated)] {
            let base = resolve(surface, over: RGB(r: 1, g: 1, b: 1))
            pairs.append(("alert text on \(surfaceName)", ratio(resolve(style.alert, over: base), base), 4.5))
        }
        let accent = resolve(style.accent, over: RGB(r: 1, g: 1, b: 1))
        pairs.append(("selected Space name on accent", ratio(resolve(style.accentInk, over: accent), accent), 4.5))
        pairs.append(("selected Space key on accent",
                      ratio(resolve(style.accentInk.opacity(0.9), over: accent), accent), 4.5))
        switch layout {
        case .silo:
            // The register's own pairs: plates, the mint selection and its fill, the waiting ink and the terminal.
            for plate in [SiloPalette.plate, SiloPalette.plate2, SiloPalette.plateHover] {
                pairs.append(("plate text on \(plate)", hexRatio(SiloPalette.ground, plate), 4.5))
            }
            pairs.append(("ink in a selected tile", hexRatio(SiloPalette.ink, SiloPalette.selectFill), 4.5))
            pairs.append(("labels in a selected tile", hexRatio(SiloPalette.dim, SiloPalette.selectFill), 4.5))
            pairs.append(("mint selection outline", hexRatio(SiloPalette.select, SiloPalette.selectFill), 3))
            pairs.append(("waiting ink on the ground", hexRatio(SiloPalette.wait, SiloPalette.ground), 4.5))
            pairs.append(("alert on the ground", hexRatio(SiloPalette.alert, SiloPalette.ground), 4.5))
            pairs += terminalPairs(SiloPalette.terminalLook(from: look))
        case .workstation:
            let ground = resolve(style.drawingSurface, over: RGB(r: 1, g: 1, b: 1))
            let field = resolve(style.rail, over: ground)
            let stamp = resolve(style.drawingStamp, over: ground)
            pairs.append(("reversed identification plate and selected index", ratio(ground, stamp), 4.5))
            pairs.append(("dimension labels on the dot field", ratio(resolve(style.mist, over: field), field), 4.5))
            pairs.append(("dimension lines on the dot field", ratio(resolve(style.bracket, over: field), field), 3))
            pairs.append(("instrument labels on the drawing surface", ratio(resolve(style.secondary, over: ground), ground), 4.5))
            pairs.append(("index focus ring on the drawing surface", ratio(resolve(style.focus, over: ground), ground), 3))
            pairs += terminalPairs(look)
        case .severance:
            pairs += terminalPairs(SeverancePalette.terminalLook(from: look))
            pairs.append(("terminal text on glass centre", hexRatio(SeverancePalette.ink, SeverancePalette.glassCentre), 4.5))
        case .roadster:
            break
        }
        return pairs
    }

    /// Terminal text on the opaque canvas, and on the frosted canvas with the brightest possible backdrop.
    private func terminalPairs(_ look: WorkspaceLook) -> [(String, Double, Double)] {
        let canvas = resolve(Color(hex: look.background), over: RGB(r: 1, g: 1, b: 1))
        let text = resolve(Color(hex: look.foreground), over: canvas)
        var pairs = [("terminal text on canvas", ratio(text, canvas), 4.5),
                     ("selected terminal text", look.selectionContrast, 4.5)]
        if look.opacity < 1 {
            // The thinnest canvas a Look may have (0.86), so a user's own opacity never drops below the floor.
            let frosted = resolve(Color(hex: look.background).opacity(0.86), over: RGB(r: 1, g: 1, b: 1))
            pairs.append(("terminal text on frosted canvas, white backdrop", ratio(text, frosted), 4.5))
        }
        return pairs
    }

    private func hexRatio(_ foreground: String, _ background: String) -> Double {
        ContrastChecker.contrastRatio(foregroundHex: foreground, backgroundHex: background) ?? 0
    }

    private func resolve(_ color: Color, over base: RGB) -> RGB {
        guard let ns = NSColor(color).usingColorSpace(.sRGB) else { return base }
        let a = Double(ns.alphaComponent)
        return RGB(r: Double(ns.redComponent) * a + base.r * (1 - a),
                   g: Double(ns.greenComponent) * a + base.g * (1 - a),
                   b: Double(ns.blueComponent) * a + base.b * (1 - a))
    }

    private func ratio(_ a: RGB, _ b: RGB) -> Double {
        func channel(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        func luminance(_ c: RGB) -> Double { 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b) }
        let (high, low) = (max(luminance(a), luminance(b)), min(luminance(a), luminance(b)))
        return (high + 0.05) / (low + 0.05)
    }

    // MARK: VoiceOver names

    private struct ProbeState {
        let name: String
        let apply: @MainActor (PilotModel) -> Void
        let reset: @MainActor (PilotModel) -> Void
    }

    private func states(for layout: WorkspaceLayout) -> [ProbeState] {
        var states = [ProbeState(name: "Instruments shown", apply: { $0.showSidebar = true; $0.showInlineMeters = false },
                                 reset: { _ in })]
        if layout == .severance {
            states.append(ProbeState(name: "meter details open", apply: { $0.showInlineMeters = true },
                                     reset: { $0.showInlineMeters = false }))
            // Every surface takes the CRT style in Severance (D-034), so a sheet and the inspector are read there too.
            states.append(ProbeState(name: "Explore agents open", apply: { $0.showExploreAgents() },
                                     reset: { $0.workspaceSheet = nil }))
            states.append(ProbeState(name: "Looks open", apply: { $0.showThemeInspector = true },
                                     reset: { $0.showThemeInspector = false }))
        } else {
            states.append(ProbeState(name: "Instruments hidden, meters open",
                                     apply: { $0.showSidebar = false; $0.showInlineMeters = true },
                                     reset: { $0.showSidebar = true; $0.showInlineMeters = false }))
        }
        if layout == .workstation {
            states.append(ProbeState(name: "Looks open", apply: { $0.showThemeInspector = true },
                                     reset: { $0.showThemeInspector = false }))
        }
        return states
    }

    // MARK: Keyboard

    /// With Keyboard navigation on in System Settings, Tabs through the chrome in each layout. At each stop the
    /// outside walker reads the focused element, as VoiceOver does, and photographs the window for the first few.
    /// The terminal takes Tab as shell input, so from there it presses Control-Tab, and it stops when focus comes
    /// back to a control it has seen. Every control in the order must have a name and the terminal must be in it.
    private func keyboardWalk(into report: inout [String], failures: inout [String]) async throws {
        report.append("")
        guard NSApp.isFullKeyboardAccessEnabled else {
            report.append("Keyboard: Full Keyboard Access is off for this run, so the Tab order was not walked.")
            return
        }
        model.selectLook(.midnightGlass)
        model.showSidebar = true
        var shot = 0
        let walks = WorkspaceLayout.allCases.map { ($0, false) } + [(WorkspaceLayout.workstation, true), (.severance, true)]
        for (layout, looks) in walks {
            model.selectLayout(layout)
            model.showThemeInspector = looks
            try await Task.sleep(for: .milliseconds(350))
            window.makeFirstResponder(nil)
            var order: [String] = []
            for _ in 0..<60 {
                // Tab through the chrome; once in the terminal, Control-Tab is the way on.
                let inTerminal = order.last == "terminal"
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    if let event = NSEvent.keyEvent(with: type, location: .zero,
                                                    modifierFlags: inTerminal ? [.control] : [],
                                                    timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: window.windowNumber, context: nil, characters: "\t",
                                                    charactersIgnoringModifiers: "\t", isARepeat: false,
                                                    keyCode: UInt16(kVK_Tab)) {
                        NSApp.sendEvent(event)
                    }
                }
                try await Task.sleep(for: .milliseconds(150))
                if window.firstResponder is ForeloopTerminalView {
                    if order.contains("terminal") { break }
                    order.append("terminal")
                    continue
                }
                let place = layout.rawValue + (looks ? "-looks" : "")
                let afterTerminal = order.contains("terminal")
                let photo = order.count < 3 || (afterTerminal && order.last == "terminal") ? "\(place)-focus-\(order.count + 1)" : "-"
                let name = try await focusedName(shot, photo: photo)
                shot += 1
                if order.contains(name) { break }
                if name.isEmpty { failures.append("Keyboard focus reached an unnamed element in \(layout.name)") }
                order.append(name.isEmpty ? "(unnamed)" : name)
            }
            if !order.contains("terminal") { failures.append("Keyboard focus never reached the terminal in \(layout.name)") }
            report.append("Keyboard order, \(layout.name)\(looks ? " with Looks open" : ""): "
                          + order.joined(separator: " → ").replacingOccurrences(of: "terminal →", with: "terminal ⌃⇥"))
        }
        model.showThemeInspector = false
        window.makeFirstResponder(model.activeSpace.terminalState?.attachedPlatformView)
    }

    /// Asks the outside walker for the focused element's spoken name, and for a photo named `photo` unless it is "-".
    private func focusedName(_ shot: Int, photo: String) async throws -> String {
        try "\(window.windowNumber) \(photo)".write(to: directory.appendingPathComponent("key-ready-\(shot)"),
                                                    atomically: true, encoding: .utf8)
        let done = directory.appendingPathComponent("key-done-\(shot)")
        for _ in 0..<50 where !FileManager.default.fileExists(atPath: done.path) {
            try await Task.sleep(for: .milliseconds(100))
        }
        return (try? String(contentsOf: done, encoding: .utf8)) ?? ""
    }

    /// Waits for the outside walker to read this state's accessibility tree.
    private func handOff(_ step: Int, place: String) async throws {
        try place.write(to: directory.appendingPathComponent("ax-ready-\(step)"), atomically: true, encoding: .utf8)
        let done = directory.appendingPathComponent("ax-done-\(step)")
        for _ in 0..<300 where !FileManager.default.fileExists(atPath: done.path) {
            try await Task.sleep(for: .milliseconds(100))
        }
        guard FileManager.default.fileExists(atPath: done.path) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [
                NSLocalizedDescriptionKey: "No accessibility walker answered for \(place). Run scripts/ax-audit.swift."
            ])
        }
    }
}
