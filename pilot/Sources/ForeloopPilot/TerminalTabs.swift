import ForeloopCore
import Foundation
import GhosttyKit
import GhosttyTerminal

struct TerminalPane: Identifiable {
    let id: UUID
    let state: TerminalViewState
    let directory: String

    let selection = PaneSelection()
    let workers = PaneWorkers()
    let runsAgent: Bool

    init(id: UUID = UUID(), state: TerminalViewState, directory: String, runsAgent: Bool = false) {
        self.id = id
        self.state = state
        self.directory = directory
        self.runsAgent = runsAgent
    }

    /// Whether a Shell is waiting at its prompt. The engine learns that from its shell integration, and says no
    /// without it. The Swift package keeps the engine's handle to itself, so if a later version renames it Foreloop
    /// takes the Shell to be busy and asks.
    @MainActor var atPrompt: Bool {
        guard let surface = state.surface, let handle = Mirror(reflecting: surface).descendant("surface") as? ghostty_surface_t else { return false }
        return !ghostty_surface_needs_confirm_quit(handle)
    }
}

extension TerminalTab {
    init(pane: TerminalPane) {
        self.init(layout: .pane(pane.id), selectedPaneID: pane.id)
    }
}

extension PaneLayout {
    func inserting(_ new: UUID, beside target: UUID, direction: TerminalSplit) -> Self {
        switch self {
        case .pane(let id):
            return id == target ? .split(direction, self, .pane(new)) : self
        case .split(let existing, let first, let second):
            return .split(existing, first.inserting(new, beside: target, direction: direction),
                          second.inserting(new, beside: target, direction: direction))
        }
    }

    func swapping(_ first: UUID, _ second: UUID) -> Self {
        switch self {
        case .pane(let id):
            if id == first { return .pane(second) }
            if id == second { return .pane(first) }
            return self
        case .split(let direction, let left, let right):
            return .split(direction, left.swapping(first, second), right.swapping(first, second))
        }
    }

    func place(in frame: CGRect, frames: inout [UUID: CGRect]) {
        switch self {
        case .pane(let id):
            frames[id] = frame
        case .split(let direction, let first, let second):
            let firstFrame: CGRect
            let secondFrame: CGRect
            switch direction {
            case .right:
                let width = max(0, floor((frame.width - 1) / 2))
                firstFrame = CGRect(x: frame.minX, y: frame.minY, width: width, height: frame.height)
                secondFrame = CGRect(x: firstFrame.maxX + 1, y: frame.minY,
                                     width: max(0, frame.width - width - 1), height: frame.height)
            case .below:
                let height = max(0, floor((frame.height - 1) / 2))
                firstFrame = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: height)
                secondFrame = CGRect(x: frame.minX, y: firstFrame.maxY + 1,
                                     width: frame.width, height: max(0, frame.height - height - 1))
            }
            first.place(in: firstFrame, frames: &frames)
            second.place(in: secondFrame, frames: &frames)
        }
    }
}
