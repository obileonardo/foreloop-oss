import ForeloopCore
import Foundation
import Testing

@Test func managedEditReplacesOnlyTheReviewedFileAndRejectsChangedContent() throws {
    let root = URL.temporaryDirectory.appendingPathComponent("foreloop-edit-\(UUID())", isDirectory: true)
    let sources = root.appendingPathComponent("Sources", isDirectory: true)
    try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let checkout = root.resolvingSymlinksInPath()
    let file = sources.appendingPathComponent("File.txt")
    let neighbor = sources.appendingPathComponent("Neighbor.txt")
    try "Before\n".write(to: file, atomically: false, encoding: .utf8)
    try "Untouched\n".write(to: neighbor, atomically: false, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: file.path)
    let snapshot = try ManagedEditSnapshot.capture("Sources/File.txt", in: checkout, writableFolders: ["Sources"])
    try "Newer user edit\n".write(to: file, atomically: false, encoding: .utf8)
    #expect(throws: ManagedEditSnapshot.EditError.self) { try snapshot.apply("Proposed\n") }
    #expect(try String(contentsOf: file, encoding: .utf8) == "Newer user edit\n")
    let current = try ManagedEditSnapshot.capture("Sources/File.txt", in: checkout, writableFolders: ["Sources"])
    try current.apply("Reviewed\n")
    #expect(try String(contentsOf: file, encoding: .utf8) == "Reviewed\n")
    #expect(try String(contentsOf: neighbor, encoding: .utf8) == "Untouched\n")
    #expect((try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber)?.intValue == 0o640)
    #expect(try FileManager.default.contentsOfDirectory(atPath: sources.path).sorted() == ["File.txt", "Neighbor.txt"])
}

@Test func managedEditRejectsRedirectionsBlockedPathsAndCredentialText() throws {
    let parent = URL.temporaryDirectory.appendingPathComponent("foreloop-edit-\(UUID())", isDirectory: true)
    let root = parent.appendingPathComponent("Checkout", isDirectory: true)
    let sources = root.appendingPathComponent("Sources", isDirectory: true)
    let outside = parent.appendingPathComponent("Outside", isDirectory: true)
    for folder in [sources, outside] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    defer { try? FileManager.default.removeItem(at: parent) }
    let checkout = root.resolvingSymlinksInPath()
    let original = sources.appendingPathComponent("Plain.txt")
    let external = outside.appendingPathComponent("Plain.txt")
    try "Original".write(to: original, atomically: false, encoding: .utf8)
    try "Outside".write(to: external, atomically: false, encoding: .utf8)
    try FileManager.default.createSymbolicLink(at: sources.appendingPathComponent("Link.txt"), withDestinationURL: external)
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("Alias"), withDestinationURL: outside)
    try FileManager.default.linkItem(at: external, to: sources.appendingPathComponent("Hard.txt"))
    for path in ["Sources/../Alias/Plain.txt", "Alias/Plain.txt", "Sources/Link.txt", "Sources/Hard.txt", "Sources/.env"] {
        #expect(throws: (any Error).self) { try ManagedEditSnapshot.capture(path, in: checkout, writableFolders: ["Sources", "Alias"]) }
    }
    #expect(throws: ManagedEditSnapshot.EditError.self) {
        try ManagedEditSnapshot.capture("Sources/Plain.txt", in: checkout, writableFolders: ["Source"])
    }
    let snapshot = try ManagedEditSnapshot.capture("Sources/Plain.txt", in: checkout, writableFolders: ["Sources"])
    #expect(throws: ManagedEditSnapshot.EditError.self) { try snapshot.apply("FIXTURE_TOKEN=discard-this-value") }
    try FileManager.default.removeItem(at: original)
    try FileManager.default.createSymbolicLink(at: original, withDestinationURL: external)
    #expect(throws: ManagedEditSnapshot.EditError.self) { try snapshot.apply("Blocked") }
    #expect(try String(contentsOf: external, encoding: .utf8) == "Outside")
}

@Test func managedEditRejectsTextThatDoesNotRoundTripExactly() throws {
    let root = URL.temporaryDirectory.appendingPathComponent("foreloop-edit-\(UUID())", isDirectory: true)
    let sources = root.appendingPathComponent("Sources", isDirectory: true)
    try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let checkout = root.resolvingSymlinksInPath()
    // A byte order mark disappears when decoded, so the reviewed diff would hide its removal.
    let marked = Data([0xEF, 0xBB, 0xBF]) + Data("Before\n".utf8)
    try marked.write(to: sources.appendingPathComponent("Marked.txt"))
    #expect(throws: ManagedEditSnapshot.EditError.self) {
        try ManagedEditSnapshot.capture("Sources/Marked.txt", in: checkout, writableFolders: ["Sources"])
    }
    try "Before\r\n".write(to: sources.appendingPathComponent("Plain.txt"), atomically: false, encoding: .utf8)
    let snapshot = try ManagedEditSnapshot.capture("Sources/Plain.txt", in: checkout, writableFolders: ["Sources"])
    #expect(throws: ManagedEditSnapshot.EditError.self) { try snapshot.apply("\u{FEFF}After\r\n") }
    try snapshot.apply("After\r\n")
    #expect(try Data(contentsOf: sources.appendingPathComponent("Plain.txt")) == Data("After\r\n".utf8))
}

