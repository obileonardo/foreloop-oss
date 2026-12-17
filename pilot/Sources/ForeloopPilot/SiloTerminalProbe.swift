import AppKit
import ForeloopCore
import GhosttyTerminal
import ScreenCaptureKit

/// Samples the composited window. An AppKit display cache can omit filters on the Metal terminal.
@MainActor
struct SiloTerminalProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    func run(liveCodex: Bool) async throws {
        model.selectSpace(id: "shell")
        model.selectLook(.midnightGlass)
        window.setFrame(NSRect(origin: window.frame.origin, size: CGSize(width: 1440, height: 900)), display: true)
        if !ProcessInfo.processInfo.arguments.contains("--probe-background") { window.makeKeyAndOrderFront(nil) }
        guard let shell = model.activeSpace.terminalState else { throw failure("Shell is unavailable") }
        let fixture = directory.appendingPathComponent("silo-colors.ansi")
        let esc = "\u{1B}["
        let bands = [("Steel blue", "58;97;123"), ("Diff red", "135;62;62"), ("Sage", "97;151;127")]
        let scene = bands.map { label, color in
            esc + "48;2;" + color + "m" + label.padding(toLength: 60, withPad: " ", startingAt: 0) + esc + "0m"
        }.joined(separator: "\r\n")
        try (esc + "2J" + esc + "H" + scene + "\r\n").write(to: fixture, atomically: true, encoding: .utf8)
        let command = " /bin/cat '" + fixture.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        guard shell.paste(text: command), shell.sendKey(.enter) else { throw failure("Shell could not draw the color bands") }
        var report: [String] = []
        var samples: [[NSColor]] = []
        let scenes: [(WorkspaceLayout, String)] = [(.severance, "severance"), (.silo, "silo"),
                                                    (.severance, "restored"), (.silo, "explicit-palette")]
        for (layout, label) in scenes {
            model.selectLayout(layout)
            if label == "explicit-palette" { model.look.ansiPalette = SiloPalette.terminalANSIPalette }
            try await Task.sleep(for: .milliseconds(550))
            guard model.activeSpace.terminalState === shell,
                  let view = shell.attachedPlatformView as? ForeloopTerminalView,
                  let screen = view.screenRows?(), screen.cellSize.width > 0, screen.cellSize.height > 0 else {
                throw failure("The original terminal did not survive the layout change")
            }
            let name = "terminal-\(label)"
            let image = try await ProbeWindowCapture.write(window, in: directory, as: name)
            let bounds = view.convert(view.bounds, to: nil)
            let colors = try bands.map { label, _ -> NSColor in
                guard let row = screen.rows.firstIndex(where: { $0.hasPrefix(label) }) else {
                    throw failure("Missing terminal band \(label)")
                }
                let x = bounds.minX + screen.firstCell.x + screen.cellSize.width * 32
                let y = window.frame.height - bounds.maxY + screen.firstCell.y + screen.cellSize.height * (CGFloat(row) - 0.25)
                guard let color = image.colorAt(x: Int(x * CGFloat(image.pixelsWide) / window.frame.width),
                                                y: Int(y * CGFloat(image.pixelsHigh) / window.frame.height))?.usingColorSpace(.sRGB) else {
                    throw failure("Missing rendered pixel in \(label)")
                }
                let rgb = [color.redComponent, color.greenComponent, color.blueComponent].map { Int(($0 * 255).rounded()) }
                report.append("\(name) | \(label) | \(rgb)")
                return color
            }
            samples.append(colors)
        }
        let reportURL = directory.appendingPathComponent("silo-terminal-report.txt")
        try (report.joined(separator: "\n") + "\n").write(to: reportURL, atomically: true, encoding: .utf8)
        let blue = samples[0][0], mint = samples[1][0], restored = samples[2][0]
        guard blue.blueComponent - blue.greenComponent > 0.04,
              mint.greenComponent - mint.blueComponent > 0.025,
              samples[3][0].blueComponent - samples[3][0].greenComponent > 0.04,
              abs(restored.blueComponent - blue.blueComponent) < 0.035 else {
            throw failure("Check the composited blue, Silo and restored pixels in \(reportURL.lastPathComponent)")
        }
        for index in 1...2 {
            let original = samples[0][index], silo = samples[1][index]
            guard abs(original.redComponent - silo.redComponent) < 0.04,
                  abs(original.greenComponent - silo.greenComponent) < 0.04,
                  abs(original.blueComponent - silo.blueComponent) < 0.04 else {
                throw failure("The Silo filter changed the \(bands[index].0) control")
            }
        }
        if liveCodex {
            model.look.ansiPalette = nil
            model.selectLayout(.severance)
            try await checkLiveCodex()
            report.append("The installed Codex CLI displayed an unsent draft on the same terminal in Severance and Silo.")
            try (report.joined(separator: "\n") + "\n").write(to: reportURL, atomically: true, encoding: .utf8)
        }
    }

    private func checkLiveCodex() async throws {
        let project = directory.appendingPathComponent("Sample", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        model.selectSpace(id: "codex")
        model.startSpace(id: "codex", overrideArguments: [
            "--no-daemon", "--sandbox", "read-only", "-c", "check_for_update_on_startup=false",
            "-c", "projects.\"\(project.path)\".trust_level=\"trusted\""
        ], workingDirectory: project.path)
        guard let terminal = model.activeSpace.terminalState else { throw failure("Codex did not start") }
        let draft = "Foreloop color check"
        var typed = false
        for _ in 0..<90 {
            try await Task.sleep(for: .milliseconds(250))
            let screen = (terminal.attachedPlatformView as? ForeloopTerminalView)?.screenRows?()?.rows.joined(separator: "\n") ?? ""
            if typed && screen.contains(draft) {
                for layout in [WorkspaceLayout.severance, .silo] {
                    model.selectLayout(layout)
                    try await Task.sleep(for: .milliseconds(500))
                    guard model.activeSpace.terminalState === terminal else { throw failure("Codex lost its terminal") }
                    try await ProbeWindowCapture.write(window, in: directory, as: "live-codex-\(layout.rawValue)")
                }
                return
            }
            if !typed && (screen.contains("for shortcuts") || screen.contains("context left") || screen.contains("gpt-") && screen.contains("›")) {
                typed = terminal.paste(text: draft)
            }
        }
        try await ProbeWindowCapture.write(window, in: directory, as: "live-codex-startup")
        throw failure("The installed Codex CLI did not reach its composer")
    }

    private func failure(_ message: String) -> TerminalInteractionProbe.Failure { .init(message) }
}

