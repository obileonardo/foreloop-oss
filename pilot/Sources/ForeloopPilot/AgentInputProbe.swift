import AppKit
import Carbon.HIToolbox
import ForeloopCore
import GhosttyTerminal

/// Exercises the native clipboard shortcut against local PTYs. The sample pasteboard is private to the probe.
@MainActor
struct AgentInputProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    func run() async throws {
        let scratch = directory.appendingPathComponent("agent-input-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let reader = scratch.appendingPathComponent("read-agent-input.py")
        try """
        import os, pathlib, select, sys, termios, tty

        ready, received = map(pathlib.Path, sys.argv[1:])
        fd = sys.stdin.fileno()
        original = termios.tcgetattr(fd)
        try:
            tty.setraw(fd)
            ready.touch()
            data = bytes()
            while select.select([fd], [], [], 3 if len(data) < 2 else 0.3)[0]:
                chunk = os.read(fd, 256)
                if not chunk:
                    break
                data += chunk
                if len(data) > 2:
                    break
            received.write_bytes(data)
        finally:
            termios.tcsetattr(fd, termios.TCSANOW, original)
        """.write(to: reader, atomically: true, encoding: .utf8)

        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 1, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            throw Failure("Could not make the clipboard fixture image")
        }
        bitmap.setColor(NSColor(deviceRed: 1, green: 1, blue: 1, alpha: 1), atX: 0, y: 0)
        guard let png = bitmap.representation(using: .png, properties: [:]), let tiff = bitmap.tiffRepresentation else {
            throw Failure("Could not encode the clipboard fixture image")
        }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let supported = ["codex", "antigravity", "claude", "gemini", "mistral", "grok"]
        var report: [String] = []
        for id in supported {
            guard let index = model.spaces.firstIndex(where: { $0.id == id }) else {
                throw Failure("Missing fixture Space: \(id)")
            }
            let output = scratch.appendingPathComponent("\(id)-image-paste.bytes")
            let ready = scratch.appendingPathComponent("\(id)-ready")
            let runtime = SpaceRuntime(definition: model.spaces[index].definition,
                                       resolution: CLIResolution(binaryPath: "/usr/bin/python3"))
            model.spaces[index] = runtime
            model.selectSpace(id: id)
            model.startSpace(id: id, overrideArguments: ["-I", reader.path, ready.path, output.path])
            try await wait("The input fixture did not start for \(id)") {
                FileManager.default.fileExists(atPath: ready.path) && runtime.terminalState?.attachedPlatformView != nil
            }
            guard let terminal = runtime.terminalState?.attachedPlatformView as? ForeloopTerminalView,
                  window.makeFirstResponder(terminal), window.firstResponder === terminal,
                  let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                               timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil,
                                               characters: "v", charactersIgnoringModifiers: "v", isARepeat: false,
                                               keyCode: UInt16(kVK_ANSI_V)) else {
                throw Failure("Could not focus the fixture terminal for \(id)")
            }
            terminal.clipboard = { board }
            // A picture with text beside it pastes both, in order (#86); --probe-dictation-paste checks that.
            board.clearContents()
            board.setData(png, forType: .png)
            let pngChange = board.changeCount
            guard terminal.performKeyEquivalent(with: event), board.changeCount == pngChange else {
                throw Failure("Command-V did not forward the image directly for \(id)")
            }
            board.clearContents()
            board.setData(tiff, forType: .tiff)
            let tiffChange = board.changeCount
            terminal.paste(nil)
            guard board.changeCount == tiffChange else {
                throw Failure("Paste menu action changed the image clipboard for \(id)")
            }
            try await wait("The clipboard shortcut did not reach \(id)") {
                FileManager.default.fileExists(atPath: output.path)
            }
            guard try Data(contentsOf: output) == Data([0x16, 0x16]) else {
                throw Failure("\(id) did not receive exactly two Control-V keys")
            }
            report.append("\(id): Command-V (PNG) and Paste (TIFF) each sent Control-V without altering the clipboard.")
        }
        model.selectSpace(id: "shell")
        guard let view = model.activeSpace.terminalState?.attachedPlatformView as? ForeloopTerminalView,
              view.onAgentImagePaste == nil,
              model.spaces.first(where: { $0.id == "openclaw" })?.definition.hasNativeClipboardImagePaste == false else {
            throw Failure("The image shortcut was offered in an unsupported Space")
        }
        report.append("Shell and OpenClaw retain the normal terminal paste route. No provider CLI or microphone ran.")
        try (report.joined(separator: "\n") + "\n").write(to: directory.appendingPathComponent("agent-input-report.txt"),
                                                           atomically: true, encoding: .utf8)
    }

    private func wait(_ description: String, until ready: () -> Bool) async throws {
        for _ in 0..<60 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw Failure(description)
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
