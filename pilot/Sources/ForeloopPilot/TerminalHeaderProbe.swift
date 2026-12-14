import AppKit
import ForeloopCore

/// Validate actual AppKit hit targets. A forced minimum can silently enlarge a window
/// after setContentSize, leaving a nominal "compact" capture wider than the design.
@MainActor
extension ProbeControls {
    func visibleFrame(_ name: String) async throws -> CGRect {
        let node = try await element(name)
        guard node.responds(to: NSSelectorFromString("accessibilityFrame")),
              let frame = (node.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue,
              !frame.isEmpty, window.frame.contains(frame) else {
            throw TerminalInteractionProbe.Failure("Missing or clipped control: \(name)")
        }
        return frame
    }

    func checkLayoutList() async throws {
        var previous: CGRect?
        for layout in WorkspaceLayout.allCases {
            let frame = try await visibleFrame("layout.option." + layout.rawValue)
            guard previous.map({ $0.minY >= frame.maxY && abs($0.midX - frame.midX) <= 1 }) ?? true else {
                throw TerminalInteractionProbe.Failure("Layout list out of order or overlapping at \(layout.name) \(frame)")
            }
            previous = frame
        }
    }

    /// The four-member fixture has no unassigned tasks. Its buttons must fit above
    /// the editor in two complete rows at minimum size and one at desktop size.
    func checkTaskBoard(members: [AgentProfile], columns: Int) async throws {
        let composer = try await visibleFrame("channel.composer")
        var row: [CGRect] = []
        var previousY: CGFloat?
        for member in members {
            let frame = try await visibleFrame("channel.worktree." + member.id.uuidString)
            guard frame.minY > composer.maxY, frame.minX >= composer.minX - 12, frame.maxX <= composer.maxX + 12,
                  row.first.map({ abs($0.midY - frame.midY) <= 1 }) ?? true,
                  row.last.map({ $0.maxX < frame.minX }) ?? true,
                  previousY.map({ $0 > frame.maxY }) ?? true else {
                throw TerminalInteractionProbe.Failure("Channel action out of place: \(member.name) \(frame), row \(row), editor \(composer)")
            }
            row.append(frame)
            if row.count == columns {
                previousY = frame.minY
                row.removeAll()
            }
        }
    }

    func checkTerminalHeader(model: PilotModel, size: CGSize) async throws {
        typealias Failure = TerminalInteractionProbe.Failure
        let layout = model.workspaceLayout
        let place = layout.name + " " + model.look.preset.name
        guard let content = window.contentView, content.bounds.size == size else {
            throw Failure("\(place) requested \(size), received \(String(describing: window.contentView?.bounds.size))")
        }

        let project = "Project: " + model.activeProjectName
        let layoutKey = "Layout: " + layout.name
        let workspace = ["agents", "channels", "project", "activity", "call", "settings", "tools"].map { "workspace." + $0 }
        let controls = ["Approvals: \(model.channelPolicy.displayName)", InterfaceLanguage.text("Instruments"), "Look: " + model.look.preset.name]
        let names = [project, layoutKey] + (layout == .silo
            ? controls + workspace + ["foreloop.sound"]
            : workspace + ["foreloop.sound"] + controls)
        var previous: (name: String, frame: CGRect)?
        for name in names {
            let frame = try await visibleFrame(name)
            guard window.frame.maxY - frame.minY <= 54 else {
                throw Failure("\(place) missing or clipped title control: \(name)")
            }
            if let previous, previous.frame.maxX > frame.minX + 1 {
                throw Failure("\(place) overlap: \(previous.name) \(previous.frame), \(name) \(frame)")
            }
            previous = (name, frame)
        }
    }
}