/// Includes the final colors applied to the Metal surface, which NSView.cacheDisplay omits.
@MainActor
enum ProbeWindowCapture {
    @discardableResult
    static func write(_ window: NSWindow, in directory: URL, as name: String, activateOnRetry: Bool = true, requireFullWindow: Bool = false) async throws -> NSBitmapImageRep {
        for attempt in 0..<(requireFullWindow ? 8 : 3) {
            if attempt > 0 {
                if activateOnRetry && !ProcessInfo.processInfo.arguments.contains("--probe-background")
                    && (attempt == 1 || !requireFullWindow) {
                    NSApp.activate(ignoringOtherApps: true)
                    window.makeKeyAndOrderFront(nil)
                    window.orderFrontRegardless()
                }
                try await Task.sleep(for: .milliseconds(500))
            }
            let image = try await snapshot(of: window)
            // Stage Manager can still be presenting the window as a thumbnail immediately after activation.
            guard let center = image.colorAt(x: image.pixelsWide / 2, y: image.pixelsHigh / 2), center.alphaComponent > 0 else { continue }
            if requireFullWindow {
                let edges = [(0.998, 0.1), (0.998, 0.9), (0.002, 0.9), (0.5, 0.998), (0.5, 0.002)]
                guard edges.allSatisfy({ x, y in
                    (image.colorAt(x: Int(Double(image.pixelsWide) * x), y: Int(Double(image.pixelsHigh) * y))?.alphaComponent ?? 0) > 0.95
                }) else { continue }
            }
            guard let data = image.representation(using: .png, properties: [:]) else {
                throw TerminalInteractionProbe.Failure("Could not encode the composited review window")
            }
            try data.write(to: directory.appendingPathComponent(name + ".png"))
            return image
        }
        throw TerminalInteractionProbe.Failure("Bring the review window forward for a full composited capture")
    }

    private static func snapshot(of window: NSWindow) async throws -> NSBitmapImageRep {
        let available: SCShareableContent
        if #available(macOS 14.4, *) {
            available = try await SCShareableContent.currentProcess
        } else {
            available = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        }
        guard let own = available.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else {
            throw TerminalInteractionProbe.Failure("The review window is unavailable to the compositor")
        }
        let filter = SCContentFilter(desktopIndependentWindow: own)
        let config = SCStreamConfiguration()
        config.width = Int(window.frame.width * window.backingScaleFactor)
        config.height = Int(window.frame.height * window.backingScaleFactor)
        config.ignoreShadowsSingleWindow = true
        config.showsCursor = false
        let captured = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        return NSBitmapImageRep(cgImage: captured)
    }
}
