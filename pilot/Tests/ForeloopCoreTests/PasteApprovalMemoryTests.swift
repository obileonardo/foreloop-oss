import Foundation
import Testing
@testable import ForeloopCore

@Test func rememberedPasteMatchesExactBytesAndDirectoryUntilExpiry() {
    let text = "first line\nsecond line"
    let approvedAt = Date(timeIntervalSince1970: 1_000)
    let directory = "/project"
    var pane = PasteApprovalMemory()
    #expect(!pane.contains(text, in: directory, now: approvedAt))
    pane.remember(text, in: directory, now: approvedAt)
    #expect(pane.contains(text, in: directory, now: approvedAt.addingTimeInterval(86_399)))
    #expect(!pane.contains(text + " ", in: directory, now: approvedAt))
    #expect(!pane.contains(text.replacingOccurrences(of: "\n", with: "\r\n"), in: directory, now: approvedAt))
    #expect(!pane.contains(text, in: "/another-project", now: approvedAt))
    #expect(!pane.contains(text, in: directory, now: approvedAt.addingTimeInterval(86_400)))
    let otherPane = PasteApprovalMemory()
    #expect(!otherPane.contains(text, in: directory, now: approvedAt))
}

@Test(arguments: ["one line", "one line\nsudo whoami", "one line\n\u{1b}[201~", "one line\n\u{7f}"])
func onlySafeMultilineTextCanBeRemembered(text: String) {
    var pane = PasteApprovalMemory()
    #expect(!PasteApprovalMemory.canRemember(text))
    pane.remember(text, in: "/project")
    #expect(!pane.contains(text, in: "/project"))
    #expect(PasteApprovalMemory.canRemember("first\r\n\tsecond"))
}
