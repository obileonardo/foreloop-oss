import AppKit
import ForeloopCore
import GhosttyTerminal

/// Runs after ``FourSpaceProbe`` (four fixture shells, Shell on screen). Checks that only the terminal on screen is
/// registered for drops as Spaces change and in the overview, that a hidden terminal refuses a drop, and that a drop
/// on the visible Shell types a path its shell can read: a file from the system's temporary folders as a staged copy,
/// any other file as its own path.
@MainActor
struct DropProbe {
    let model: PilotModel
    let directory: URL

    func run() async throws {
        model.selectSpace(id: "shell")
        try await Task.sleep(for: .milliseconds(300))
        try expectDropTarget("shell", when: "Shell is on screen")
        model.selectSpace(id: "claude")
        try await Task.sleep(for: .milliseconds(300))
        try expectDropTarget("claude", when: "Claude is on screen")
        model.toggleSpaceOverview()
        try await Task.sleep(for: .milliseconds(300))
        try expectDropTarget(nil, when: "the Space overview is open")
        model.selectSpace(id: "shell")
        try await Task.sleep(for: .milliseconds(300))
        try expectDropTarget("shell", when: "Shell is on screen again")

        let fixtures = FileManager.default.temporaryDirectory
            .appendingPathComponent("foreloop-drop-probe-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: fixtures, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: fixtures) }
        let screenshot = fixtures.appendingPathComponent("Screenshot 2026-12-06 at 16.18.53.png")
        try Data("drop probe screenshot".utf8).write(to: screenshot)
        let kept = directory.appendingPathComponent("drop probe (kept).txt")
        try Data("drop probe kept".utf8).write(to: kept)

        let hidden = try view(of: "codex")
        let refused = ProbeFileDrag(files: [screenshot])
        defer { refused.release() }
        guard hidden.draggingEntered(refused) == [], !hidden.performDragOperation(refused) else {
            throw Failure("The hidden Codex terminal accepted a drop")
        }

        let staged = try await dropOnShell(screenshot, proof: "staged")
        guard staged.path != screenshot.path,
              staged.path.hasPrefix(TerminalFileStaging.directory.resolvingSymlinksInPath().path)
                || staged.path.hasPrefix(TerminalFileStaging.directory.path),
              (try? Data(contentsOf: staged)) == Data("drop probe screenshot".utf8) else {
            throw Failure("A temporary file did not paste as a readable staged copy: \(staged.path)")
        }
        try? FileManager.default.removeItem(at: staged.deletingLastPathComponent())

        let direct = try await dropOnShell(kept, proof: "kept")
        guard direct.path == kept.path else {
            throw Failure("A file outside the temporary folders did not keep its own path: \(direct.path)")
        }

        let report = """
        Drops: only the terminal on screen was registered (Shell, then Claude, none in the overview, Shell again).
        The hidden Codex terminal refused a drop. On the visible Shell, a file from the system's temporary folders
        pasted as a staged copy the shell read back byte for byte (\(staged.lastPathComponent)), and a file
        elsewhere pasted as its own path.
        """
        try report.write(to: directory.appendingPathComponent("drop-report.txt"), atomically: true, encoding: .utf8)
    }

    /// Types `printf '%s\n' `, drops `file` on the Shell terminal, then redirects into a proof file and runs it, so
    /// the shell itself records the path the drop typed.
    private func dropOnShell(_ file: URL, proof name: String) async throws -> URL {
        let shell = try view(of: "shell")
        guard let terminal = model.spaces.first(where: { $0.id == "shell" })?.terminalState else {
            throw Failure("The Shell Space has no terminal")
        }
        let proof = directory.appendingPathComponent("drop-\(name)-\(UUID().uuidString.prefix(8)).txt")
        let drag = ProbeFileDrag(files: [file])
        defer { drag.release() }
        guard terminal.paste(text: "printf '%s\\n' "), shell.draggingEntered(drag) == .copy,
              shell.performDragOperation(drag) else {
            throw Failure("The visible Shell terminal refused a drop of \(file.lastPathComponent)")
        }
        try await Task.sleep(for: .milliseconds(200))
        let quoted = "'" + proof.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        guard terminal.paste(text: " > \(quoted)"), terminal.sendKey(.enter) else {
            throw Failure("The Shell did not take the proof command")
        }
        let deadline = ContinuousClock.now.advanced(by: .seconds(4))
        while ContinuousClock.now < deadline {
            if let text = try? String(contentsOf: proof, encoding: .utf8), text.hasSuffix("\n") {
                try? FileManager.default.removeItem(at: proof)
                return URL(fileURLWithPath: text.trimmingCharacters(in: .newlines))
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw Failure("The Shell never recorded the dropped path of \(file.lastPathComponent)")
    }

    private func expectDropTarget(_ id: String?, when moment: String) throws {
        let registered = model.spaces.compactMap { space -> String? in
            guard let view = space.terminalState?.attachedPlatformView as? ForeloopTerminalView else { return nil }
            return view.registeredDraggedTypes.isEmpty ? nil : space.id
        }
        guard registered == (id.map { [$0] } ?? []) else {
            throw Failure("When \(moment), the terminals registered for drops were \(registered), not \(id ?? "none")")
        }
    }

    private func view(of id: String) throws -> ForeloopTerminalView {
        guard let view = model.spaces.first(where: { $0.id == id })?.terminalState?.attachedPlatformView
            as? ForeloopTerminalView else { throw Failure("The \(id) Space has no terminal view") }
        return view
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}

/// A drag carrying file URLs on its own private pasteboard, handed straight to a view's drop methods.
@MainActor
final class ProbeFileDrag: NSObject, @preconcurrency NSDraggingInfo {
    let draggingPasteboard: NSPasteboard

    init(files: [URL]) {
        draggingPasteboard = NSPasteboard(name: NSPasteboard.Name("foreloop-drop-probe-\(UUID().uuidString)"))
        draggingPasteboard.clearContents()
        draggingPasteboard.writeObjects(files.map { $0 as NSURL })
    }

    func release() { draggingPasteboard.releaseGlobally() }

    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggingLocation: NSPoint { .zero }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?,
                                classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
                                using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    func resetSpringLoading() {}
}
