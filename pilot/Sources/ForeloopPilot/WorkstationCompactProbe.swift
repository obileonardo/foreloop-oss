import AppKit
import ForeloopCore
import GhosttyTerminal
import Vision

/// Exercises the crowded Workstation without changing the normal visual comparisons or the user's settings.
@MainActor
struct WorkstationCompactProbe {
    let model: PilotModel
    let window: NSWindow
    let directory: URL

    private typealias Failure = TerminalInteractionProbe.Failure

    func run(capture: (String) throws -> Void) async throws {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        model.selectLayout(.workstation)
        model.selectLook(.midnightGlass)
        model.showThemeInspector = false
        model.showSidebar = true
        window.setFrame(NSRect(origin: window.frame.origin, size: WorkspaceView.minimumWindowSize), display: true)
        guard window.frame.size == WorkspaceView.minimumWindowSize else { throw Failure("Wrong compact window size") }

        let folder = directory.appendingPathComponent("drafting-fixture", isDirectory: true)
        let git = folder.appendingPathComponent(".git", isDirectory: true)
        let branch = "feature/workstation-registration-long-branch-name-with-six-consecutive-drafting-sections-and-a-distinct-tail-4821"
        try FileManager.default.createDirectory(at: git, withIntermediateDirectories: true)
        try "ref: refs/heads/\(branch)\n".write(to: git.appendingPathComponent("HEAD"), atomically: true, encoding: .utf8)
        model.openProject(folder, in: SpaceBar.permanentID)
        guard let shell = model.activeSpace.terminalState else { throw Failure("The fixture project did not open a shell") }
        let members = SpaceDefinition.defaultEight.map(\.id)
        for id in members where !model.isInBar(id) { model.addSpace(id: id) }
        guard model.barSpaceIDs == members, let lastID = members.last,
              let lastName = model.barSpaces.last?.definition.name else { throw Failure("Could not populate all eight Space keys") }
        let branchName = "Branch, \(branch)"
        var branchFrame = NSRect.zero
        try await wait("The compact Branch stamp did not expose its complete accessible name") {
            guard let field = named(branchName), let rect = frame(field), window.frame.contains(rect),
                  rect.height > 34, rect.width > 0, rect.width < 226 else { return false }
            branchFrame = rect
            return true
        }
        let branchShot = "drafting-compact-long-branch"
        try capture(branchShot)
        let image = directory.appendingPathComponent(branchShot + ".png")
        try verifyVisibleBranch(branch, in: branchFrame, image: image)
        let branchProof = "\(branch.count)-character branch exposed in the accessible label and read from the wrapped \(Int(branchFrame.width)) × \(Int(branchFrame.height)) pt field"
        let interaction = TerminalInteractionProbe(model: model, shell: shell, window: window, directory: directory)
        func useShortcut(_ id: String) async throws {
            guard let shortcut = model.spaceShortcut(for: id) else { throw Failure("No shortcut for \(id)") }
            try await interaction.sendShortcut(shortcut.key, keyCode: Int(shortcut.keyCode), modifiers: shortcut.eventFlags)
        }
        try await useShortcut(lastID)
        var lastFrame = NSRect.zero
        try await wait("The final Space key did not scroll fully into the compact bank") {
            guard model.activeSpaceID == lastID, let last = named(lastName + " Space", role: "AXButton"),
                  let lastRect = frame(last), let first = named("Spaces", role: "AXButton"),
                  let end = named("Explore agents", role: "AXButton"), let firstRect = frame(first),
                  let endRect = frame(end), lastRect.width >= 44, lastRect.height >= 24,
                  window.frame.contains(lastRect), lastRect.minX >= firstRect.maxX - 1,
                  lastRect.maxX <= endRect.minX + 1, abs(lastRect.midY - endRect.midY) <= 2 else { return false }
            lastFrame = lastRect
            return true
        }
        try capture("drafting-compact-eighth-space")

        // A successful press on each fixed end key checks the published button action as well as its name.
        try press("Explore agents")
        try await wait("The Explore agents key did not open its sheet") { model.openWindows.contains(.exploreAgents) || model.workspaceSheet == .exploreAgents }
        model.workspaceSheet = nil
        try await wait("The Explore sheet did not close") { window.openModal == nil }
        try press("Spaces")
        try await wait("The Spaces key did not open the command palette") { model.workspaceSheet == .commandPalette }
        model.workspaceSheet = nil
        try await wait("The command palette did not close") { window.openModal == nil }
        try await useShortcut(SpaceBar.permanentID)
        try await wait("The first key or the original Shell failed to return") {
            guard model.activeSpace.terminalState === shell, shell.surface != nil,
                  let key = named("Shell Space", role: "AXButton"), let rect = frame(key),
                  let fixed = named("Spaces", role: "AXButton"), let edge = frame(fixed) else { return false }
            return window.frame.contains(rect) && rect.minX >= edge.maxX - 1 && rect.width >= 44
        }
        let report = """
        Compact Workstation at 1024 × 680.
        \(branchProof).
        All eight Spaces in bar order. The final shortcut selected \(lastName) and revealed its entire named button (\(Int(lastFrame.width)) × \(Int(lastFrame.height)) pt) between the fixed end controls.
        The named Explore agents and Spaces buttons opened their respective sheets. The first shortcut restored the original Shell.
        """
        try report.write(to: directory.appendingPathComponent("workstation-compact-report.txt"), atomically: true, encoding: .utf8)
    }

