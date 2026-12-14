import AppKit
import Carbon.HIToolbox
import ForeloopCore

@MainActor
struct RenderedSpaceProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    private let targets = [
        Target(id: "shell", key: "1", keyCode: kVK_ANSI_1, rgb: [0x2A, 0x44, 0xC0]),
        Target(id: "codex", key: "2", keyCode: kVK_ANSI_2, rgb: [0x5B, 0x82, 0xE8]),
        Target(id: "antigravity", key: "3", keyCode: kVK_ANSI_3, rgb: [0x6F, 0xA6, 0xCE]),
        Target(id: "claude", key: "4", keyCode: kVK_ANSI_4, rgb: [0x9B, 0xA3, 0xB4]),
    ]

    func run() async throws {
        if ProcessInfo.processInfo.arguments.contains("--probe-require-foreground") {
            guard !BuildVariant.isDaily, !ProcessInfo.processInfo.arguments.contains("--probe-background") else {
                throw CocoaError(.userCancelled)
            }
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
        model.selectLook(.midnightGlass)
        guard let content = window.contentView?.superview ?? window.contentView else {
            throw Failure("The probe could not reach the native window content")
        }
        guard let terminalView = model.activeSpace.terminalState?.attachedPlatformView else {
            throw Failure("The Shell terminal was missing from the window")
        }
        let bounds = content.convert(terminalView.bounds, from: terminalView)
        let height = min(56, bounds.height)
        let y = content.isFlipped ? bounds.minY : bounds.maxY - height
        let crop = NSRect(x: bounds.minX, y: y, width: min(224, bounds.width), height: height)
        guard let frame = content.bitmapImageRepForCachingDisplay(in: crop) else {
            throw Failure("The probe could not allocate a terminal-region capture")
        }

        // Give each test shell a distinct block on the first row, then verify it in the window capture.
        for target in targets {
            model.selectSpace(id: target.id)
            guard let terminal = model.activeSpace.terminalState else {
                throw Failure("The fixture terminal was missing from Space \(target.key)")
            }
            let rgb = target.rgb.map(String.init).joined(separator: ";")
            let paint = "printf '\\033[2J\\033[H\\033[48;2;\(rgb)m%24s\\033[0m\\n' ''"
            guard terminal.paste(text: paint), terminal.sendKey(.enter) else {
                throw Failure("Space \(target.key) did not accept its visual marker")
            }
            let deadline = ContinuousClock.now.advanced(by: .seconds(2))
            guard try await waitForFrame(target, content: content, crop: crop, frame: frame, deadline: deadline) != nil else {
                try? saveFrame(content, as: "marker-placement")
                throw Failure("The visual marker did not appear in Space \(target.key)")
            }
        }

        var timings: [Duration] = []
        var captureTimes: [Duration] = []
        var foreground = 0
        var immediate = 0
        for _ in 0..<3 {
            for target in targets {
                guard let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: .control,
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, characters: target.key, charactersIgnoringModifiers: target.key,
                    isARepeat: false, keyCode: UInt16(target.keyCode)
                ) else { throw Failure("Could not construct Control-\(target.key)") }

                let focused = NSApp.isActive && window.isKeyWindow && window.occlusionState.contains(.visible)
                let hadTerminal = window.firstResponder is ForeloopTerminalView
                let start = ContinuousClock.now
                NSApp.sendEvent(event)
                if focused && hadTerminal {
                    foreground += 1
                    if model.activeSpaceID == target.id, let destination = model.activeSpace.terminalState?.attachedPlatformView,
                       window.firstResponder === destination { immediate += 1 }
                }
                let deadline = start.advanced(by: .seconds(2))
                guard let match = try await waitForFrame(target, content: content, crop: crop, frame: frame,
                                                         deadline: deadline) else {
                    throw Failure("Control-\(target.key) did not render the destination Space")
                }
                timings.append(start.duration(to: match.observedAt))
                captureTimes.append(match.captureTime)
            }
        }

        let milliseconds = timings.map(millis).sorted()
        guard let fastest = milliseconds.first, let slowest = milliseconds.last else {
            throw Failure("No rendered switches were captured")
        }
        let middle = milliseconds.count / 2
        let median = (milliseconds[middle - 1] + milliseconds[middle]) / 2
        let captureMilliseconds = captureTimes.map(millis).sorted()
        let captureMedian = (captureMilliseconds[middle - 1] + captureMilliseconds[middle]) / 2
        let report = """
        Rendered Space switch probe
        Native Control-1 through Control-4 dispatched against four running local shell PTYs.
        Timed from AppKit event dispatch to the first native window-region capture matching the destination marker.
        Captures include polling and image sampling time. This does not measure physical display latency.
        Samples: \(milliseconds.count). Fastest: \(format(fastest)) ms. Median: \(format(median)) ms. Slowest: \(format(slowest)) ms.
        Focus reached the target within dispatch for \(immediate) of \(foreground) foreground terminal shortcuts.
        Median cost of the matching capture and pixel check: \(format(captureMedian)) ms.
        Individual samples (sorted): \(milliseconds.map(format).joined(separator: ", ")) ms.
        """
        try report.write(to: directory.appendingPathComponent("rendered-switch-report.txt"),
                         atomically: true, encoding: .utf8)
        guard immediate == foreground else { throw Failure("A Space shortcut left the next keystroke in flight") }
        if ProcessInfo.processInfo.arguments.contains("--probe-require-foreground"), foreground != timings.count {
            throw Failure("The terminal must have foreground focus for every measured switch")
        }
        guard slowest < 100 else { throw Failure("Slowest captured Space switch was \(format(slowest)) ms") }
    }

    private func waitForFrame(_ target: Target, content: NSView, crop: NSRect, frame: NSBitmapImageRep,
                              deadline: ContinuousClock.Instant) async throws -> FrameMatch? {
        while ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(4))
            guard model.activeSpaceID == target.id,
                  let state = model.activeSpace.terminalState, state.isSurfaceVisible,
                  state.attachedPlatformView != nil else { continue }
            let captureStarted = ContinuousClock.now
            content.cacheDisplay(in: crop, to: frame)
            if containsMarker(target, frame: frame) {
                let observedAt = ContinuousClock.now
                return FrameMatch(observedAt: observedAt, captureTime: captureStarted.duration(to: observedAt))
            }
        }
        return nil
    }

    private func containsMarker(_ target: Target, frame: NSBitmapImageRep) -> Bool {
        guard let cropped = frame.cgImage, let sRGB = CGColorSpace(name: CGColorSpace.sRGB) else {
            return false
        }
        let width = 24
        let height = 12
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        return pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4, space: sRGB,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .none
            context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
            var matches = 0
            for index in stride(from: 0, to: buffer.count, by: 4) {
                if abs(Int(buffer[index]) - target.rgb[0]) < 13,
                   abs(Int(buffer[index + 1]) - target.rgb[1]) < 13,
                   abs(Int(buffer[index + 2]) - target.rgb[2]) < 13 {
                    matches += 1
                    if matches >= 4 { return true }
                }
            }
            return false
        }
    }

    private func format(_ milliseconds: Double) -> String {
        String(format: "%.1f", milliseconds)
    }

    private func millis(_ duration: Duration) -> Double {
        let components = duration.components
        return Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15
    }

    private func saveFrame(_ content: NSView, as name: String) throws {
        guard let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { return }
        content.cacheDisplay(in: content.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?
            .write(to: directory.appendingPathComponent(name + ".png"))
    }

    private struct Target {
        let id: String
        let key: String
        let keyCode: Int
        let rgb: [Int]
    }

    private struct FrameMatch {
        let observedAt: ContinuousClock.Instant
        let captureTime: Duration
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
