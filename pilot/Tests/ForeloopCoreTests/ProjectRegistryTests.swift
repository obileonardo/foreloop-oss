import ForeloopCore
import Foundation
import Testing

@Test func automaticSummaryChoosesOnlyTheCommonRegisteredProject() throws {
    let parent = URL.temporaryDirectory.appendingPathComponent("foreloop-summary-\(UUID())", isDirectory: true)
    let nested = parent.appendingPathComponent("Nested", isDirectory: true)
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: parent) }
    var registry = ProjectRegistry()
    let registeredRoot = registry.register(parent)
    let registeredChild = registry.register(nested)
    let root = try #require(registeredRoot)
    let child = try #require(registeredChild)
    let launch = URL(fileURLWithPath: child.path, isDirectory: true)
    let work = launch.appendingPathComponent("Sources", isDirectory: true)
    #expect(registry.summaryProject(launch: launch, current: work)?.path == child.path)
    #expect(registry.summaryProject(launch: URL(fileURLWithPath: root.path), current: work) == nil)
    #expect(registry.summaryProject(launch: launch, current: URL(fileURLWithPath: root.path)) == nil)
    let unmatched = URL(fileURLWithPath: root.path + "-outside")
    #expect(registry.summaryProject(launch: unmatched, current: unmatched) == nil)
    let home = URL.homeDirectory
    _ = registry.register(home)
    #expect(registry.summaryProject(launch: home, current: home) == nil)
}

@Test func projectDiscoverySkipsExcludedFoldersAndOutsideSymlinks() throws {
    let files = FileManager.default
    let root = URL.temporaryDirectory.appendingPathComponent("foreloop-projects-\(UUID())", isDirectory: true)
    defer { try? files.removeItem(at: root) }
    let parent = root.appendingPathComponent("Projects", isDirectory: true)
    let target = parent.appendingPathComponent("Visible Project", isDirectory: true)
    let protected = parent.appendingPathComponent(".GnUPG", isDirectory: true)
    let outside = root.appendingPathComponent("Sibling", isDirectory: true)
    for folder in [target, protected, outside] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
    try files.createSymbolicLink(at: parent.appendingPathComponent("Protected Alias"), withDestinationURL: protected)
    try files.createSymbolicLink(at: parent.appendingPathComponent("Outside Alias"), withDestinationURL: outside)
    #expect(try ProjectRegistry.discover(in: parent).map(\.lastPathComponent) == ["Visible Project"])
    #expect(ProjectRegistry.existingFolder(parent.appendingPathComponent("Protected Alias")) == nil)
    #expect(throws: CocoaError.self) { try ProjectRegistry.discover(in: protected) }
}

@Test func projectRegistryKeepsPinsAndRecencyWithoutDuplicatingAliases() throws {
    let files = FileManager.default
    let root = URL.temporaryDirectory.appendingPathComponent("foreloop-registry-\(UUID())", isDirectory: true)
    defer { try? files.removeItem(at: root) }
    let alpha = root.appendingPathComponent("Alpha", isDirectory: true)
    let beta = root.appendingPathComponent("Beta", isDirectory: true)
    for folder in [alpha, beta] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
    let alias = root.appendingPathComponent("Alpha Alias")
    try files.createSymbolicLink(at: alias, withDestinationURL: alpha)
    var registry = ProjectRegistry()
    let openedAlpha = registry.open(alpha, at: Date(timeIntervalSince1970: 100))
    let openedBeta = registry.open(beta, at: Date(timeIntervalSince1970: 200))
    let first = try #require(openedAlpha)
    let second = try #require(openedBeta)
    let registeredAlias = registry.register(alias)
    #expect(registeredAlias?.id == first.id)
    registry.togglePin(first.id)
    let output = root.appendingPathComponent("Registry.json")
    try registry.write(to: output)
    let saved = try ProjectRegistry.read(from: output)
    #expect(saved.entries.count == 2)
    #expect(saved.entry(at: first.path)?.pinned == true)
    #expect(saved.mostRecent?.id == second.id)
}
