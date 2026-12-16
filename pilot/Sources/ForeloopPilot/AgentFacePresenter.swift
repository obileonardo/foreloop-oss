import AppKit
import Combine
import ForeloopCore

/// Shows the agents' face (D-059, #101) on the Dock icon and in the menu bar. The Dock shows the white machine with
/// the face on its screen while an agent works or a Space needs the person, and the app icon (`o_o`) otherwise. The
/// menu bar item draws the same face as a template glyph; its menu lists each Space that is waiting or working, and
/// choosing one brings Foreloop forward on it. Command-drag takes the item off the menu bar.
@MainActor
final class AgentFacePresenter: NSObject, NSMenuDelegate {
    private weak var model: PilotModel?
    private var statusItem: NSStatusItem?
    private var observation: AnyCancellable?

    init(model: PilotModel, showsMenuBarItem: Bool = true) {
        self.model = model
        super.init()
        if showsMenuBarItem {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = "Foreloop face"
            item.behavior = .removalAllowed
            let menu = NSMenu()
            menu.delegate = self
            item.menu = menu
            statusItem = item
        }
        observation = model.$agentFace.removeDuplicates().sink { [weak self] face in self?.show(face) }
    }

    private func show(_ face: AgentFace) {
        NSApp.applicationIconImage = face == .yourTurn ? nil : Self.dockImage(face)
        guard let button = statusItem?.button else { return }
        button.image = FaceGlyph.image(face)
        button.setAccessibilityLabel("Foreloop")
        button.setAccessibilityValue(face.spoken)
        button.toolTip = "Foreloop: \(face.spoken)"
    }

    /// The machine with that face on its screen, on the macOS icon grid; `nil` for `o_o`, which is the app icon.
    static func dockImage(_ face: AgentFace) -> NSImage? {
        let name: String
        switch face {
        case .yourTurn: return nil
        case .working: name = "face-working"
        case .needsYou: name = "face-needs-you"
        }
        guard let url = Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Faces") else { return nil }
        return NSImage(contentsOf: url)
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let model else { return }
        let rows: [(SpaceRuntime, String)] = model.spaces.compactMap { space in
            let wait = space.id == model.activeSpaceID ? model.backgroundWait : space.attention
            if let wait, wait != .finished { return (space, wait.label) }
            if space.turnInProgress { return (space, "Working") }
            if let wait { return (space, wait.label) }
            return nil
        }
        let count = model.pendingChannelEdits
        if count > 0 {
            let item = NSMenuItem(title: InterfaceLanguage.text("Review Channel edits") + " (\(count))", action: #selector(reviewEdits), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        } else if rows.isEmpty {
            let item = NSMenuItem(title: InterfaceLanguage.text("Nothing is waiting on you"), action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        for (space, state) in rows {
            let item = NSMenuItem(title: "\(space.definition.name): \(state)", action: #selector(openSpace(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = space.id
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let open = NSMenuItem(title: InterfaceLanguage.text("Open Foreloop"), action: #selector(openForeloop), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
    }

    @objc private func reviewEdits() {
        openForeloop()
        guard let model, model.pendingChannelEdits > 0, model.confirmation == nil,
              model.workspaceSheet == nil || model.workspaceSheet == .channels else { return }
        model.showApprovals()
    }

    @objc private func openSpace(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        openForeloop()
        model?.selectSpace(id: id)
    }

    @objc private func openForeloop() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first { $0.canBecomeMain && !$0.isMiniaturized }?.makeKeyAndOrderFront(nil)
    }
}

/// The face as a menu bar template glyph, drawn from the mark's own geometry (480 by 200 units: two loops of radius
/// 100 with counters of 45, the cursor 84 by 36 on the baseline), so it stays sharp at any scale.
enum FaceGlyph {
    static let size = NSSize(width: 24, height: 16)
    private static let scale: CGFloat = 0.045

    static func image(_ face: AgentFace) -> NSImage {
        let image = NSImage(size: size, flipped: true) { rect in
            let width = 480 * scale, height = 200 * scale
            let origin = CGPoint(x: (rect.width - width) / 2, y: (rect.height - height) / 2)
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                CGRect(x: origin.x + x * scale, y: origin.y + y * scale, width: w * scale, height: h * scale)
            }
            NSColor.black.set()
            let mouth = NSBezierPath(roundedRect: box(198, 164, 84, 36), xRadius: 11 * scale, yRadius: 11 * scale)
            switch face {
            case .yourTurn:
                let eyes = NSBezierPath()
                eyes.windingRule = .evenOdd
                for x: CGFloat in [100, 380] {
                    eyes.appendOval(in: box(x - 100, 0, 200, 200))
                    eyes.appendOval(in: box(x - 45, 55, 90, 90))
                }
                eyes.fill()
            case .working:
                for x: CGFloat in [48, 328] {
                    NSBezierPath(roundedRect: box(x, 0, 104, 200), xRadius: 28 * scale, yRadius: 28 * scale).fill()
                }
            case .needsYou:
                let chevrons = NSBezierPath()
                for (x, direction) in [(CGFloat(100), CGFloat(1)), (380, -1)] {
                    let point = { (dx: CGFloat, y: CGFloat) in
                        CGPoint(x: origin.x + (x + dx * direction) * scale, y: origin.y + y * scale)
                    }
                    chevrons.move(to: point(-64, 22))
                    chevrons.line(to: point(64, 100))
                    chevrons.line(to: point(-64, 178))
                }
                chevrons.lineWidth = 52 * scale
                chevrons.lineCapStyle = .round
                chevrons.lineJoinStyle = .round
                chevrons.stroke()
            }
            mouth.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = face.glyph
        return image
    }
}
