import ForeloopCore
import Foundation

struct ShellWorkspaceSnapshot: Codable {
    struct Pane: Codable {
        let id: UUID
        let directory: String
    }

    static let maxPanes = 16
    let revision: Int
    private(set) var panes: [Pane]
    private(set) var tabs: [TerminalTab]
    private(set) var selectedTabID: UUID?
    let spaceID: String

    @MainActor
    init(runtime: SpaceRuntime, spaceID: String) {
        revision = 1
        panes = runtime.panes.map { pane in
            let reported = pane.state.workingDirectory.flatMap {
                $0.hasPrefix("/") ? ProjectRegistry.existingFolder(URL(fileURLWithPath: $0))?.path : nil
            }
            return Pane(id: pane.id, directory: reported ?? pane.directory)
        }
        tabs = runtime.tabs
        selectedTabID = runtime.activeTabID
        self.spaceID = spaceID
    }

    var layout: RecoveryLayout { RecoveryLayout(tabs: tabs, selectedTabID: selectedTabID) }

    /// Keep tabs on an offline volume until a later launch. Never silently put
    /// the original pane ID or its saved output in an unrelated project.
    func keeping(_ ids: Set<UUID>) -> Self? {
        guard let kept = layout.keeping(ids) else { return nil }
        var snapshot = self
        snapshot.panes = panes.filter { ids.contains($0.id) }
        snapshot.tabs = kept.tabs
        snapshot.selectedTabID = kept.selectedTabID
        return snapshot
    }

    func including(_ offline: Self?) -> Self {
        guard let offline else { return self }
        var snapshot = self
        snapshot.panes += offline.panes
        snapshot.tabs += offline.tabs
        snapshot.selectedTabID = selectedTabID ?? offline.selectedTabID
        return snapshot
    }

    var isValid: Bool {
        revision == 1 && panes.count <= Self.maxPanes
            && panes.allSatisfy { $0.directory.hasPrefix("/") && !SafetyGuards.isExcludedPath($0.directory) }
            && layout.matches(panes.map(\.id))
    }

    static func read(from url: URL) -> Self? {
        guard let bytes = try? RecoveryFile.read(url, limit: 65_536),
              let snapshot = try? JSONDecoder().decode(Self.self, from: bytes), snapshot.isValid else { return nil }
        return snapshot
    }

    func write(to url: URL) throws {
        guard isValid else { throw CocoaError(.fileWriteUnknown) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        try RecoveryFile.write(encoder.encode(self), to: url, limit: 65_536)
    }
}
