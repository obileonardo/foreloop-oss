import ForeloopCore
import SwiftUI

/// What one expression does to a face. Every style reads the same values, so an agent that is focused in Workstation
/// is focused in Silo too. Brows, lids and mouth all change: at list size the eyes alone look the same.
struct PortraitMood: Sendable {
    /// How far the eyes open. One is the eye as drawn.
    let lids: Double
    /// Closed and curved upwards.
    let shut: Bool
    /// Raised brows above nought, lowered below it.
    let brow: Double
    /// How far the inner ends of the brows come down, from nought to one.
    let frown: Double
    /// The corners of the mouth: raised at one, level at nought.
    let smile: Double
    /// How far the lips part.
    let parted: Double
}

extension AgentProfile.Portrait.Eyes {
    /// The saved names describe the shapes of the first faces. These are the names a person chooses from.
    var title: String {
        switch self {
        case .loops: "Alert"
        case .bars: "Focused"
        case .dots: "Calm"
        case .arcs: "Happy"
        }
    }

    var mood: PortraitMood {
        switch self {
        case .loops: PortraitMood(lids: 1.3, shut: false, brow: 1, frown: 0, smile: 0, parted: 0.3)
        case .bars: PortraitMood(lids: 0.5, shut: false, brow: -0.6, frown: 1, smile: -0.2, parted: 0)
        case .dots: PortraitMood(lids: 1, shut: false, brow: 0, frown: 0, smile: 0.4, parted: 0)
        case .arcs: PortraitMood(lids: 0, shut: true, brow: 0.5, frown: 0, smile: 1, parted: 0.8)
        }
    }
}

extension AgentProfile.Portrait {
    /// The chosen colour, moved just far enough from the ground to be seen on it.
    func pigment(_ style: WorkspaceStyle) -> Color {
        visibleTint(onDark: style.isDark).map(Color.init(hex:)) ?? style.collaborationFill
    }
}
