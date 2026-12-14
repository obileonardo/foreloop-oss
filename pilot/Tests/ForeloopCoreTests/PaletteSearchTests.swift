import Foundation
import Testing
@testable import ForeloopCore

@Test func paletteKeepsTabAndPaneNumbersTogether() {
    func row(_ tab: Int, _ pane: Int) -> PaletteItem {
        var item = PaletteItem(id: "\(tab).\(pane)", kind: .command, title: "Tab \(tab) · Pane \(pane) · Project 12",
                               keywords: ["go to pane"])
        item.paneLocation = .init(tab: tab, pane: pane)
        return item
    }
    let panes = [row(1, 2), row(2, 1), row(2, 12)]
    #expect(PaletteSearch.results(panes, query: "Go to Pane Tab 2 Pane 1").map(\.id) == ["2.1"])
    #expect(PaletteSearch.results(panes, query: "pane 2 tab 1").map(\.id) == ["1.2"])
    #expect(PaletteSearch.results(panes, query: "tab 12 pane 1").isEmpty)
    #expect(PaletteSearch.results(panes, query: "project 12").count == 3)
}

/// Rows shaped like the palette's own, deliberately given out of group order.
private let rows: [PaletteItem] = [
    .init(id: "command.newTab", kind: .command, title: "New Tab", shortcut: "⌘T"),
    .init(id: "space.shell", kind: .space, title: "Shell", detail: "Running", shortcut: "⌃1", isCurrent: true),
    .init(id: "space.codex", kind: .space, title: "Codex", shortcut: "⌃2"),
    .init(id: "space.gemini", kind: .space, title: "Gemini", shortcut: "⌃5"),
    .init(id: "command.splitRight", kind: .command, title: "Split Right", shortcut: "⌘D"),
    .init(id: "command.splitBelow", kind: .command, title: "Split Below", shortcut: "⇧⌘D"),
    .init(id: "command.search", kind: .command, title: "Search Workspace", shortcut: "⇧⌘F"),
    .init(id: "command.timeline", kind: .command, title: "Project Timeline"),
    .init(id: "look.midnightGlass", kind: .look, title: "Midnight Glass", keywords: ["look", "dark", "theme"], isCurrent: true),
    .init(id: "look.paperStudio", kind: .look, title: "Paper Studio", keywords: ["look", "light", "theme"]),
    .init(id: "layout.silo", kind: .layout, title: "Silo", keywords: ["layout"]),
    .init(id: "layout.roadster", kind: .layout, title: "Roadster", keywords: ["layout"], isCurrent: true),
    .init(id: "project.foreloop", kind: .project, title: "Foreloop", detail: "~/Projects", keywords: ["Projects"]),
]

private func ids(_ query: String) -> [String] { PaletteSearch.results(rows, query: query).map(\.id) }

@Test func nothingTypedListsEveryRowInGroupOrderSpacesFirst() {
    let results = PaletteSearch.results(rows, query: "  ")
    #expect(results.count == rows.count)
    #expect(results.map(\.kind) == results.map(\.kind).sorted())
    #expect(results.prefix(3).map(\.id) == ["space.shell", "space.codex", "space.gemini"])
    // Within a group, the order given.
    #expect(results.filter { $0.kind == .command }.map(\.id)
        == ["command.newTab", "command.splitRight", "command.splitBelow", "command.search", "command.timeline"])
    #expect(PaletteSearch.sections(results).map(\.kind) == [.space, .layout, .look, .project, .command])
}

@Test func theCurrentSpaceIsSelectedUntilSomethingIsTyped() {
    let empty = PaletteSearch.results(rows, query: "")
    #expect(PaletteSearch.initialSelection(in: empty, query: "") == "space.shell")
    // A current Look or layout is not where Return should go with nothing typed; only the Space is.
    let noCurrentSpace = empty.filter { $0.kind != .space }
    #expect(PaletteSearch.initialSelection(in: noCurrentSpace, query: "") == noCurrentSpace.first?.id)
    let typed = PaletteSearch.results(rows, query: "gem")
    #expect(PaletteSearch.initialSelection(in: typed, query: "gem") == "space.gemini")
    #expect(PaletteSearch.initialSelection(in: [], query: "zz") == nil)
}

