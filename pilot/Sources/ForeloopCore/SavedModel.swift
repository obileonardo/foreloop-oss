import Foundation

/// A local index. Using a model in a profile says nothing about a provider's current availability.
public struct SavedModel: Identifiable, Equatable, Sendable {
    public var id: String { name }
    public let name: String
    public let agents: [String]

    public static func list(_ profiles: [AgentProfile], platform: String, matching search: String) -> [Self] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let eligible = profiles.filter { $0.archivedAt == nil && $0.platformID == platform }
        return Dictionary(grouping: eligible) { $0.model.trimmingCharacters(in: .whitespacesAndNewlines) }
            .compactMap { name, uses -> Self? in
                guard !name.isEmpty, query.isEmpty || name.localizedStandardContains(query)
                        || uses.contains(where: { $0.name.localizedStandardContains(query) }) else { return nil }
                return Self(name: name, agents: uses.map(\.name).sorted())
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
