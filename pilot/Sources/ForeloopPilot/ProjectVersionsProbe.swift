import AppKit
import ForeloopCore

extension WorkspacePagesProbe {
    /// Exercise native checkpoint, review, restore and undo in the disposable workspace only.
    func checkProjectVersions(capture: (String) throws -> Void) async throws {
        let orchard = directory.appendingPathComponent("Orchard", isDirectory: true).resolvingSymlinksInPath()
        guard let settings = model.terminalSettingsURL,
              let project = model.projects.entry(at: model.activeProjectPath), project.path == orchard.path,
              project.path != NSHomeDirectory(), model.workspaceSheet == nil else { throw Failure("Expected disposable Orchard") }
        let versions = ProjectVersions(storage: settings.deletingLastPathComponent().appendingPathComponent("Versions", isDirectory: true))
        let source = orchard.appendingPathComponent("Palette.swift")
        let addition = orchard.appendingPathComponent("Layout.swift")
        let before = Data("let density = 12\n".utf8)
        let after = Data("let density = 15\n".utf8)
        let extra = Data("let gap = 10\n".utf8)
        try before.write(to: source, options: .withoutOverwriting)
        let ui = ProbeControls(window: window)
        try await ui.press("workspace.project")
        try await ui.press("work.versions")
        let previous = try versions.history(project: project).first?.id
        try await ui.press("versions.capture")
        var latest: ProjectVersions.Checkpoint?
        for _ in 0..<40 {
            if let saved = try? versions.history(project: project).first, saved.reason == .manual, saved.id != previous {
                latest = saved
                break
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard let saved = latest else { throw Failure("Manual checkpoint missing") }
        try after.write(to: source)
        try extra.write(to: addition, options: .withoutOverwriting)
        try await ui.press("versions.review." + saved.id.uuidString)
        _ = try await ui.element("versions.restore", enabledOnly: true)
        guard try Data(contentsOf: source) == after, window.openModal == nil else {
            throw Failure("Review changed the project or left the workspace")
        }
        try capture("versions-review")
        try await ui.press("versions.restore")
        _ = try await ui.element("versions.restored")
        guard try Data(contentsOf: source) == before, try Data(contentsOf: addition) == extra,
              let safety = try versions.history(project: project).first, safety.reason == .safety else {
            throw Failure("Restore failed to retain the new file or save the safety checkpoint")
        }
        try capture("versions-restored")
        try await ui.press("versions.review." + safety.id.uuidString)
        try await ui.press("versions.restore")
        _ = try await ui.element("versions.restored")
        guard try Data(contentsOf: source) == after, try Data(contentsOf: addition) == extra else {
            throw Failure("Safety checkpoint did not undo restore")
        }
        try await ui.press("workspace.terminal")
        guard model.workspaceSheet == nil else { throw Failure("Versions did not return to the terminal") }
    }
}
