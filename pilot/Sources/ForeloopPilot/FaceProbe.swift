import AppKit
import ForeloopCore

/// Checks the agents' face (#101, D-059) through the model the app uses: a Space out of sight that needs the person,
/// an agent working, both at once, opening the Space, and a wait in the Space on screen while Foreloop is in the
/// background. Reads the menu bar menu's rows, and draws the menu bar glyphs on light and dark menu bars and the Dock
/// images, for the side-by-side check against the round-two presentation.
@MainActor
struct FaceProbe {
    let model: PilotModel
    let directory: URL

    func run() async throws {
        var report: [String] = ["Foreloop face probe (#101)"]
        let presenter = AgentFacePresenter(model: model, showsMenuBarItem: false)
        model.selectSpace(id: "shell")
        model.refreshAgentFace()
        try expect(.yourTurn, "nothing pending")
        guard AgentFacePresenter.dockImage(.working) != nil, AgentFacePresenter.dockImage(.needsYou) != nil else {
            throw failure("The Dock face images are not in the app's resources")
        }

        guard let codex = space("codex"), let claude = space("claude"), let grok = space("grok") else {
            throw failure("Codex, Claude or Grok is missing")
        }
        model.raiseAttention(.approval, in: codex)
        try expect(.needsYou, "Codex out of sight needs approval")
        guard rows(presenter).contains("Codex: Needs approval") else { throw failure("The menu has no row for Codex") }
        report.append("Codex out of sight asked for approval: >_<, menu row \"Codex: Needs approval\".")

        let pane = UUID()
        claude.beginTurn(in: pane)
        model.refreshAgentFace()
        try expect(.needsYou, "an approval with Claude working")
        model.selectSpace(id: "codex")
        try expect(.working, "Codex opened while Claude works")
        guard rows(presenter) == ["Claude: Working"] else { throw failure("Menu rows were \(rows(presenter))") }
        report.append("Claude working with Codex's approval waiting stayed >_<; opening Codex gave the working face.")

        claude.endTurn(in: pane)
        model.refreshAgentFace()
        try expect(.yourTurn, "Claude's turn ended")
        model.raiseAttention(.finished, in: grok)
        try expect(.yourTurn, "Grok finished")
        model.raiseAttention(.question, in: grok)
        try expect(.needsYou, "Grok asked a question")
        model.selectSpace(id: "grok")
        try expect(.yourTurn, "Grok opened")
        guard rows(presenter) == ["Nothing is waiting on you"] else { throw failure("Menu rows were \(rows(presenter))") }
        report.append("A finished Space kept o_o; a question raised >_<; opening it went back to o_o, menu empty.")

        if NSApp.isActive {
            model.raiseAttention(.approval, in: model.activeSpace)
            try expect(.yourTurn, "an approval in the Space on screen with Foreloop forward")
            report.append("Foreloop forward: an approval in the Space on screen left o_o (the person can see it).")
        } else {
            model.raiseAttention(.approval, in: model.activeSpace)
            try expect(.needsYou, "an approval in the Space on screen with Foreloop in the background")
            guard model.activeSpace.attention == nil else { throw failure("The Space on screen got a Space bar mark") }
            model.clearBackgroundWait()
            try expect(.yourTurn, "Foreloop coming forward")
            report.append("Foreloop in the background: an approval in the Space on screen gave >_< without a Space bar "
                + "mark, and coming forward cleared it.")
        }
        model.selectSpace(id: "shell")

        try drawGlyphs(to: directory.appendingPathComponent("face-menubar.png"))
        try drawDock(to: directory.appendingPathComponent("face-dock.png"))
        report.append("Drew face-menubar.png (each face, light and dark menu bar, 2x) and face-dock.png (the three Dock faces).")
        try report.joined(separator: "\n").write(to: directory.appendingPathComponent("face-report.txt"),
                                                 atomically: true, encoding: .utf8)
    }

    private func space(_ id: String) -> SpaceRuntime? { model.spaces.first { $0.id == id } }

    private func rows(_ presenter: AgentFacePresenter) -> [String] {
        let menu = NSMenu()
        presenter.menuNeedsUpdate(menu)
        return menu.items.prefix { !$0.isSeparatorItem }.map(\.title)
    }

    private func expect(_ face: AgentFace, _ when: String) throws {
        guard model.agentFace == face else { throw failure("Expected \(face.glyph) when \(when), got \(model.agentFace.glyph)") }
    }

    /// Each face tinted as macOS tints a template image: black on a light menu bar, white on a dark one.
    private func drawGlyphs(to url: URL) throws {
        let cell = NSSize(width: 64, height: 44), scale: CGFloat = 2
        try write(size: NSSize(width: cell.width * 3, height: cell.height * 2), scale: scale, to: url) {
            for (row, (bar, ink)) in [(NSColor(white: 0.93, alpha: 1), NSColor.black),
                                      (NSColor(white: 0.17, alpha: 1), NSColor.white)].enumerated() {
                bar.setFill()
                NSRect(x: 0, y: CGFloat(row) * cell.height, width: cell.width * 3, height: cell.height).fill()
                for (column, face) in AgentFace.allCases.enumerated() {
                    let glyph = FaceGlyph.image(face)
                    let origin = NSPoint(x: CGFloat(column) * cell.width + (cell.width - glyph.size.width) / 2,
                                         y: CGFloat(row) * cell.height + (cell.height - glyph.size.height) / 2)
                    let tinted = NSImage(size: glyph.size, flipped: false) { rect in
                        glyph.draw(in: rect)
                        ink.set()
                        rect.fill(using: .sourceAtop)
                        return true
                    }
                    tinted.draw(at: origin, from: .zero, operation: .sourceOver, fraction: 1)
                }
            }
        }
    }

    private func drawDock(to url: URL) throws {
        let side: CGFloat = 256
        let images = [NSImage(named: NSImage.applicationIconName), AgentFacePresenter.dockImage(.working),
                      AgentFacePresenter.dockImage(.needsYou)]
        try write(size: NSSize(width: side * 3, height: side), scale: 1, to: url) {
            NSColor(white: 0.85, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: side * 3, height: side).fill()
            for (index, image) in images.enumerated() {
                image?.draw(in: NSRect(x: CGFloat(index) * side, y: 0, width: side, height: side))
            }
        }
    }

    private func write(size: NSSize, scale: CGFloat, to url: URL, draw: () -> Void) throws {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
                                         pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                                         bitsPerPixel: 0) else { throw failure("No bitmap") }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        draw()
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using: .png, properties: [:]) else { throw failure("No PNG") }
        try data.write(to: url)
    }

    private func failure(_ message: String) -> NSError {
        NSError(domain: "FaceProbe", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
