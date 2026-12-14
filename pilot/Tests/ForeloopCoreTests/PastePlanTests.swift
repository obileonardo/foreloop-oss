import Foundation
import Testing
@testable import ForeloopCore

private let first = URL(fileURLWithPath: "/Users/someone/Library/Application Support/Aqua Voice/screenshots/Screenshot 1.png")
private let second = URL(fileURLWithPath: "/Users/someone/Library/Application Support/Aqua Voice/screenshots/Screenshot 2.png")
private let words = "Look at these two screenshots and tell me what changed."

@Test func textOnlyPastesAsText() {
    #expect(PastePlan.parts(for: [.init(text: words)]) == [.text(words)])
}

@Test func filesOnlyPasteAsPathsInOrder() {
    #expect(PastePlan.parts(for: [.init(files: [first]), .init(files: [second])]) == [.file(first), .file(second)])
}

@Test func aFinderCopyPastesOnlyItsPathNeverItsNameOrIcon() {
    let finder = PastePlan.Item(text: "Screenshot 1.png", files: [first], imageType: "public.tiff")
    #expect(PastePlan.parts(for: [finder]) == [.file(first)])
    // Two files copied in Finder: each item names its own file.
    let both = [finder, PastePlan.Item(text: "Screenshot 2.png", files: [second], imageType: "com.apple.icns")]
    #expect(PastePlan.parts(for: both) == [.file(first), .file(second)])
    // Names without the extension, the path itself, its address, or all names in one item: still only names.
    for name in ["Screenshot 1", first.path, first.absoluteString, "Screenshot 1.png\rScreenshot 2.png\n"] {
        #expect(PastePlan.parts(for: [.init(text: name, files: [first, second])]) == [.file(first), .file(second)])
    }
}

@Test func textWithTwoImageFilesInOneItemPastesTheTextThenBothPaths() {
    let dictation = PastePlan.Item(text: words, files: [first, second])
    #expect(PastePlan.parts(for: [dictation]) == [.text(words), .file(first), .file(second)])
}

@Test func textAndFilesAsSeparateItemsKeepTheirOrder() {
    let items = [PastePlan.Item(text: words), .init(files: [first]), .init(text: "And this one."), .init(files: [second])]
    #expect(PastePlan.parts(for: items) == [.text(words), .file(first), .text("And this one."), .file(second)])
}

@Test func textThatOnlyNamesAFileOnThePasteboardIsLeftOutWhereverItSits() {
    let items = [PastePlan.Item(text: "Screenshot 2.png"), .init(files: [first, second])]
    #expect(PastePlan.parts(for: items) == [.file(first), .file(second)])
    // Text that mentions a file among other words is text.
    let mention = "Screenshot 1.png is the before shot"
    #expect(PastePlan.parts(for: [.init(text: mention, files: [first])]) == [.text(mention), .file(first)])
}

@Test func rawImagePlusTextPastesTheTextFirst() {
    // One item holding both, as a simple writer puts them.
    #expect(PastePlan.parts(for: [.init(text: words, imageType: "public.png")])
        == [.text(words), .image(item: 0, type: "public.png")])
    // Separate items, in either order.
    #expect(PastePlan.parts(for: [.init(text: words), .init(imageType: "public.png")])
        == [.text(words), .image(item: 1, type: "public.png")])
    #expect(PastePlan.parts(for: [.init(imageType: "public.tiff"), .init(text: words)])
        == [.image(item: 0, type: "public.tiff"), .text(words)])
}

@Test func aPictureOfFormattedTextIsLeftOutForTheText() {
    let styled = PastePlan.Item(text: words, imageType: "public.png", hasFormattedText: true)
    #expect(PastePlan.parts(for: [styled]) == [.text(words)])
    // With no plain text, the picture is all there is.
    #expect(PastePlan.parts(for: [.init(imageType: "public.png", hasFormattedText: true)])
        == [.image(item: 0, type: "public.png")])
}

