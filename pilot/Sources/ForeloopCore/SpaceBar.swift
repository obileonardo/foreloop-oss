import Foundation

/// Which Spaces sit in the Space bar, and in what order.
///
/// The saved list is `nil` until the person first adds or removes a Space. Until then the bar follows the
/// default rule, so a CLI installed later appears on its own. Shell is permanent: it is the fallback Space.
public enum SpaceBar {
    public static let permanentID = "shell"
    static let savedLimit = 64

    public struct Entry: Equatable, Sendable {
        public let id: String
        public let isInstalled: Bool
        public let isCustom: Bool

        public init(id: String, isInstalled: Bool, isCustom: Bool = false) {
            self.id = id
            self.isInstalled = isInstalled
            self.isCustom = isCustom
        }
    }

    /// Shell, every built-in Space whose CLI is installed, and every custom Space, in catalogue order.
    public static func defaultMembers(_ catalogue: [Entry]) -> [String] {
        catalogue.filter { $0.id == permanentID || $0.isInstalled || $0.isCustom }.map(\.id)
    }

    /// The bar to show: the saved list or the default, keeping known Spaces once each, with Shell always present.
    public static func members(saved: [String]?, catalogue: [Entry]) -> [String] {
        let known = Set(catalogue.map(\.id))
        var seen = Set<String>()
        var members = (saved ?? defaultMembers(catalogue)).filter { known.contains($0) && seen.insert($0).inserted }
        if known.contains(permanentID), !members.contains(permanentID) { members.insert(permanentID, at: 0) }
        return members
    }

    /// Adds a Space at its catalogue position, so removing a Space and adding it back restores the same bar.
    public static func adding(_ id: String, to members: [String], catalogue: [String]) -> [String] {
        guard !members.contains(id), let rank = catalogue.firstIndex(of: id) else { return members }
        let position = members.firstIndex { (catalogue.firstIndex(of: $0) ?? .max) > rank } ?? members.count
        var next = members
        next.insert(id, at: position)
        return next
    }

    /// Removes a Space from the bar. Shell stays.
    public static func removing(_ id: String, from members: [String]) -> [String] {
        id == permanentID ? members : members.filter { $0 != id }
    }

    /// The Space to select when `id` leaves the bar: the next one, else the previous one, else Shell.
    public static func neighbour(of id: String, in members: [String]) -> String {
        guard let index = members.firstIndex(of: id) else { return permanentID }
        if index + 1 < members.count { return members[index + 1] }
        if index > 0 { return members[index - 1] }
        return permanentID
    }

    /// A saved bar is a short list of distinct, printable Space IDs.
    public static func isValidSaved(_ ids: [String]) -> Bool {
        ids.count <= savedLimit && Set(ids).count == ids.count && ids.allSatisfy { id in
            (1...80).contains(id.utf8.count) && !id.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        }
    }
}