@Test func aSpaceIsOneSearchAway() {
    #expect(ids("Gemi").first == "space.gemini")
    #expect(ids("codex").first == "space.codex")
}

@Test func wordsInTheTitlesOrderBeatTheSameWordsApart() {
    #expect(ids("split r").first == "command.splitRight")
    #expect(ids("split b").first == "command.splitBelow")
    #expect(ids("split").prefix(2).map { $0 } == ["command.splitRight", "command.splitBelow"])
}

@Test func initialsFindACommand() {
    #expect(ids("nt").first == "command.newTab")
    #expect(ids("sr").first == "command.splitRight")
    #expect(ids("pt").first == "command.timeline")
}

@Test func caseAccentsAndWidthAreIgnored() {
    #expect(ids("PAPER").first == "look.paperStudio")
    #expect(ids("pâper").first == "look.paperStudio")
    #expect(ids("ｒｏａｄ").first == "layout.roadster")
}

@Test func keywordsMatchButRankBelowTheTitle() {
    #expect(ids("dark").first == "look.midnightGlass")
    // "light" is also Split Right's letters in order, which ranks far below a keyword.
    #expect(ids("light").first == "look.paperStudio")
    // "silo" is the layout's own title.
    #expect(ids("silo").first == "layout.silo")
    // Every word must match somewhere: the title, a keyword, or both between them.
    #expect(ids("dark theme") == ["look.midnightGlass"])
    #expect(ids("silo zz").isEmpty)
}

@Test func lettersInOrderAreTheLastResort() {
    #expect(ids("swksp") == ["command.search"])
    #expect(ids("qqq").isEmpty)
    let inside = PaletteSearch.score(rows[6], query: "workspace")!
    let scattered = PaletteSearch.score(rows[6], query: "swksp")!
    #expect(inside > scattered)
}

@Test func equalMatchesKeepGroupThenGivenOrder() {
    let same: [PaletteItem] = [
        .init(id: "c", kind: .command, title: "Codex"),
        .init(id: "a", kind: .command, title: "Alpha One"),
        .init(id: "s", kind: .space, title: "Codex"),
        .init(id: "b", kind: .command, title: "Alpha Two"),
    ]
    #expect(PaletteSearch.results(same, query: "codex").map(\.id) == ["s", "c"])
    #expect(PaletteSearch.results(same, query: "alpha").map(\.id) == ["a", "b"])
}

@Test func shorterTitlesRankFirstAmongEqualMatches() {
    let titles: [PaletteItem] = [
        .init(id: "long", kind: .command, title: "Project Transcripts"),
        .init(id: "short", kind: .command, title: "Project Files"),
    ]
    #expect(PaletteSearch.results(titles, query: "project").map(\.id) == ["short", "long"])
}

@Test func arrowsMoveAndHoldAtTheEnds() {
    let results = PaletteSearch.results(rows, query: "")
    #expect(PaletteSearch.move(from: "space.shell", by: 1, in: results) == "space.codex")
    #expect(PaletteSearch.move(from: "space.shell", by: -1, in: results) == "space.shell")
    #expect(PaletteSearch.move(from: results.last?.id, by: 1, in: results) == results.last?.id)
    #expect(PaletteSearch.move(from: "gone", by: 1, in: results) == results[1].id)
    #expect(PaletteSearch.move(from: nil, by: 1, in: []) == nil)
}

@Test func theMenusEllipsisIsNotPartOfATitle() {
    let item = PaletteItem(id: "x", kind: .command, title: "Approvals…")
    #expect(PaletteSearch.score(item, query: "approvals") == 1000)
}
