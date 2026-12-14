import Foundation

/// One corner language per layout (D-036, #31): every control, field, row, panel, menu and modal takes its radius
/// from here, so a layout's corners agree on every surface. The layout owns it, because each layout is the whole
/// window (D-034); Looks give colour and type only.
public enum CornerLanguage: String, Sendable, Equatable {
    /// Square-edged consoles with a softened 2 pt control corner: Workstation and Severance.
    case flat
    /// Square on every surface, 0 pt everywhere: Silo's register and Roadster's HUD (D-037, D-038).
    case square

    /// Buttons, chips, fields, list rows, tabs, swatches and code blocks.
    public var control: Double { self == .flat ? 2 : 0 }
    /// Meter boxes and small readouts inside instruments.
    public var instrument: Double { self == .flat ? 1 : 0 }
    /// Small status indicators, reticles and running marks inside controls.
    public var indicator: Double { self == .flat ? 1 : 0 }
    /// Panels and the frame around the terminal.
    public var panel: Double { 0 }
    /// Sheets, confirmations and menus that Foreloop draws over the window.
    public var modal: Double { self == .flat ? 2 : 0 }
    /// Whether every corner in this layout is strictly 0 pt square.
    public var isSquare: Bool { self == .square }
    /// A keyboard focus ring drawn outside a control keeps the control's corner.
    public func ring(outset: Double = 3) -> Double { control }
}

extension WorkspaceLayout {
    /// Workstation and Severance are flat consoles; Silo and Roadster are square on every surface, as their
    /// references are.
    public var corners: CornerLanguage {
        switch self {
        case .workstation, .severance: .flat
        case .silo, .roadster: .square
        }
    }
}
