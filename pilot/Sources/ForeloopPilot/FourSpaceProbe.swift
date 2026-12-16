import AppKit
import ForeloopCore
import Foundation

@MainActor
struct FourSpaceProbe {
    let model: PilotModel
    let directory: URL

    func run(requiringForeground: Bool = false) async throws {
        let workspace = directory.appendingPathComponent("four-shells-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: false)
        let spaces = ["shell", "codex", "antigravity", "claude"]
        model.showInlineMeters = false
        model.showThemeInspector = false
        var pids = Set<Int>()

        for id in spaces {
            guard let slot = model.spaces.firstIndex(where: { $0.id == id }) else {
                throw Failure("Missing Space \(id)")
            }
            if id != "shell" {
                let definition = model.spaces[slot].definition
                model.spaces[slot] = SpaceRuntime(definition: definition,
                                                  resolution: CLIResolution(binaryPath: "/bin/zsh"))
            }
            model.selectSpace(id: id)
            if id != "shell" { model.startSpace(id: id, overrideArguments: ["-f"], workingDirectory: workspace.path) }
            let ready = ContinuousClock.now.advanced(by: .seconds(3))
            while model.activeSpace.terminalState?.surfaceSize == nil && ContinuousClock.now < ready {
                try await Task.sleep(for: .milliseconds(75))
            }
            guard let terminal = model.activeSpace.terminalState, terminal.surfaceSize != nil else {
                throw Failure("Space \(id) did not get a terminal grid")
            }

            let proof = workspace.appendingPathComponent("\(id).txt")
            let quoted = "'" + proof.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
            guard terminal.paste(text: "printf '%s\\n' \"$$\" > \(quoted)"), terminal.sendKey(.enter) else {
                throw Failure("Space \(id) did not accept the shell PID check")
            }
            let deadline = ContinuousClock.now.advanced(by: .seconds(4))
            while !FileManager.default.fileExists(atPath: proof.path) && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(100))
            }
            guard let text = try? String(contentsOf: proof, encoding: .utf8),
                  let pid = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)), pids.insert(pid).inserted else {
                throw Failure("Space \(id) did not prove an independent shell process")
            }
        }

        model.selectSpace(id: "shell")
        try await Task.sleep(for: .seconds(2))
        var readings: [Double] = []
        var foregroundSamples = 0
        for _ in 0..<5 {
            if NSApp.isActive, let window = model.activeSpace.terminalState?.attachedPlatformView?.window,
               window.isKeyWindow, window.occlusionState.contains(.visible) {
                foregroundSamples += 1
            }
            model.refreshMemoryUsage()
            readings.append(model.memoryMegabytes)
            try await Task.sleep(for: .milliseconds(250))
        }
        let retained = model.spaces.filter { $0.terminalState != nil }
        guard retained.count == 4, retained.filter({ $0.terminalState?.isSurfaceVisible == true }).count == 1,
              pids.count == 4, let peak = readings.max(), peak > 0 else {
            throw Failure("The probe did not retain four running shell Spaces with one visible")
        }
        let report = """
        Four independent zsh PTYs remained open and idle. Only the active Space was visible.
        Foreloop peak memory footprint: \(String(format: "%.1f", peak)) MiB over five samples.
        Foreground samples with the workspace key and visible: \(foregroundSamples) of \(readings.count).
        The additional Spaces ran fixture shells. No agent prompts were sent.
        """
        try report.write(to: directory.appendingPathComponent("four-space-report.txt"), atomically: true, encoding: .utf8)
        guard !requiringForeground || foregroundSamples == readings.count else {
            throw Failure("Keep the test workspace in front for all five idle samples")
        }
        guard peak < 300 else { throw Failure("Foreloop reached \(Int(peak.rounded())) MiB with four idle shell Spaces") }
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
