import AppKit
import ForeloopCore
import GhosttyTerminal
import SwiftUI

/// `--probe-meters` (#52): every layout's meters for each kind of Space. Shell shows this Mac's memory and must match a
/// fresh read; Codex shows the windows its plan reports (run with `--probe-quota-fixture`, adding
/// `--probe-quota-weekly-only` or `--probe-quota-worst`); Grok and Antigravity show what their own usage commands
/// report (`ForeloopPilotApp.usageCommandFixture`), and Antigravity's documented status-line payload, sent through the
/// real relay command, takes over while fresh; Claude's and Antigravity's meters are on by default and a choice is
/// remembered; Gemini says why it shows none. No agent starts and no prompt is sent.
@MainActor
struct MeterProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    func run(capture: (NSWindow, String) throws -> Void) async throws {
        var report = ["Meter probe"]
        model.selectLook(.midnightGlass)
        model.showSidebar = true
        model.showThemeInspector = false
        model.showInlineMeters = true
        window.setContentSize(NSSize(width: 1440, height: 900))

        // 1. Shell: this Mac's memory, never a quota, within a few points of a fresh read.
        model.selectSpace(id: SpaceBar.permanentID)
        try await settle(300)
        guard let shown = model.activeMemory, let fresh = SystemMemory.read() else {
            throw failure("The Shell Space has no memory reading.")
        }
        guard abs(shown.usedPercent - fresh.usedPercent) < 5, shown.physicalBytes == fresh.physicalBytes,
              model.spaceMeter(for: SpaceBar.permanentID)?.kind == .memory, model.activeUsage == nil,
              model.meterAbsenceNote == nil, model.activeMeterSource == "This Mac" else {
            throw failure("The Shell meter doesn't match this Mac's memory: \(shown.spoken) against \(fresh.spoken).")
        }
        report.append("Shell | shows \(shown.spoken) | fresh read \(fresh.spoken)")
        try await captureLayouts("meters-shell", minimum: true, capture: capture, report: &report)

        // 2. Codex: the windows the plan reports, by length.
        if model.spaces.first(where: { $0.id == "codex" })?.resolution.isInstalled == true {
            model.selectSpace(id: "codex")
            try await wait("Codex usage was not read on showing its Space") {
                !model.isRefreshingUsage && (model.activeUsage != nil || model.usageRefreshFailed)
            }
            guard let usage = model.activeUsage else { throw failure("Codex reported no usage.") }
            let windows = usage.windows.map { "\(UsageWindowName.full(minutes: $0.windowMinutes)) \(Int($0.quotaPercent))%" }
            guard model.spaceMeter(for: "codex")?.percent == usage.headline.quotaPercent else {
                throw failure("The Codex key doesn't show the window nearest its limit.")
            }
            let plan = windows.count == 1 ? "codex-\(windows[0].lowercased().prefix { $0 != " " })-only" : "codex-both"
            report.append("Codex | windows \(windows.joined(separator: ", ")) | key shows "
                          + (model.spaceMeter(for: "codex")?.spoken ?? "nothing")
                          + (usage.isStale(at: .now) ? " | stale" : ""))
            try await captureLayouts("meters-\(plan)" + (usage.isStale(at: .now) ? "-stale" : ""), minimum: true,
                                     capture: capture, report: &report)
        } else {
            report.append("Codex | CLI not installed on this Mac; skipped")
        }

        // 3. Meters are on by default; turning one off is saved, and a settings file from before the toggles (no saved
        // choice) turns both on.
        let settingsFile = directory.appendingPathComponent("Terminal.json")
        guard model.useClaudeContext, model.useAntigravityMeters else {
            throw failure("Claude's or Antigravity's meters aren't on by default.")
        }
        model.useAntigravityMeters = false
        model.reloadTerminalSettings()
        guard let saved = try? TerminalSettings.read(from: settingsFile), saved.antigravityMeters == false,
              saved.claudeMeters == true, !model.useAntigravityMeters, model.useClaudeContext else {
            throw failure("Turning Antigravity's meters off wasn't remembered.")
        }
        var legacy = saved
        legacy.claudeMeters = nil
        legacy.antigravityMeters = nil
        try legacy.write(to: settingsFile)
        model.reloadTerminalSettings()
        guard model.useClaudeContext, model.useAntigravityMeters else {
            throw failure("Settings with no saved meters choice didn't turn both meters on.")
        }
        report.append("Meters toggles | on by default | off saved as antigravityMeters false and kept on reload | "
                      + "a file with no saved choice turns both on")

        // 4. Grok: its plan's window from `grok usage --json`, read on showing the Space.
        model.selectSpace(id: "grok")
        try await wait("Grok usage was not read on showing its Space") {
            !model.isRefreshingUsage && (model.activeUsage != nil || model.usageRefreshFailed)
        }
        guard let grok = model.activeUsage, grok.windows.count == 1, grok.windowMinutes == 10_080,
              model.activeMeterSource == "grok usage", model.meterAbsenceNote == nil,
              model.spaceMeter(for: "grok")?.percent == grok.quotaPercent else {
            throw failure("Grok's usage command didn't reach the meters as one weekly window.")
        }
        report.append("Grok | Weekly \(grok.quotaPercent)% | from grok usage --json")
        try await captureLayouts("meters-grok", minimum: false, capture: capture, report: &report)

