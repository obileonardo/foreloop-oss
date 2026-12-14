import Darwin
@testable import ForeloopCore
import Foundation
import Testing

private struct VersionFixture {
    let base = URL.temporaryDirectory.appendingPathComponent("foreloop-versions-\(UUID())", isDirectory: true)
    let project: RegisteredProject
    let root: URL
    let versions: ProjectVersions

    init() throws {
        root = base.appendingPathComponent("work", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var registry = ProjectRegistry()
        let entry = registry.register(root)
        project = try #require(entry)
        versions = ProjectVersions(storage: base.appendingPathComponent("archive", isDirectory: true))
    }

    func write(_ path: String, _ text: String) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    func read(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func git(_ args: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", root.path, "-c", "core.hooksPath=/dev/null"] + args
        process.environment = ["PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
    }
}

@Test func checkpointRestoresDirtyTextMissingPathsAndModeButKeepsAdditions() throws {
    let f = try VersionFixture()
    defer { try? FileManager.default.removeItem(at: f.base) }
    try f.write("main.swift", "before")
    try f.write("lib/empty", "")
    let script = f.root.appendingPathComponent("main.swift")
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    let saved = try f.versions.capture(project: f.project, reason: .prompt)
    #expect(saved.count == 2)
    #expect(try f.versions.capture(project: f.project, reason: .manual) == saved)
    try f.write("main.swift", "after")
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: script.path)
    try FileManager.default.moveItem(at: f.root.appendingPathComponent("lib"), to: f.base.appendingPathComponent("original"))
    try f.write("added.swift", "new")
    let review = try f.versions.review(project: f.project, id: saved.id)
    #expect(review.changes.map(\.kind) == [.addition, .recreate, .update])
    #expect(review.changes.last?.excerpt == "0644 → 0755\n- after\n+ before")
    let receipt = try f.versions.restore(review)
    #expect(receipt.setAside == nil)
    #expect(receipt.commit == nil)
    #expect(receipt.safety.reason == .safety)
    #expect(try f.read("lib/empty").isEmpty)
    #expect(try f.read("main.swift") == "before")
    #expect(try f.read("added.swift") == "new")
    #expect(FileManager.default.isExecutableFile(atPath: script.path))
    let undo = try f.versions.review(project: f.project, id: receipt.safety.id)
    _ = try f.versions.restore(undo, settingAside: ["lib/empty"])
    #expect(try f.read("main.swift") == "after")
    #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("lib/empty").path))
}

@Test func checkpointMovesOnlySelectedAdditionsAndCanBringThemBack() throws {
    let f = try VersionFixture()
    defer { try? FileManager.default.removeItem(at: f.base) }
    let saved = try f.versions.capture(project: f.project, reason: .manual)
    try f.write("extra/file.swift", "added")
    try f.write("keep.txt", "unrelated")
    let review = try f.versions.review(project: f.project, id: saved.id)
    #expect(review.canSetAside)
    #expect(throws: ProjectVersions.Failure.stale) { try f.versions.restore(review, settingAside: ["unknown"]) }
    let receipt = try f.versions.restore(review, settingAside: ["extra/file.swift"])
    let moved = try #require(receipt.setAside)
    #expect(try String(contentsOf: moved.appendingPathComponent("extra/file.swift"), encoding: .utf8) == "added")
    #expect(try f.read("keep.txt") == "unrelated")
    #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("extra/file.swift").path))
    let undo = try f.versions.review(project: f.project, id: receipt.safety.id)
    _ = try f.versions.restore(undo)
    #expect(try f.read("extra/file.swift") == "added")
}

@Test func checkpointSkipsSensitiveGeneratedLinkedAndIgnoredFilesWithoutGit() throws {
    let f = try VersionFixture()
    defer { try? FileManager.default.removeItem(at: f.base) }
    try f.write(".gitignore", "local/*.txt\n")
    try f.write("main.swift", "visible")
    for path in [".env", "build/a", "secrets.json", "auth.json", "OneDrive-Fixture/draft", "photo.png",
                 "a.pem", "local/ignored.txt", "exports/transcript.jsonl", "hard.txt", "file.log"] {
        try f.write(path, "private test content")
    }
    try f.write("credentials.yml", "unavailable")
    try f.write("settings.txt", "password = synthetic")
    try f.write("config.yml", "token: synthetic")
    try f.write("file.dat", "data\0")
    try f.write("oversized.txt", String(repeating: "x", count: 1_048_577))
    try FileManager.default.linkItem(at: f.root.appendingPathComponent("hard.txt"), to: f.base.appendingPathComponent("link"))
    try FileManager.default.createSymbolicLink(at: f.root.appendingPathComponent("linked"), withDestinationURL: f.base)
    let saved = try f.versions.capture(project: f.project, reason: .manual)
    #expect(saved.count == 1)
    #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent(".git").path))
    try f.write(".gitignore", "main.swift\n")
    #expect(throws: ProjectVersions.Failure.unsafe) { try f.versions.review(project: f.project, id: saved.id) }
}

@Test func checkpointRejectsBranchChangeAndIgnoresGitRulesEvenOnUnbornBranch() throws {
    let f = try VersionFixture()
    defer { try? FileManager.default.removeItem(at: f.base) }
    try f.git("init", "--quiet", "--template=", "-b", "feature-a")
    try f.write(".gitignore", "ignored\n")
    try f.write("ignored", "ignored")
    try f.write("tracked.swift", "dirty")
    let saved = try f.versions.capture(project: f.project, reason: .prompt)
    #expect(saved.count == 1)
    #expect(saved.branch == "feature-a")
    try f.write("tracked.swift", "new")
    let review = try f.versions.review(project: f.project, id: saved.id)
    try f.git("symbolic-ref", "HEAD", "refs/heads/feature-b")
    #expect(throws: ProjectVersions.Failure.stale) { try f.versions.restore(review) }
    #expect(try f.read("tracked.swift") == "new")
}

@Test func checkpointHonoursParentGitIgnoreForRegisteredSubprojects() throws {
    let f = try VersionFixture()
    defer { try? FileManager.default.removeItem(at: f.base) }
    try f.git("init", "--quiet", "--template=", "-b", "feature-subprojects")
    try f.write(".gitignore", "Pilot/private/\n")
    try f.write("Pilot/private/local.txt", "omitted")
    try f.write("Pilot/Main.swift", "visible")
    var projects = ProjectRegistry()
    let entry = projects.register(f.root.appendingPathComponent("Pilot", isDirectory: true))
    let subproject = try #require(entry)
    let saved = try f.versions.capture(project: subproject, reason: .manual)
    #expect(saved.count == 1)
    #expect(saved.branch == "feature-subprojects")
}

@Test func checkpointPreflightsEveryPathBeforeWritingAndRejectsRedirects() throws {
    let f = try VersionFixture()
    defer { try? FileManager.default.removeItem(at: f.base) }
    try f.write("a", "first")
    try f.write("z", "last")
    let saved = try f.versions.capture(project: f.project, reason: .prompt)
    try f.write("a", "changed")
    try f.write("z", "changed")
    let preview = try f.versions.review(project: f.project, id: saved.id)
    try f.write("z", "concurrent")
    #expect(throws: ProjectVersions.Failure.stale) { try f.versions.restore(preview) }
    #expect(try f.read("a") == "changed")
    let next = try f.versions.review(project: f.project, id: saved.id)
    let outside = f.base.appendingPathComponent("outside")
    let target = f.root.appendingPathComponent("z")
    try FileManager.default.moveItem(at: target, to: outside)
    try FileManager.default.createSymbolicLink(at: target, withDestinationURL: outside)
    #expect(throws: ProjectVersions.Failure.stale) { try f.versions.restore(next) }
    #expect(throws: ProjectVersions.Failure.unsafe) { try f.versions.review(project: f.project, id: saved.id) }
    #expect(try f.read("a") == "changed")
    #expect(try String(contentsOf: outside, encoding: .utf8) == "concurrent")
    #expect(try f.versions.history(project: f.project).count == 1)
}

@Test func checkpointRetentionAndPreCancelledPrompt() async throws {
    let f = try VersionFixture()
    defer { try? FileManager.default.removeItem(at: f.base) }
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try f.versions.capture(project: f.project, reason: .prompt)
    }
    await #expect(throws: CancellationError.self) { try await cancelled.value }
    #expect(try f.versions.history(project: f.project).isEmpty)
    for index in 0..<32 {
        try f.write("version", "\(index)")
        try f.versions.capture(project: f.project, reason: .prompt)
    }
    let history = try f.versions.history(project: f.project)
    #expect(history.count == 30)
    let oldest = try #require(history.last)
    let review = try f.versions.review(project: f.project, id: oldest.id)
    #expect(review.changes.first?.excerpt == "- 31\n+ 2")
    let inside = ProjectVersions(storage: f.root.appendingPathComponent("copies"))
    #expect(throws: ProjectVersions.Failure.unsafe) { try inside.capture(project: f.project, reason: .manual) }
}

@Test func archiveExcludesConcurrentWritersAndReopensAfterFailure() throws {
    let f = try VersionFixture()
    defer { try? FileManager.default.removeItem(at: f.base) }
    try f.write("version", "first")
    let checkpoint = try f.versions.capture(project: f.project, reason: .manual)
    func holdLock() throws {
        try f.versions.withArchive(f.project) { _ in
            #expect(throws: ProjectVersions.Failure.busy) {
                try f.versions.capture(project: f.project, reason: .prompt)
            }
            throw ProjectVersions.Failure.stale
        }
    }
    #expect(throws: ProjectVersions.Failure.stale) { try holdLock() }
    #expect(try f.versions.history(project: f.project) == [checkpoint])
}
