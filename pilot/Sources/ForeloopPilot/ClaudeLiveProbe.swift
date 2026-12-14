import AppKit
import ForeloopCore
import GhosttyTerminal
import Vision

@MainActor
struct ClaudeLiveProbe {
    let model: PilotModel
    let directory: URL
    let trustEmptyScratch: Bool

    func run() async throws {
        let workspace = directory.appendingPathComponent("claude-smoke-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: false)
        model.selectSpace(id: "claude")
        let settings = try model.prepareClaudeContext()
        defer { model.clearClaudeContext() }

        model.showSidebar = false
        model.showInlineMeters = false
        model.startSpace(id: "claude", overrideArguments: [
            "--restricted", "--tools", "", "--strict-mcp-config", "--mcp-config", #"{"mcpServers":{}}"#,
            "--settings", settings
        ], workingDirectory: workspace.path)
        guard let terminal = model.activeSpace.terminalState else { throw Failure("Claude Space could not start") }

        var acceptedScratchTrust = false
        let startupDeadline = ContinuousClock.now.advanced(by: .seconds(35))
        while ContinuousClock.now < startupDeadline && model.activeContext == nil {
            try await Task.sleep(for: .milliseconds(250))
            model.refreshClaudeContext()
            if trustEmptyScratch, !acceptedScratchTrust, model.activeContext == nil,
               model.activeSpace.sessionDirectory == workspace.path {
                let screen = screenText(terminal).lowercased()
                if isTrustPrompt(screen), let reject = screen.range(of: "no, exit"),
                   let accept = screen.range(of: "yes, i trust this folder"), reject.lowerBound < accept.lowerBound {
                    guard terminal.sendKey(.arrowDown), terminal.sendKey(.enter) else {
                        throw Failure("Could not select trust for the empty scratch folder")
                    }
                    acceptedScratchTrust = true
                }
            }
        }
        guard let startingSample = model.activeContext else { throw diagnose(terminal, afterPrompt: false) }

        let prompt = "Answer only with FORELOOP_CLAUDE_ followed immediately by the sum of 17 and 25. Do not use tools."
        guard terminal.paste(text: prompt), terminal.sendKey(.enter) else {
            throw Failure("Foreloop could not send the test prompt to Claude")
        }

        let replyDeadline = ContinuousClock.now.advanced(by: .seconds(50))
        while ContinuousClock.now < replyDeadline {
            try await Task.sleep(for: .milliseconds(350))
            model.refreshClaudeContext()
            guard let sample = model.activeContext, sample.sampledAt > startingSample.sampledAt,
                  sample.usedPercent != nil else { continue }
            if screenText(terminal).replacingOccurrences(of: " ", with: "").contains("FORELOOP_CLAUDE_42") {
                model.selectSpace(id: "shell")
                guard model.activeContext == nil else { throw Failure("Claude’s context appeared in Shell Space") }
                model.selectSpace(id: "claude")
                guard model.activeContext?.usedPercent != nil else {
                    throw Failure("Claude’s context was lost when switching Spaces")
                }
                let trust = acceptedScratchTrust ? "Claude trust was enabled only for the new empty scratch folder.\n" : ""
                try (trust + "Claude returned the expected reply and published a fresh context sample in Foreloop. The sample stayed scoped to Claude Space. No account value was recorded in this report.\n")
                    .write(to: directory.appendingPathComponent("claude-live-report.txt"), atomically: true, encoding: .utf8)
                return
            }
        }
        throw diagnose(terminal, afterPrompt: true)
    }

    private func diagnose(_ terminal: TerminalViewState, afterPrompt: Bool) -> Failure {
        let screen = screenText(terminal).lowercased()
        if isTrustPrompt(screen) {
            return Failure("Claude is waiting for workspace trust. The probe did not approve trust.")
        }
        if screen.contains("sign in") || screen.contains("log in") || screen.contains("/login") {
            return Failure("Claude is showing a sign-in screen.")
        }
        if screen.contains("rate limit") || screen.contains("usage limit") || screen.contains("limit reached") {
            return Failure("Claude reported an account limit.")
        }
        if !afterPrompt { return Failure("Claude did not call the startup status line. No prompt was submitted.") }
        if model.activeContext?.usedPercent == nil { return Failure("Claude did not deliver a context reading after the prompt.") }
        return Failure("Claude delivered context, but the expected reply could not be verified on screen.")
    }

    private func isTrustPrompt(_ screen: String) -> Bool {
        screen.contains("trust this folder") || screen.contains("trust the files") || screen.contains("trust this workspace")
    }

    private func screenText(_ terminal: TerminalViewState) -> String {
        guard let image = terminalImage(terminal) else { return "" }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        } catch {
            return ""
        }
    }

    private func terminalImage(_ terminal: TerminalViewState) -> CGImage? {
        guard let view = terminal.attachedPlatformView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap.cgImage
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