        // 5. Antigravity: `agy usage --json` first, the model group nearest its limit and never a mix of two groups;
        // then the documented status-line payload, delivered by the command Foreloop gives `agy --settings`, which
        // names the session's model and takes over while fresh.
        model.selectSpace(id: "antigravity")
        try await wait("Antigravity usage was not read on showing its Space") {
            !model.isRefreshingUsage && (model.activeUsage != nil || model.usageRefreshFailed)
        }
        guard let command = model.activeUsage, command.windows.map(\.windowMinutes) == [300, 10_080],
              command.windows.map(\.quotaPercent) == [65, 20],
              model.activeMeterSource == "agy usage, group nearest limit" else {
            throw failure("Antigravity's usage command didn't reach the meters as one group's two windows.")
        }
        report.append("Antigravity | 5-hour \(command.quotaPercent)%, Weekly \(command.secondary?.quotaPercent ?? 0)% "
                      + "| from agy usage --json, the group nearest its limit")
        try await captureLayouts("meters-antigravity-agy-usage", minimum: false, capture: capture, report: &report)

        let settings = try model.prepareAntigravityMeters()
        defer { model.clearAntigravityMeters() }
        guard let flags = try JSONSerialization.jsonObject(with: Data(settings.utf8)) as? [String: Any],
              let line = flags["statusLine"] as? [String: Any], let relay = line["command"] as? String,
              line["type"] as? String == "command", line["stack_with_default"] as? Bool == true else {
            throw failure("Antigravity's status-line settings are malformed.")
        }
        let reset = ISO8601DateFormatter().string(from: .now.addingTimeInterval(4 * 86_400 + 7_200))
        try await ForeloopPilotApp.sendContextFixture("""
        {"cwd":"/tmp/demo","email":"person@example.com","model":{"id":"gemini-3.1-pro","display_name":"Gemini"},
        "context_window":{"context_window_size":1048576,"used_percentage":14.24,"remaining_percentage":85.76},
        "quota":{"gemini-weekly":{"remaining_fraction":0.9378,"reset_time":"\(reset)","reset_in_seconds":352800}}}
        """, to: relay)
        model.refreshAntigravityMeters()
        guard let usage = model.activeUsage, usage.windows.count == 1, usage.windowMinutes == 10_080,
              usage.quotaPercent == 6.2, model.activeContext?.usedPercent == 14.24,
              model.activeMeterSource == "Antigravity status line" else {
            throw failure("Antigravity's status line did not take over the meters as one weekly window.")
        }
        report.append("Antigravity | weekly \(usage.quotaPercent)%, context \(model.activeContext?.usedPercent ?? 0)% "
                      + "| from the status-line command Foreloop passes to agy --settings, over agy usage")
        try await captureLayouts("meters-antigravity", minimum: false, capture: capture, report: &report)

        // 6. Gemini: no documented usage Foreloop can read, said in one line.
        model.selectSpace(id: "gemini")
        try await settle(250)
        guard model.activeUsage == nil, model.spaceMeter(for: "gemini") == nil,
              let note = model.meterAbsenceNote, note.contains("doesn’t report usage") else {
            throw failure("The Gemini Space didn't say why it shows no usage.")
        }
        report.append("gemini | \(note)")
        try await captureLayouts("meters-gemini", minimum: false, capture: capture, report: &report)

        model.selectLayout(.workstation)
        model.selectSpace(id: SpaceBar.permanentID)
        window.setContentSize(NSSize(width: 1440, height: 900))
        try report.joined(separator: "\n").appending("\n")
            .write(to: directory.appendingPathComponent("meter-probe-report.txt"), atomically: true, encoding: .utf8)
    }

    /// Workstation, Severance, Silo in each of its three themes and Roadster, at 1440 by 900 and, when asked, at the
    /// smallest window.
    private func captureLayouts(_ prefix: String, minimum: Bool, capture: (NSWindow, String) throws -> Void,
                                report: inout [String]) async throws {
        let sizes = [(NSSize(width: 1440, height: 900), "desktop")]
            + (minimum ? [(WorkspaceView.minimumWindowSize, "minimum")] : [])
        for (size, label) in sizes {
            window.setContentSize(size)
            for layout in WorkspaceLayout.allCases {
                model.selectLayout(layout)
                try await settle(450)
                let name = [prefix, layout.rawValue, label].joined(separator: "-")
                try capture(window, name)
                report.append("  \(name)")
                if layout == .severance, prefix == "meters-shell" {
                    report.append(try await checkSeveranceShelf(size: label))
                }
            }
        }
        window.setContentSize(NSSize(width: 1440, height: 900))
    }

    /// Measure the cost of the expanded instruments against the same Shell terminal with the strip closed.
    private func checkSeveranceShelf(size: String) async throws -> String {
        guard let terminal = model.activeSpace.terminalState, let view = terminal.attachedPlatformView,
              let expanded = terminal.surfaceSize else { throw failure("Missing Severance terminal at \(size)") }
        let expandedHeight = view.bounds.height
        model.showInlineMeters = false
        defer { model.showInlineMeters = true }
        try await settle(300)
        guard let collapsed = terminal.surfaceSize else { throw failure("Missing restored grid at \(size)") }
        let shelf = view.bounds.height - expandedHeight
        // A single bin, its curved margins and the dividing rule fit in 56 points.
        guard shelf > 0, shelf <= 56, collapsed.columns == expanded.columns, collapsed.rows > expanded.rows else {
            throw failure("Severance Instruments took \(shelf) pt at \(size), with \(expanded.rows) and \(collapsed.rows) rows")
        }
        return "  Severance \(size) | Instruments open \(expanded.columns) x \(expanded.rows), closed \(collapsed.columns) x \(collapsed.rows) | \(shelf) pt"
    }

    private func wait(_ message: String, _ condition: () -> Bool) async throws {
        for _ in 0..<60 {
            if condition() { return }
            try await settle(250)
        }
        throw failure(message)
    }

    private func settle(_ milliseconds: Int) async throws {
        try await Task.sleep(for: .milliseconds(milliseconds))
    }

    private func failure(_ message: String) -> Error {
        CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
