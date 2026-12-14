import Foundation

/// The face Foreloop wears in the Dock and the menu bar (D-059, #101): `o_o` when it is the person's turn,
/// cursor-block eyes while an agent works on a prompt, and `>_<` when a Space needs an answer or an approval. The most
/// urgent wins.
public enum AgentFace: String, Codable, Sendable, CaseIterable, Comparable {
    case yourTurn
    case working
    case needsYou

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }

    private var rank: Int {
        switch self {
        case .yourTurn: 0
        case .working: 1
        case .needsYou: 2
        }
    }

    /// The face for every Space's wait (D-046, and the Space on screen while Foreloop is in the background) and
    /// whether any agent is working on a prompt. A finished turn is the person's turn, so it keeps `o_o`.
    public static func resolve(waits: [SpaceAttention?], working: Bool) -> AgentFace {
        if waits.contains(where: { $0 == .question || $0 == .approval }) { return .needsYou }
        return working ? .working : .yourTurn
    }

    /// What VoiceOver says for the menu bar item, after "Foreloop".
    public var spoken: String {
        switch self {
        case .yourTurn: "your turn"
        case .working: "an agent is working"
        case .needsYou: "a Space needs you"
        }
    }

    /// The face as typed.
    public var glyph: String {
        switch self {
        case .yourTurn: "o_o"
        case .working: "\u{25AE}_\u{25AE}"
        case .needsYou: ">_<"
        }
    }
}