@Test func onlyASingleImageAloneGoesToTheAgentsOwnImagePaste() {
    #expect(PastePlan.isSingleImage(PastePlan.parts(for: [.init(imageType: "public.png")])))
    #expect(!PastePlan.isSingleImage(PastePlan.parts(for: [.init(imageType: "public.png"), .init(imageType: "public.png")])))
    #expect(!PastePlan.isSingleImage(PastePlan.parts(for: [.init(text: words, imageType: "public.png")])))
    #expect(!PastePlan.isSingleImage(PastePlan.parts(for: [.init(files: [first])])))
    #expect(!PastePlan.isSingleImage([]))
}

@Test func anEmptyPasteboardPastesNothing() {
    #expect(PastePlan.parts(for: []).isEmpty)
    #expect(PastePlan.parts(for: [.init(), .init(text: "")]).isEmpty)
    #expect(PastePlan.pastes([]).isEmpty)
}

@Test func linksPasteAsTheEngineDoes() {
    let link = URL(string: "https://example.com/a%20b")!
    #expect(PastePlan.parts(for: [.init(text: "a page title", link: link)]) == [.text(link.absoluteString)])
    #expect(PastePlan.parts(for: [.init(text: "https://example.com/a b", link: link)]) == [.text("https://example.com/a b")])
    #expect(PastePlan.parts(for: [.init(link: link)]) == [.text(link.absoluteString)])
}

@Test func piecesAreSeparatedByOneSpaceUnlessWhitespaceIsAlreadyThere() {
    #expect(PastePlan.pastes(["words", "/a.png", "/b.png"]) == ["words", " ", "/a.png", " ", "/b.png"])
    #expect(PastePlan.pastes(["words\n", "/a.png", " tail", "", "end"]) == ["words\n", "/a.png", " tail", " ", "end"])
    #expect(PastePlan.pastes(["only"]) == ["only"])
}

@Test func confirmPasteSaysWhichLinesWouldRun() {
    #expect(PasteWarning.message(for: "make test\n", in: "Shell") == "This line would run as soon as it lands in Shell. Paste it?")
    #expect(PasteWarning.message(for: "cd pilot\r\nmake test\n", in: "Paste Fixture")
        == "These 2 lines would run as soon as they land in Paste Fixture. Paste them?")
    // Text after the last line break waits on the command line for Return, so it is not counted.
    #expect(PasteWarning.message(for: "echo one\nsudo true", in: "Shell")
        == "The first line of this paste would run as soon as it lands in Shell. It includes sudo. Paste it?")
    #expect(PasteWarning.message(for: "a\nb\nc", in: "Shell")
        == "2 lines of this paste would run as soon as they land in Shell. Paste it?")
    #expect(PasteWarning.message(for: "safe\u{1B}[201~rm -rf x", in: "Claude Code")
        == "This paste holds a hidden marker that ends a paste, so what comes after it would run as soon as it lands in Claude Code. Paste it?")
    #expect(PasteWarning.approvalTitle(for: "one\n") == "Paste a line that would run")
    #expect(PasteWarning.approvalTitle(for: "one\ntwo") == "Paste a line that would run")
    #expect(PasteWarning.approvalTitle(for: "one\ntwo\n") == "Paste lines that would run")
}

@Test func aPastedPictureIsStagedAsAFileOfItsOwn() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("paste-staging-test-\(UUID())", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let one = try DropStaging.stage(Data("one".utf8), named: "pasted-image.png", in: root)
    let two = try DropStaging.stage(Data("two".utf8), named: "pasted-image.png", in: root)
    #expect(one.lastPathComponent == "pasted-image.png" && two.lastPathComponent == "pasted-image.png")
    #expect(one.deletingLastPathComponent() != two.deletingLastPathComponent())
    #expect(try Data(contentsOf: one) == Data("one".utf8))
    #expect(try Data(contentsOf: two) == Data("two".utf8))
}
