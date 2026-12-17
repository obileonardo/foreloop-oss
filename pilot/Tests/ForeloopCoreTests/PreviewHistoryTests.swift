import CoreGraphics
import Foundation
import ForeloopCore
import Testing

private struct HistoryFixture {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let image: CGImage
    var history: PreviewHistory { PreviewHistory(root: root) }

    init(width: Int = 32) throws {
        let context = try #require(CGContext(data: nil, width: width, height: 20, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: 20))
        image = try #require(context.makeImage())
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    }

    func savedFile() throws -> URL {
        let base = root.appendingPathComponent("PreviewHistory")
        let folder = try #require(FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil).first)
        #expect(folder.lastPathComponent.count == 64)
        return folder.appendingPathComponent("1.png")
    }
}

@Test func previewRecoveryIsExplicitPrivateAndProjectScoped() async throws {
    let fixture = try HistoryFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let first = fixture.history
    #expect(try await first.load(project: "a").isEmpty)
    #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.root.path).isEmpty)
    try await first.save(fixture.image, project: "a")
    let file = try fixture.savedFile()
    let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
    #expect(attrs[.posixPermissions] as? Int == 0o600)
    let reopened = fixture.history
    #expect(try await reopened.load(project: "b").isEmpty)
    let entries = try await reopened.load(project: "a")
    #expect(entries.count == 1)
    #expect(entries.first?.image?.width == 32)
    #expect(entries.first?.image?.height == 20)
    try await reopened.remove(try #require(entries.first))
    #expect(try await first.load(project: "a").isEmpty)
}

@Test func previewHistoryNeverEvictsAndCanRecoverFromCorruption() async throws {
    let fixture = try HistoryFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let history = fixture.history
    for _ in 0..<5 { try await history.save(fixture.image, project: "a") }
    await #expect(throws: PreviewHistory.Failure.full) { try await history.save(fixture.image, project: "a") }
    let file = try fixture.savedFile()
    try Data("unreadable".utf8).write(to: file)
    let entries = try await history.load(project: "a")
    #expect(entries.filter { $0.image != nil }.count == 4)
    let damaged = try #require(entries.first { $0.image == nil })
    try await history.remove(damaged)
    try await history.save(fixture.image, project: "a")
    #expect(try await history.load(project: "a").count == 5)
}

@Test func previewHistoryRejectsOversizeAndDoesNotFollowLinksOrRemoveReplacements() async throws {
    let fixture = try HistoryFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let oversized = try HistoryFixture(width: 4097)
    defer { try? FileManager.default.removeItem(at: oversized.root) }
    let history = fixture.history
    await #expect(throws: PreviewHistory.Failure.invalid) { try await history.save(oversized.image, project: "a") }
    try await history.save(fixture.image, project: "a")
    let entries = try await history.load(project: "a")
    let original = try #require(entries.first)
    let file = try fixture.savedFile()
    let target = fixture.root.appendingPathComponent("original.png")
    try FileManager.default.moveItem(at: file, to: target)
    try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)
    #expect(try await history.load(project: "a").isEmpty)
    await #expect(throws: PreviewHistory.Failure.changed) { try await history.remove(original) }
    #expect(FileManager.default.fileExists(atPath: target.path))
}
