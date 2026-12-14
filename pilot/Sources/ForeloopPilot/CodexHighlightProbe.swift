import AppKit
import IOSurface
import ForeloopCore
import GhosttyTerminal

/// Replays Codex 0.175.0's SGR colors in a real, retained Ghostty PTY. The local fixture launches no provider.
@MainActor
struct CodexHighlightProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    private var agent: AgentSurface {
        if ProcessInfo.processInfo.arguments.contains("--probe-grok-picker") { return .grok }
        if ProcessInfo.processInfo.arguments.contains("--probe-claude-prompt") { return .claude }
        return .codex
    }

    private var fresh: String? {
        if ProcessInfo.processInfo.arguments.contains("--probe-highlight-fresh-silo") { return "silo" }
        if ProcessInfo.processInfo.arguments.contains("--probe-highlight-fresh-paper") { return "paper" }
        if ProcessInfo.processInfo.arguments.contains("--probe-highlight-fresh-roadster") { return "roadster" }
        return nil
    }

    private var bands: [(String, String, String?)] {
        if agent != .codex {
            let grok = agent == .grok
            let surface = grok ? "48;2;20;20;20" : "48;2;55;55;55"
            return [
                (grok ? "Resume session" : "Submitted prompt", surface, "38;2;238;238;238"),
                ("Muted text", surface, grok ? "38;2;104;104;104" : "38;2;224;224;224"),
                ("Indexed", grok ? "48;5;233" : "48;5;237", "38;5;255"),
                ("Diff removal", "48;2;135;62;62", nil),
                ("Diff addition", "48;2;58;103;72", nil),
                ("Other agent", grok ? "48;2;55;55;55" : "48;2;20;20;20", nil),
                ("Diagnostic", "48;2;154;58;82", nil)
            ]
        }
        let light = fresh == "paper", dark = fresh == "roadster"
        let road = rgb(PilotTones.roadster.terminal)[0]
        let low = Int(Double(road) * 0.88 + 30.6), high = Int(Double(road) * 0.84 + 40.8)
        let silo = fresh == "silo"
        let approval = light ? "48;2;244;244;244" : dark ? "48;2;\(low);\(low);\(low)" : silo ? "48;2;34;48;44" : "48;2;34;95;125"
        let prompt = light ? "48;2;249;249;249" : dark ? "48;2;\(high);\(high);\(high)" : silo ? "48;2;44;57;54" : "48;2;44;102;131"
        return [
        ("Approval", approval, nil), ("Prompt", prompt, nil),
        ("Selected", light ? "48;2;164;205;251" : "48;2;99;168;248", "38;2;0;0;46"),
        ("Indexed surface", light ? "48;5;255" : dark ? "48;5;234" : silo ? "48;5;236" : "48;5;24", nil),
        ("Indexed selected", light ? "48;5;153" : "48;5;75", "38;5;232"), ("Diff removal", "48;2;135;62;62", nil),
        ("Diff addition", "48;2;58;103;72", nil), ("Rose diagnostic", "48;2;154;58;82", nil),
        ("Retained pale ink", approval, "38;2;171;239;242"),
        ("Retained dark ink", prompt, "38;2;20;22;26"),
        ("Blue link ink", "48;2;19;22;29", "38;2;99;168;248"),
        ("Indexed prompt", light ? "48;5;231" : dark ? "48;5;235" : silo ? "48;5;237" : "48;5;24", nil)
        ]
    }

    func run(baseline: Bool) async throws {
        let initialLayout: WorkspaceLayout = fresh == "paper" ? .workstation : fresh == "roadster" ? .roadster : fresh == "silo" ? .silo : .severance
        model.selectLook(fresh == "paper" ? .paperStudio : .midnightGlass)
        model.selectLayout(initialLayout)
        model.selectSpace(id: agent.rawValue)
        let runtime = model.activeSpace
        runtime.updateResolution(CLIResolution(binaryPath: "/bin/zsh"))
        model.startSpace(id: runtime.id, overrideArguments: ["-f"], workingDirectory: directory.path)
        if !ProcessInfo.processInfo.arguments.contains("--probe-background") {
            window.level = .floating
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
        let compact = ProcessInfo.processInfo.arguments.contains("--probe-highlight-compact")
        let size = compact ? NSSize(width: 1024, height: 680) : NSSize(width: 1440, height: 900)
        window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
        for _ in 0..<30 where runtime.terminalStatus != .open { try await Task.sleep(for: .milliseconds(100)) }
        guard runtime.terminalStatus == .open, let state = runtime.terminalState, let surface = state.surface,
              let view = state.attachedPlatformView as? ForeloopTerminalView else { throw failure("Missing local Codex fixture") }
        if baseline {
            view.agentLaunchGround = nil
            view.agentHighlightColors = nil
        }
        let samplesText = agent != .codex ? ["Review the changes", "No matches", "Search for a session", "Removed line", "Added line", "Unrelated surface", "Review warning"] : ["Would you like to run this command?", "Check the local changes", "1. Yes, proceed", "Review this change", "2. Keep editing", "Removed line", "Added line", "Diagnostic", "Review the pending command", "Read the previous message", "Open the project guide", "Read previous changes"]
        let scene = zip(bands, samplesText).map { band, sample in
            let (label, fill, ink) = band
            return "\u{1b}[" + fill + (ink.map { ";" + $0 } ?? "") + "m" + label.padding(toLength: 20, withPad: " ", startingAt: 0)
                + "  █       " + sample.padding(toLength: 44, withPad: " ", startingAt: 0) + "\u{1b}[0m"
        }.joined(separator: "\r\n")
        let data = URL(fileURLWithPath: "bands.ansi", relativeTo: directory)
        try ("\u{1b}[2J\u{1b}[H" + scene + "\r\n").write(to: data, atomically: true, encoding: .utf8)
        let marker = directory.appendingPathComponent("retained-input.txt")
        guard state.paste(text: " /bin/cat bands.ansi; read -r receipt; print -r -- \"$receipt\" > retained-input.txt"),
              state.sendKey(.enter) else { throw failure("Fixture could not draw") }
        var samples = [String: [[String: [Int]]]]()
        let stages: [(WorkspaceLayout, String)] = fresh != nil ? [(initialLayout, "fresh"), (.severance, "reference")] : [(.severance, "severance"), (.workstation, "workstation"),
            (.workstation, "workstation-paper"), (.roadster, "roadster"), (.silo, "silo"), (.severance, "restored"), (.roadster, "explicit-palette")]
        for (layout, name) in stages {
            model.selectLook(name == "workstation-paper" || name == "fresh" && fresh == "paper" ? .paperStudio : .midnightGlass)
            model.selectLayout(layout)
            if name == "explicit-palette" { model.look.ansiPalette = SiloPalette.terminalANSIPalette }
            if name == "severance" || name == "fresh" {
                try await Task.sleep(for: .milliseconds(400))
                view.agentHighlightColors = nil
                try await Task.sleep(for: .milliseconds(200))
                let image = try await capture("unmodified")
                guard let read = view.screenRows?() else { throw failure("No baseline") }
                let bounds = view.convert(view.bounds, to: nil)
                samples["unmodified"] = try bands.map { label, _, _ in
                    guard let row = read.rows.firstIndex(where: { $0.hasPrefix(label) }) else { throw failure("Missing baseline row") }
                    return ["fill": try pixel(image, bounds: bounds, read: read, row: row, column: 68),
                            "text": try pixel(image, bounds: bounds, read: read, row: row, column: 22.5)]
                }
                if !baseline { view.updateAgentColors(layout: layout, look: model.look) }
            }
            try await Task.sleep(for: .milliseconds(700))
            guard state.surface === surface, runtime.terminalState === state, let read = view.screenRows?() else { throw failure("Terminal changed") }
            if name == "severance", let parent = view.layer, let raw = parent.contents as? IOSurface, let grid = state.surfaceSize {
                var lines = ["layer \(type(of: parent)) surface \(raw.width)x\(raw.height) geom \(read.firstCell) cell \(read.cellSize) grid \(grid.cellWidthPixels)x\(grid.cellHeightPixels) scale \(parent.contentsScale) format \(String(raw.pixelFormat, radix: 16))"]
                raw.lock(options: .readOnly, seed: nil)
                if raw.bytesPerElement == 4 {
                    let base = raw.baseAddress.assumingMemoryBound(to: UInt8.self)
                    for (label, _, _) in bands {
                        guard let row = read.rows.firstIndex(where: { $0.hasPrefix(label) }) else { continue }
                        let y = Int((read.firstCell.y + read.cellSize.height * (CGFloat(row) - 0.25)) * parent.contentsScale)
                        let x = Int((read.firstCell.x + read.cellSize.width * 68) * parent.contentsScale)
                        if y >= 0 && y < raw.height && x >= 0 && x < raw.width {
                            let i = y * raw.bytesPerRow + x * 4
                            lines.append("\(label) \(x) \(y) \([base[i+2], base[i+1], base[i], base[i+3]])")
                        }
                    }
                }
                raw.unlock(options: .readOnly, seed: nil)
                try lines.joined(separator: "\n").write(to: directory.appendingPathComponent("source-display-p3.txt"), atomically: true, encoding: .utf8)
            }
            let image = try await capture(name)
            let bounds = view.convert(view.bounds, to: nil)
            var rows = [[String: [Int]]]()
            for (label, _, _) in bands {
                guard let row = read.rows.firstIndex(where: { $0.hasPrefix(label) }) else { throw failure("Missing \(label)") }
                rows.append(["fill": try pixel(image, bounds: bounds, read: read, row: row, column: 68),
                             "text": try pixel(image, bounds: bounds, read: read, row: row, column: 22.5)])
            }
            samples[name] = rows
        }
        let report = directory.appendingPathComponent("sampled-srgb.json")
        try JSONSerialization.data(withJSONObject: samples, options: [.prettyPrinted, .sortedKeys]).write(to: report, options: .atomic)
        let receipt = "retained-highlight-" + UUID().uuidString
        guard state.paste(text: receipt), state.sendKey(.enter) else { throw failure("Retained PTY rejected input") }
        for _ in 0..<30 {
            if (try? String(contentsOf: marker, encoding: .utf8).trimmingCharacters(in: .newlines)) == receipt { break }
            try await Task.sleep(for: .milliseconds(80))
        }
        guard try String(contentsOf: marker, encoding: .utf8).trimmingCharacters(in: .newlines) == receipt else { throw failure("Retained PTY lost its input") }
        if !baseline {
            if agent != .codex {
                guard let original = samples["unmodified"] else { throw failure("Missing original agent colours") }
                for (layout, name) in stages {
                    guard let rows = samples[name] else { throw failure("Missing surface") }
                    let look = WorkspaceLook(name == "workstation-paper" ? .paperStudio : .midnightGlass)
                    guard let tones = AgentSurfaceTones(layout: layout, look: look) else { throw failure("Missing tones") }
                    for index in 0..<3 where name != "explicit-palette" {
                        let expected = agent == .grok ? tones.panel : tones.prompt
                        guard near(rows[index]["fill"]!, rgb(expected)) else {
                            throw failure("\(name) \(bands[index].0) expected \(expected), got \(rows[index]["fill"]!)")
                        }
                    }
                    if name != "explicit-palette" { try verifyInk(rows, indices: [0, 1, 2], layout: name) }
                    for index in (name == "explicit-palette" ? 0 : 3)..<rows.count {
                        guard near(rows[index]["fill"]!, original[index]["fill"]!) else {
                            throw failure("\(name) changed \(bands[index].0)")
                        }
                    }
                }
                return
            }
            if fresh != nil {
                guard let rows = samples["fresh"], let reference = samples["unmodified"] else { throw failure("Missing fresh samples") }
                try verifyInk(rows, indices: [0, 1, 2, 3, 4, 8, 9, 11], layout: "fresh")
                if fresh == "silo" {
                    let palette = SiloPalette.tokens(for: model.look.resolvedSiloTheme)
                    guard near(rows[0]["fill"]!, rgb(palette.bandFill)), near(rows[1]["fill"]!, rgb(palette.barTrack)) else {
                        throw failure("Fresh Silo prompt or approval missed its track")
                    }
                }
                guard near(rows[10]["text"]!, reference[10]["text"]!) else { throw failure("Fresh scene recolored a blue link") }
            } else {
                try validate(samples)
            }
        }
        if !baseline, fresh == nil {
            model.look.ansiPalette = nil
            model.selectLayout(.roadster)
            try await Task.sleep(for: .milliseconds(350))
            guard let oldGrid = view.screenRows?(),
                  let selected = oldGrid.rows.firstIndex(where: { $0.hasPrefix("Selected") }) else { throw failure("Missing scroll calibration row") }
            let bounds = view.convert(view.bounds, to: nil)
            let beforeScroll = try await capture("scroll-before")
            let beforeColor = try pixel(beforeScroll, bounds: bounds, read: oldGrid, row: selected, column: 68)
            guard near(beforeColor, rgb("#C6C6C6")) else { throw failure("Scroll fixture started without a selection") }
            let started = ContinuousClock.now
            let command = "for i in {1..400}; do print \"refresh row $i\"; done; print refresh-finished"
            guard state.paste(text: command), state.sendKey(.enter) else { throw failure("Could not start the scroll fixture") }
            var finished = false
            for _ in 0..<80 {
                try await Task.sleep(for: .milliseconds(50))
                if view.screenRows?()?.rows.contains(where: { $0.hasPrefix("refresh-finished") }) == true {
                    finished = true
                    break
                }
            }
            guard finished else { throw failure("Could not read the last line after scrolling") }
            let time = started.duration(to: .now)
            let afterScroll = try await capture("scroll-after")
            let afterColor = try pixel(afterScroll, bounds: bounds, read: oldGrid, row: selected, column: 68)
            guard near(afterColor, rgb(PilotTones.roadster.terminal)) else { throw failure("The composited selection remained after scrolling: \(afterColor)") }
            try "400 terminal lines, final screen marker observed in \(time). Composited selection \(beforeColor) became \(afterColor) at the same point.\n".write(to: directory.appendingPathComponent("scroll.txt"), atomically: true, encoding: .utf8)
        }
    }

    private func capture(_ name: String) async throws -> NSBitmapImageRep {
        try await ProbeWindowCapture.write(window, in: directory, as: name,
            activateOnRetry: !ProcessInfo.processInfo.arguments.contains("--probe-background"), requireFullWindow: true)
    }

    private func pixel(_ image: NSBitmapImageRep, bounds: CGRect, read: TerminalScreenRead, row: Int, column: CGFloat) throws -> [Int] {
        let x = bounds.minX + read.firstCell.x + read.cellSize.width * column
        let y = window.frame.height - bounds.maxY + read.firstCell.y + read.cellSize.height * (CGFloat(row) - 0.25)
        let px = Int(x * CGFloat(image.pixelsWide) / window.frame.width), py = Int(y * CGFloat(image.pixelsHigh) / window.frame.height)
        guard let source = image.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let pixel = source.cropping(to: CGRect(x: px, y: py, width: 1, height: 1)) else { throw failure("Missing terminal pixel") }
        var rgba = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(data: &rgba, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw failure("Cannot sample sRGB") }
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return rgba.prefix(3).map(Int.init)
    }

    private func rgb(_ hex: String) -> [Int] {
        guard let color = ContrastChecker.rgbComponents(from: hex) else { return [] }
        return [color.r, color.g, color.b].map { Int(($0 * 255).rounded()) }
    }

    private func near(_ lhs: [Int], _ rhs: [Int]) -> Bool { lhs.count == 3 && rhs.count == 3 && zip(lhs, rhs).allSatisfy { abs($0 - $1) <= 6 } }
    private func hex(_ value: [Int]) -> String { String(format: "#%02X%02X%02X", value[0], value[1], value[2]) }

    private func verifyInk(_ rows: [[String: [Int]]], indices: [Int], layout: String) throws {
        for index in indices {
            let fill = rows[index]["fill"]!, ink = rows[index]["text"]!
            let ratio = ContrastChecker.contrastRatio(foregroundHex: hex(ink), backgroundHex: hex(fill)) ?? 0
            guard ratio >= 4.5 else { throw failure("\(layout) \(bands[index].0) contrast \(ratio) for \(ink) on \(fill)") }
        }
    }

    private func validate(_ samples: [String: [[String: [Int]]]]) throws {
        guard let original = samples["unmodified"], let themed = samples["severance"], let restored = samples["restored"], let custom = samples["explicit-palette"] else { throw failure("Incomplete saved samples") }
        for index in original.indices {
            guard near(themed[index]["fill"]!, restored[index]["fill"]!),
                  near(original[index]["fill"]!, custom[index]["fill"]!) else { throw failure("Restore or explicit palette changed \(bands[index].0)") }
        }
        for layout in ["workstation", "roadster", "silo", "severance"] {
            guard let rows = samples[layout] else { throw failure("Missing \(layout)") }
            for index in 0..<5 {
                let fill = rows[index]["fill"]!, ink = rows[index]["text"]!
                let contrast = ContrastChecker.contrastRatio(foregroundHex: hex(ink), backgroundHex: hex(fill)) ?? 0
                guard contrast >= 4.5, !near(fill, original[index]["fill"]!) else {
                    throw failure("\(layout) \(bands[index].0): fill \(fill), ink \(ink), contrast \(contrast)")
                }
                if layout == "roadster", max(fill[0], fill[1], fill[2]) - min(fill[0], fill[1], fill[2]) > 3 { throw failure("Roadster has tinted \(bands[index].0)") }
                if layout == "silo", !(fill[1] > fill[2] && fill[1] > fill[0]) { throw failure("Silo has non-mint \(bands[index].0)") }
            }
            for index in [5, 6, 7] where !near(rows[index]["fill"]!, original[index]["fill"]!) {
                throw failure("\(layout) changed semantic control \(bands[index].0)")
            }
        }
        for layout in ["workstation", "workstation-paper", "roadster"] {
            guard let rows = samples[layout] else { throw failure("Missing \(layout)") }
            for index in [0, 1, 2, 8, 9] {
                let ink = rows[index]["text"]!, fill = rows[index]["fill"]!
                let contrast = ContrastChecker.contrastRatio(foregroundHex: hex(ink), backgroundHex: hex(fill)) ?? 0
                guard contrast >= 4.5 else { throw failure("\(layout) \(bands[index].0) contrast \(contrast) for \(ink) on \(fill)") }
            }
            guard near(rows[10]["text"]!, original[10]["text"]!) else { throw failure("\(layout) changed blue link ink outside a highlight") }
        }
    }

    private func failure(_ message: String) -> TerminalInteractionProbe.Failure { .init(message) }
}