    /// Read the rendered text within the native field. Ignore OCR’s choice of hyphen glyph and physical line wraps.
    private func verifyVisibleBranch(_ branch: String, in field: NSRect, image: URL) throws {
        let box = window.convertFromScreen(field)
        let size = window.frame.size
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        request.minimumTextHeight = 0.004
        request.regionOfInterest = CGRect(x: box.minX / size.width, y: box.minY / size.height,
                                          width: box.width / size.width, height: box.height / size.height)
        try VNImageRequestHandler(url: image).perform([request])
        let text = (request.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
            .compactMap { $0.topCandidates(1).first?.string }
        func normalized(_ value: String) -> String { value.lowercased().filter { $0.isLetter || $0.isNumber } }
        let visible = normalized(text.filter { normalized($0) != "branch" }.joined())
        guard visible.contains(normalized(branch)) else {
            throw Failure("The compact branch's complete lettering was not found in its captured field: \(text)")
        }
    }

    private func press(_ name: String) throws {
        let action = NSSelectorFromString("accessibilityPerformPress")
        guard let button = named(name, role: "AXButton"), button.responds(to: action),
              let bounds = frame(button), !bounds.isEmpty, window.frame.contains(bounds) else {
            throw Failure("The compact \(name) button has no visible, actionable accessibility element")
        }
        _ = button.value(forKey: "accessibilityPerformPress")
    }

    // SwiftUI exposes informal AppKit accessibility selectors. KVC also boxes native NSRect and BOOL results.
    private func named(_ label: String, role: String? = nil) -> NSObject? {
        func search(_ node: NSObject, depth: Int) -> NSObject? {
            guard depth < 80 else { return nil }
            if (string(node, "accessibilityLabel") == label || string(node, "accessibilityTitle") == label),
               role == nil || string(node, "accessibilityRole") == role { return node }
            for child in value(node, "accessibilityChildren") as? [NSObject] ?? [] {
                if let match = search(child, depth: depth + 1) { return match }
            }
            return nil
        }
        return window.contentView.flatMap { search($0, depth: 0) }
    }

    private func frame(_ node: NSObject) -> NSRect? {
        (value(node, "accessibilityFrame") as? NSValue)?.rectValue
    }

    private func string(_ node: NSObject, _ key: String) -> String? {
        let result = value(node, key)
        return result as? String ?? (result as? NSAttributedString)?.string
    }

    private func value(_ node: NSObject, _ key: String) -> Any? {
        guard node.responds(to: NSSelectorFromString(key)) else { return nil }
        return node.value(forKey: key)
    }

    private func wait(_ failure: String, until ready: () -> Bool) async throws {
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(75))
            if ready() { return }
        }
        throw Failure(failure)
    }
}
