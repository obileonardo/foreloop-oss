import ForeloopCore
import Foundation
import Testing

@Test func sessionLabelsFollowIdentityThroughRecoveryAndPruning() throws {
    let left = UUID(), right = UUID()
    var tab = TerminalTab(layout: .split(.right, .pane(left), .pane(right)), selectedPaneID: right)
    let changed1 = tab.rename(" Build ")
    #expect(changed1)
    let changed2 = tab.rename("Tests", pane: left)
    #expect(changed2)
    let changed3 = tab.rename("Output", pane: right)
    #expect(changed3)
    let changed4 = tab.rename("oops", pane: UUID())
    #expect(!changed4)
    let layout = RecoveryLayout(tabs: [tab], selectedTabID: tab.id)
    let copy = try JSONDecoder().decode(RecoveryLayout.self, from: JSONEncoder().encode(layout))
    #expect(copy == layout)
    let pruned = try #require(copy.keeping([left]))
    #expect(pruned.matches([left]))
    #expect(pruned.tabs[0].name == "Build")
    #expect(pruned.tabs[0].paneNames == [left: "Tests"])
    #expect(pruned.tabs[0].selectedPaneID == left)
}

@Test func unnamedSessionLayoutRemainsCompatibleAndInvalidInputLeavesNamesAlone() throws {
    let id = UUID()
    var tab = TerminalTab(layout: .pane(id), selectedPaneID: id)
    let data = try JSONEncoder().encode(tab)
    #expect(!String(decoding: data, as: UTF8.self).contains("name"))
    #expect(try JSONDecoder().decode(TerminalTab.self, from: data) == tab)
    let changed5 = tab.rename("Workspace")
    #expect(changed5)
    let changed6 = tab.rename("name\nnext")
    #expect(!changed6)
    let changed7 = tab.rename(String(repeating: "a", count: 65))
    #expect(!changed7)
    #expect(tab.name == "Workspace")
    let changed8 = tab.rename("   ")
    #expect(changed8)
    #expect(tab.name == nil)
}
