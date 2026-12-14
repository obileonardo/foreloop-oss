import Foundation

public enum AgentBudget {
    /// A provider-reported share for this specific agent. Account quota observations have a separate type.
    public struct Share: Codable, Sendable {
        public let platform: String
        public let agentID: UUID
        public let percent: Double
        public let sampledAt: Date
        public let validUntil: Date

        public init(platform: String, agentID: UUID, percent: Double, sampledAt: Date, validUntil: Date) {
            self.platform = platform
            self.agentID = agentID
            self.percent = percent
            self.sampledAt = sampledAt
            self.validUntil = validUntil
        }
    }

    public enum Reason: String, Sendable { case unavailable, reached }

    public enum Assessment: Equatable, Sendable {
        case unrestricted
        case within(used: Double, limit: Int)
        case reached(used: Double, limit: Int)
        case unavailable(limit: Int)

        public var reason: Reason? {
            switch self {
            case .unrestricted, .within: nil
            case .reached: .reached
            case .unavailable: .unavailable
            }
        }

        public var message: String {
            switch self {
            case .unrestricted: ""
            case .within(let used, let limit): "The provider reports this agent has used \(used.formatted())% of its platform allowance. Its budget is \(limit)%."
            case .reached(let used, let limit): "The provider reports this agent has used \(used.formatted())% of its platform allowance. Its budget is \(limit)%. Allow this turn once or decline it."
            case .unavailable(let limit): "This agent’s budget is \(limit)% of the platform allowance. The provider does not report this agent’s share of that allowance. Allowing this turn overrides the budget check once."
            }
        }
    }

    public static func assess(limit: Int?, platform: String, agent: UUID, share: Share?, at date: Date = .now) -> Assessment {
        guard let limit else { return .unrestricted }
        guard let share, share.agentID == agent, share.platform == platform, share.percent.isFinite, share.percent >= 0,
              share.sampledAt <= date, date < share.validUntil else { return .unavailable(limit: limit) }
        return share.percent < Double(limit) ? .within(used: share.percent, limit: limit) : .reached(used: share.percent, limit: limit)
    }
}
