import ForeloopCore
import Foundation
import GhosttyTerminal

/// A temporary placement. Keep the tree intact for docking and workspace recovery.
struct FloatingPane {
    let id: UUID
    static let header: CGFloat = 30
    private var anchor = CGPoint(x: 1, y: 0)

    init(id: UUID) { self.id = id }

    private func travel(in size: CGSize) -> CGRect {
        let width = min(size.width, min(620, max(280, size.width * 0.54)))
        let height = min(size.height, min(420, max(175, size.height * 0.55)))
        let x = min(12, (size.width - width) / 2)
        let y = min(12, (size.height - height) / 2)
        return CGRect(x: x, y: y, width: size.width - width - 2 * x, height: size.height - height - 2 * y)
    }

    func frame(in size: CGSize) -> CGRect {
        let limits = travel(in: size)
        return CGRect(x: limits.minX + anchor.x * limits.width, y: limits.minY + anchor.y * limits.height,
                      width: size.width - limits.width - 2 * limits.minX,
                      height: size.height - limits.height - 2 * limits.minY)
    }

    func moved(by translation: CGSize, in size: CGSize) -> Self {
        let limits = travel(in: size)
        var result = self
        if limits.width > 0 { result.anchor.x = min(1, max(0, anchor.x + translation.width / limits.width)) }
        if limits.height > 0 { result.anchor.y = min(1, max(0, anchor.y + translation.height / limits.height)) }
        return result
    }
}

struct PaneDrop: Equatable {
    let source: UUID
    let target: UUID
    let placement: PanePlacement
    let frame: CGRect
}

extension PaneLayout {
    func frames(in size: CGSize) -> [UUID: CGRect] {
        var result: [UUID: CGRect] = [:]
        place(in: CGRect(origin: .zero, size: size), frames: &result)
        return result
    }

    /// Collapse the source branch before splitting the target. This can change
    /// the target's size, so the preview must use the resulting tree as well.
    func moving(_ source: UUID, to target: UUID, placement: PanePlacement) -> Self? {
        guard source != target, paneIDs.contains(source), paneIDs.contains(target) else { return nil }
        if placement == .swap { return swapping(source, target) }
        guard let remainder = removing(source) else { return nil }
        let direction: TerminalSplit = placement == .left || placement == .right ? .right : .below
        let next = remainder.inserting(source, beside: target, direction: direction)
        return placement == .left || placement == .above ? next.swapping(source, target) : next
    }
}

extension TerminalPane {
    @MainActor var currentDirectory: String {
        if let path = state.workingDirectory, path.hasPrefix("/") { return path }
        return directory
    }
}

extension SpaceRuntime {
    func folderLabel(for id: UUID, among ids: [UUID]) -> String {
        guard let pane = panes.first(where: { $0.id == id }) else { return definition.name }
        let paths = panes.filter { ids.contains($0.id) }.map { $0.currentDirectory }
        return PaneDirectory.label(pane.currentDirectory, among: paths)
    }

    struct PaneDestination: Identifiable {
        let id: UUID
        let tab: UUID
        let location: PaletteItem.PaneLocation
        let title: String
    }

    var paneDestinations: [PaneDestination] {
        tabs.enumerated().flatMap { index, tab in
            let ids = tab.layout.paneIDs
            return ids.enumerated().map { number, id in
                PaneDestination(id: id, tab: tab.id, location: .init(tab: index + 1, pane: number + 1),
                                title: [InterfaceLanguage.format("Tab %@", String(index + 1)), InterfaceLanguage.format("Pane %@", String(number + 1)), folderLabel(for: id, among: ids)].joined(separator: " · "))
            }
        }
    }

    struct MoveTarget: Identifiable {
        let id: UUID
        let title: String
        let placements: [PanePlacement]
    }

    func moveTargets(from source: UUID) -> [MoveTarget] {
        guard let ids = activeTab?.layout.paneIDs, zoomedPaneID == nil, floatingPane == nil else { return [] }
        return ids.enumerated().compactMap { index, id in
            guard id != source else { return nil }
            let moves = PanePlacement.allCases.filter { paneDrop(source, to: id, placement: $0) != nil }
            guard !moves.isEmpty else { return nil }
            return MoveTarget(id: id, title: InterfaceLanguage.format("Pane %@", String(index + 1)) + " · " + folderLabel(for: id, among: ids), placements: moves)
        }
    }

