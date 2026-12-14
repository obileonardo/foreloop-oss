import Foundation
import Testing
@testable import ForeloopCore

private let staging = "/var/folders/_g/abc/T/ghostty-paste"

@Test(arguments: [
    "/var/folders/_g/abc/T/TemporaryItems/NSIRD_screencaptureui_CnXrKL/Screenshot 2026-12-06 at 16.18.53.png",
    "/private/var/folders/_g/abc/T/TemporaryItems/NSIRD_screencaptureui_CnXrKL/Screen Recording.mov",
    "/var/folders/_g/abc/C/com.apple.mail/attachment.pdf",
])
func filesInTheSystemTemporaryFoldersAreStaged(path: String) {
    #expect(DropStaging.needsStaging(path, stagingDirectory: staging))
}

@Test(arguments: [
    "/Users/someone/Desktop/Screenshot 2026-12-06 at 16.18.53.png",
    "/Volumes/External/Projects/NOTES.md",
    "/tmp/notes.txt",
    "/var/folders/_g/abc/T/ghostty-paste/drop-1A2B3C4D/Screenshot.png",
    "/private/var/folders/_g/abc/T/ghostty-paste/image.png",
    "/var/folders/_g/abc/T/ghostty-paste",
])
func otherFilesAndStagedCopiesKeepTheirPaths(path: String) {
    #expect(!DropStaging.needsStaging(path, stagingDirectory: staging))
}

@Test func aSiblingOfTheStagingFolderIsStillStaged() {
    #expect(DropStaging.needsStaging("/var/folders/_g/abc/T/ghostty-paste-old/a.png", stagingDirectory: staging))
}

@Test func pasteTextEscapesEachPathLikeTheEngine() {
    let files = [URL(fileURLWithPath: "/tmp/drop/Screenshot 2026-12-06 at 16.18.53.png"),
                 URL(fileURLWithPath: "/tmp/drop/it's (final) [v2] $5 & more!.txt")]
    #expect(DropStaging.pasteText(for: files)
        == "/tmp/drop/Screenshot\\ 2026-12-06\\ at\\ 16.18.53.png /tmp/drop/it\\'s\\ \\(final\\)\\ \\[v2\\]\\ \\$5\\ \\&\\ more\\!.txt")
}

@Test func uniqueNamesNumberAClashBeforeTheExtension() {
    let folder = URL(fileURLWithPath: "/tmp/drop", isDirectory: true)
    let taken: Set<String> = ["/tmp/drop/Shot.png", "/tmp/drop/Shot 2.png", "/tmp/drop/notes"]
    #expect(DropStaging.uniqueURL(for: "Shot.png", in: folder) { taken.contains($0.path) }.lastPathComponent == "Shot 3.png")
    #expect(DropStaging.uniqueURL(for: "notes", in: folder) { taken.contains($0.path) }.lastPathComponent == "notes 2")
    #expect(DropStaging.uniqueURL(for: "Other.png", in: folder) { taken.contains($0.path) }.lastPathComponent == "Other.png")
}

@Test func stagingCopiesEachFileFreshlyDatedAndKeepsTheOriginal() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("drop-staging-test-\(UUID())", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let source = root.appendingPathComponent("source", isDirectory: true)
    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    let first = source.appendingPathComponent("Screenshot.png")
    let other = root.appendingPathComponent("elsewhere", isDirectory: true).appendingPathComponent("Screenshot.png")
    try FileManager.default.createDirectory(at: other.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("first".utf8).write(to: first)
    try Data("second".utf8).write(to: other)
    let old = Date(timeIntervalSinceNow: -3 * 24 * 60 * 60)
    try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: first.path)

    let copies = try DropStaging.stage([first, other], in: root.appendingPathComponent("staging", isDirectory: true))

    #expect(copies.map(\.lastPathComponent) == ["Screenshot.png", "Screenshot 2.png"])
    #expect(copies[0].deletingLastPathComponent() == copies[1].deletingLastPathComponent())
    #expect(try Data(contentsOf: copies[0]) == Data("first".utf8))
    #expect(try Data(contentsOf: copies[1]) == Data("second".utf8))
    #expect(FileManager.default.fileExists(atPath: first.path))
    let dated = try #require(try copies[0].resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
    #expect(dated > Date(timeIntervalSinceNow: -60))
}

@Test func aFailedCopyLeavesNoDropFolderBehind() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("drop-staging-test-\(UUID())", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let staging = root.appendingPathComponent("staging", isDirectory: true)
    #expect(throws: (any Error).self) {
        try DropStaging.stage([root.appendingPathComponent("missing.png")], in: staging)
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: staging.path).isEmpty)
}
