import Foundation

package enum TerminalSplit: String, Codable, Sendable { case right, below }

package struct TerminalTab: Identifiable, Codable, Equatable, Sendable {
    package let id: UUID
    package var layout: PaneLayout
    package var selectedPaneID: UUID
    package private(set) var name: String?
    package private(set) var paneNames: [UUID: String]?

    package static func validName(_ text: String) -> Bool {
        text.count <= 64 && text.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
            && SafetyGuards.redactSecrets(in: text) == text
    }

    /// The program a terminal's own title names, or nil when the title only repeats the folder or the CLI itself.
    /// A Shell's title is its folder while it waits and the command line while one runs; an agent's is its task, often
    /// behind a turning mark. Set variables are dropped, and a title that could hold a secret is never shown.
    package static func program(inTitle title: String, ignoring known: [String]) -> String? {
        let marks = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "./~…"))
        var text = String(title.unicodeScalars.drop { !marks.contains($0) }).trimmingCharacters(in: .whitespacesAndNewlines)
        while let space = text.firstIndex(of: " "), let equals = text.firstIndex(of: "="), equals < space,
              text[..<equals].allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) {
            text = text[text.index(after: space)...].trimmingCharacters(in: .whitespaces)
        }
        guard !text.isEmpty, !["/", "~", "…"].contains(where: text.hasPrefix), validName(String(text.prefix(64))),
              SafetyGuards.redactSecrets(in: title) == title,
              text.range(of: #"^[^\s@]+@[^\s:]+(:|$)"#, options: .regularExpression) == nil,
              !known.contains(where: { $0.caseInsensitiveCompare(text) == .orderedSame }) else { return nil }
        return String(text.prefix(64))
    }

    @discardableResult
    package mutating func rename(_ text: String, pane: UUID? = nil) -> Bool {
        guard Self.validName(text) else { return false }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = clean.isEmpty ? nil : clean
        if let pane {
            guard layout.paneIDs.contains(pane) else { return false }
            var names = paneNames ?? [:]
            names[pane] = label
            paneNames = names.isEmpty ? nil : names
        } else { name = label }
        return true
    }

    package mutating func retainNames() {
        paneNames = paneNames?.filter { layout.paneIDs.contains($0.key) }
        if paneNames?.isEmpty == true { paneNames = nil }
    }

    package init(id: UUID = UUID(), layout: PaneLayout, selectedPaneID: UUID) {
        self.id = id
        self.layout = layout
        self.selectedPaneID = selectedPaneID
    }
}

package indirect enum PaneLayout: Codable, Equatable, Sendable {
    case pane(UUID)
    case split(TerminalSplit, PaneLayout, PaneLayout)

    package var paneIDs: [UUID] {
        switch self {
        case .pane(let id): [id]
        case .split(_, let first, let second): first.paneIDs + second.paneIDs
        }
    }

    package func removing(_ id: UUID) -> Self? {
        switch self {
        case .pane(let current): return current == id ? nil : self
        case .split(let direction, let first, let second):
            let remainingFirst = first.removing(id)
            let remainingSecond = second.removing(id)
            guard let remainingFirst, let remainingSecond else { return remainingFirst ?? remainingSecond }
            return .split(direction, remainingFirst, remainingSecond)
        }
    }
}

/// A split tree stores pane identities only. Never persist terminal launch arguments.
package struct RecoveryLayout: Codable, Equatable, Sendable {
    package let tabs: [TerminalTab]
    package let selectedTabID: UUID?

    package init(tabs: [TerminalTab], selectedTabID: UUID?) {
        self.tabs = tabs
        self.selectedTabID = selectedTabID
    }

    package func matches(_ panes: [UUID]) -> Bool {
        let ids = Set(panes)
        let tabIDs = Set(tabs.map(\.id))
        let leaves = tabs.flatMap(\.layout.paneIDs)
        guard ids.count == panes.count, leaves.count == ids.count, Set(leaves) == ids,
              tabs.count == tabIDs.count,
              tabs.allSatisfy({ tab in
                  tab.layout.paneIDs.contains(tab.selectedPaneID)
                      && TerminalTab.validName(tab.name ?? "")
                      && (tab.paneNames ?? [:]).allSatisfy { tab.layout.paneIDs.contains($0.key) && TerminalTab.validName($0.value) }
              }) else { return false }
        return tabs.isEmpty ? selectedTabID == nil : selectedTabID.map(tabIDs.contains) == true
    }

    /// Reopening only half a split would leave two tabs with the same ID on retry.
    package func deferredPanes(available: Set<UUID>) -> Set<UUID> {
        var deferred = Set<UUID>()
        for tab in tabs {
            let ids = tab.layout.paneIDs
            if !ids.allSatisfy(available.contains) { deferred.formUnion(ids) }
        }
        return deferred
    }

    /// Dropping a finished or unavailable pane must never discard its surviving sibling.
    package func keeping(_ panes: Set<UUID>) -> Self? {
        let retained = tabs.compactMap { tab -> TerminalTab? in
            let removed = tab.layout.paneIDs.filter { !panes.contains($0) }
            guard let layout = removed.reduce(Optional(tab.layout), { $0?.removing($1) }),
                  let first = layout.paneIDs.first else { return nil }
            var updated = tab
            updated.layout = layout
            updated.retainNames()
            if !panes.contains(tab.selectedPaneID) { updated.selectedPaneID = first }
            return updated
        }
        guard let first = retained.first else { return nil }
        return Self(tabs: retained, selectedTabID: retained.first { $0.id == selectedTabID }?.id ?? first.id)
    }
}