    func paneStatus(_ pane: TerminalPane) -> String {
        if pane.state.surface == nil { return "Starting" }
        if let outcome = ended[pane.id] { return outcome.word }
        if let signal = paneSignals[pane.id] {
            if let attention = signal.attention { return attention.label }
            if signal == .working || signal == .prompted { return "Working" }
        }
        return turnPanes.contains(pane.id) ? "Working" : "Ready"
    }

    func paneDrop(_ source: UUID, to target: UUID, placement: PanePlacement) -> PaneDrop? {
        guard zoomedPaneID == nil, floatingPane == nil, let layout = activeTab?.layout,
              let next = layout.moving(source, to: target, placement: placement),
              let frame = next.frames(in: terminalBounds.size)[source], !frame.isEmpty else { return nil }
        // Same minimum as Split Right / Split Below, allowing for the divider.
        guard placement == .swap || (frame.width >= 139 && frame.height >= 94) else { return nil }
        return PaneDrop(source: source, target: target, placement: placement, frame: frame)
    }

    func paneDrop(_ source: UUID, at point: CGPoint) -> PaneDrop? {
        if let button = paneButtons.first(where: { $0.value.contains(point) }) {
            return paneDrop(source, to: button.key, placement: .swap)
        }
        guard terminalBounds.contains(point), let layout = activeTab?.layout else { return nil }
        let local = CGPoint(x: point.x - terminalBounds.minX, y: point.y - terminalBounds.minY)
        for (id, frame) in layout.frames(in: terminalBounds.size) {
            if let placement = PanePlacement.at(local, in: frame) {
                return paneDrop(source, to: id, placement: placement)
            }
        }
        return nil
    }

    func cancelPaneDrag() {
        draggingPane = nil
        if paneDropPreview != nil { paneDropPreview = nil }
    }
}

extension PilotModel {
    func selectPreviewPane(_ id: UUID, tab: UUID, in space: SpaceRuntime) {
        guard canChangeSpacePair, isVisibleSpace(space.id),
              space.tabs.first(where: { $0.id == tab })?.layout.paneIDs.contains(id) == true else { return }
        previewReturnPane = tabPreview?.keyboard == true ? id : nil
        dismissTabPreview()
        if space.id != activeSpaceID { selectSpace(id: space.id) }
        guard activeSpace === space else { return }
        selectTab(tab)
        focusPane(id)
    }

    @discardableResult
    func movePane(_ drop: PaneDrop, in space: SpaceRuntime) -> Bool {
        guard canChangeSpacePair, activeSpace === space, workspaceMode != .focus,
              space.paneDrop(drop.source, to: drop.target, placement: drop.placement) == drop,
              space.applyPaneMove(drop) else { return false }
        focusPane(drop.source)
        return true
    }

    func togglePaneFloat() {
        guard canChangeSpacePair, workspaceMode != .focus, activeSpace.zoomedPaneID == nil,
              let tab = activeSpace.activeTab, tab.layout.paneIDs.count > 1 else { return }
        dismissTabPreview()
        activeSpace.cancelPaneDrag()
        let id = activeSpace.floatingPane?.id ?? tab.selectedPaneID
        activeSpace.floatingPane = activeSpace.floatingPane == nil ? FloatingPane(id: id) : nil
        focusPane(id)
    }

    func togglePaneZoom() {
        guard canChangeSpacePair, workspaceMode != .focus, activeSpace.floatingPane == nil,
              let tab = activeSpace.activeTab, tab.layout.paneIDs.count > 1 else { return }
        dismissTabPreview()
        activeSpace.cancelPaneDrag()
        activeSpace.zoomedPaneID = activeSpace.zoomedPaneID == nil ? tab.selectedPaneID : nil
        focusPane(tab.selectedPaneID)
    }
}