@Test func managedEditSetChecksEveryFileFirstAndRestoresAfterAFailedWrite() throws {
    let root = URL.temporaryDirectory.appendingPathComponent("foreloop-edit-set-\(UUID())", isDirectory: true)
    let sources = root.appendingPathComponent("Sources", isDirectory: true)
    let docs = root.appendingPathComponent("Docs", isDirectory: true)
    try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: docs.path)
        try? FileManager.default.removeItem(at: root)
    }
    let checkout = root.resolvingSymlinksInPath()
    let first = sources.appendingPathComponent("A.txt")
    let second = docs.appendingPathComponent("B.txt")
    try "First\n".write(to: first, atomically: false, encoding: .utf8)
    try "Second\n".write(to: second, atomically: false, encoding: .utf8)
    let folders = ["Sources", "Docs"]
    let paths = ["Sources/A.txt", "Docs/B.txt"]
    func text(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    // Selection limits: no duplicates (ignoring case), at most eight files.
    #expect(throws: ManagedEditSnapshot.EditError.self) {
        try ManagedEditSet.capture(["Sources/A.txt", "sources/a.txt"], in: checkout, writableFolders: folders)
    }
    #expect(throws: ManagedEditSnapshot.EditError.self) { try ManagedEditSet.capture([], in: checkout, writableFolders: folders) }
    for index in 0..<9 { try "\(index)\n".write(to: sources.appendingPathComponent("\(index).txt"), atomically: false, encoding: .utf8) }
    #expect(throws: ManagedEditSnapshot.EditError.self) {
        try ManagedEditSet.capture((0..<9).map { "Sources/\($0).txt" }, in: checkout, writableFolders: folders)
    }

    // Replacements must name selected files.
    let set = try ManagedEditSet.capture(paths, in: checkout, writableFolders: folders)
    #expect(throws: ManagedEditSnapshot.EditError.self) { try set.apply(["Sources/Other.txt": "x\n"]) }
    #expect(throws: ManagedEditSnapshot.EditError.self) { try set.apply([:]) }

    // A newer change to the second file blocks both writes.
    try "Newer second\n".write(to: second, atomically: false, encoding: .utf8)
    #expect(throws: ManagedEditSnapshot.EditError.self) { try set.apply([paths[0]: "First edited\n", paths[1]: "Second edited\n"]) }
    #expect(try text(first) == "First\n" && text(second) == "Newer second\n")

    // A write that fails after the first file is written restores the first file.
    let current = try ManagedEditSet.capture(paths, in: checkout, writableFolders: folders)
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: docs.path)
    #expect(throws: ManagedEditSet.ApplyError.restored) {
        try current.apply([paths[0]: "First edited\n", paths[1]: "Second edited\n"])
    }
    #expect(try text(first) == "First\n" && text(second) == "Newer second\n")
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: docs.path)

    // Only files with replacements change.
    try current.apply([paths[1]: "Second edited\n"])
    #expect(try text(first) == "First\n" && text(second) == "Second edited\n")
}

@Test func codexEditsDecodeEachPathOnce() throws {
    func events(_ edits: String) -> Data {
        let message = #"{"summary":"Done.","edits":\#(edits)}"#
        let item = try! JSONSerialization.data(withJSONObject: ["type": "item.completed", "item": ["type": "agent_message", "text": message]])
        return item + Data("\n".utf8) + Data(#"{"type":"turn.completed","usage":{"input_tokens":3,"output_tokens":2}}"#.utf8)
    }
    let decoded = try #require(ManagedChannelResult.decodeCodexEdits(events(#"[{"path":"A.txt","replacement":"a\n"},{"path":"B.txt","replacement":null}]"#)))
    #expect(decoded.result.reply == "Done." && decoded.replacements.count == 2)
    #expect(decoded.replacements["A.txt"] == .some("a\n") && decoded.replacements["B.txt"] == .some(nil))
    #expect(ManagedChannelResult.decodeCodexEdits(events(#"[{"path":"A.txt","replacement":null},{"path":"A.txt","replacement":"a\n"}]"#)) == nil)
    #expect(ManagedChannelResult.decodeCodexEdits(events(#"[{"path":"A.txt"}]"#)) == nil)
}
