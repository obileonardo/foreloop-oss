import CryptoKit
@testable import ForeloopCore
import Foundation
import Testing

private let validHash = "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

private func fixture(_ version: String = "0.1.10", tag: String? = nil, count: Int = 1,
                     draft: Bool = false, preview: Bool = false, name: String? = nil,
                     digest: String? = validHash, size: Int = 3, state: String = "uploaded") throws -> Data {
    var asset: [String: Any] = ["name": name ?? "Foreloop-v\(version).zip", "state": state, "size": size, "id": 17]
    asset["digest"] = digest
    return try JSONSerialization.data(withJSONObject: [
        "tag_name": tag ?? "v\(version)", "draft": draft, "prerelease": preview,
        "assets": Array(repeating: asset, count: count)
    ])
}

@Test func privateUpdatesCompareNumericStableVersions() throws {
    let release = try fixture()
    #expect(try PrivateUpdate.available(in: release, running: "0.1.9")?.version == "0.1.10")
    #expect(try PrivateUpdate.available(in: release, running: "0.1.10") == nil)
    #expect(try PrivateUpdate.available(in: release, running: "1.0.0") == nil)
    for tag in ["", "v", "0.1.9", "v0..2", "v0.01.2", "v0.1.9-rc1", "v0.1.8.0", "v0.1.-2", "v0.1.9/path"] {
        #expect(throws: UpdateFailure.invalidRelease) {
            try PrivateUpdate.available(in: fixture(tag: tag), running: "0.1.5")
        }
    }
}

@Test func privateUpdatesRequireOneValidStableAsset() throws {
    for data in try [fixture(count: 0), fixture(count: 2), fixture(draft: true), fixture(preview: true),
                     fixture(name: "../Foreloop-v0.1.10.zip"), fixture(name: "Foreloop-v0.1.9.zip"),
                     fixture(digest: nil), fixture(digest: "sha256:" + String(repeating: "x", count: 64)),
                     fixture(size: 0), fixture(size: Int.max), fixture(state: "starting"), Data()] {
        #expect(throws: UpdateFailure.invalidRelease) { try PrivateUpdate.available(in: data, running: "0.1.5") }
    }
}

@Test func privateUpdatesCheckContentAndSize() throws {
    let available = try PrivateUpdate.available(in: fixture(), running: "0.1.5")
    let offer = try #require(available)
    try offer.verify(Data("abc".utf8))
    for other in ["", "ab", "abd", "abcd"] {
        #expect(throws: UpdateFailure.unsafeArchive) { try offer.verify(Data(other.utf8)) }
    }
}

@Test func privateUpdatesRejectEscapesLinksAndOversizedArchives() throws {
    let listing = """
    Archive:  file.zip
    Zip file size: 123 bytes, number of entries: 2
    drwxr-xr-x  2.1 unx        0 bx        0 stor 26-Dec-12 22:14 Foreloop.app/
    -rw-r--r--  2.1 unx      100 bX       32 defN 26-Dec-12 22:18 Foreloop.app/My File
    2 files, 100 bytes uncompressed
    """
    try PrivateUpdate.validateListing(listing)
    for (find, replacement) in [("My File", "../other"), ("My File", "a/../../b"), ("My File", "./link"),
                                ("My File", "a\\b"), ("Foreloop.app", "Else.app"), ("-rw", "lrw"),
                                ("100", "999999999"), ("2 files", "3 files")] {
        #expect(throws: UpdateFailure.unsafeArchive) {
            try PrivateUpdate.validateListing(listing.replacingOccurrences(of: find, with: replacement))
        }
    }
}

@Test func updateFallbackMatchesDistribution() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let data = try Data(contentsOf: root.appendingPathComponent("scripts/Info.plist"))
    let plist = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    let service = PrivateUpdateService(bundle: Bundle(for: NSObject.self))
    #expect(service.repository == plist["ForeloopUpdateRepository"] as? String)
    #expect(service.channel.rawValue == plist["ForeloopUpdateChannel"] as? String)
}

@Test func publicUpdateRepositoryAndHostGuardsRejectUntrustedTargets() throws {
    #expect(PrivateUpdate.validRepository("obileonardo/foreloop-oss") == "obileonardo/foreloop-oss")
    #expect(PrivateUpdate.validRepository("example/terminal") == "example/terminal")
    for invalid in ["", "foreloop", "a/b/c", "../foreloop", "a/b?x=1", "https://github.com/a/b", "owner/bad repo"] {
        #expect(PrivateUpdate.validRepository(invalid) == nil)
    }

    for allowed in [
        "https://api.github.com/repos/obileonardo/foreloop-oss/releases/latest",
        "https://release-assets.githubusercontent.com/github-production-release-asset/12345",
        "https://objects.githubusercontent.com/github-production-release-asset/12345",
        "https://github.com/obileonardo/foreloop-oss/releases/download/v0.1.8/Foreloop-v0.1.8.zip",
    ] {
        #expect(PrivateUpdate.allowedPublicDownloadURL(try #require(URL(string: allowed))))
    }
    for rejected in [
        "http://api.github.com/repos/obileonardo/foreloop-oss/releases/latest",
        "https://evil.example/Foreloop.zip",
        "https://api.github.com:8443/repos/obileonardo/foreloop-oss/releases/latest",
        "https://user:pass@api.github.com/repos/obileonardo/foreloop-oss/releases/latest",
        "https://127.0.0.1/Foreloop.zip",
    ] {
        #expect(!PrivateUpdate.allowedPublicDownloadURL(try #require(URL(string: rejected))))
    }
}

@Test func slowPrivateAssetKeepsGoingWhileItMakesProgress() {
    var transfer = PrivateAssetProgress(start: 100, limit: 16_000_000)
    for minute in 1...11 {
        #expect(transfer.accepts(UInt64(minute * 1_000_000), at: 100 + Double(minute * 60)) == true)
    }
    #expect(transfer.accepts(16_000_000, at: 800) == true)
    #expect(transfer.accepts(16_000_001, at: 801) == false)
}

@Test func privateAssetStopsOnStallRegressionOrAbsoluteDeadline() {
    var stalled = PrivateAssetProgress(start: 20, limit: 500)
    #expect(stalled.accepts(55, at: 90) == true)
    #expect(stalled.accepts(55, at: 269) == true)
    #expect(stalled.accepts(55, at: 270) == false)
    var shrinking = PrivateAssetProgress(start: 0, limit: 500)
    #expect(shrinking.accepts(100, at: 2) == true)
    #expect(shrinking.accepts(99, at: 3) == false)
    var trickle = PrivateAssetProgress(start: 500, limit: 500)
    for minute in 1...29 {
        #expect(trickle.accepts(UInt64(minute), at: 500 + Double(minute * 60)) == true)
    }
    #expect(trickle.accepts(30, at: 2300) == false)
}

@Test func incomingUpdateMustKeepBothTheRepositoryAndTheChannel() {
    let service = PrivateUpdateService(bundle: Bundle(for: NSObject.self))
    let other = service.isPublic ? "private" : "public"
    let channel = "ForeloopUpdateChannel", repository = "ForeloopUpdateRepository"
    let current = [channel: service.channel.rawValue, repository: service.repository]
    #expect(service.matchesDistribution(current))
    #expect(!service.matchesDistribution([channel: other, repository: service.repository]))
    #expect(!service.matchesDistribution([channel: service.channel.rawValue, repository: "fixture/other"]))
    #expect(!service.matchesDistribution([repository: service.repository]))
    #expect(!service.matchesDistribution([channel: service.channel.rawValue]))
}

@Test func failedInstallsPreserveTheOriginalAndCleanStaging() throws {
    let files = FileManager.default
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let app = root.appendingPathComponent("Foreloop.app")
    let candidate = root.appendingPathComponent("Incoming/Foreloop.app")
    defer { try? files.removeItem(at: root) }
    func makeFixture(_ bundle: URL, version: String) throws {
        let contents = bundle.appendingPathComponent("Contents")
        try files.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        let metadata = ["CFBundleIdentifier": "com.elvisobi.foreloop.pilot", "CFBundleExecutable": "ForeloopPilot",
                        "ForeloopBuildVariant": "daily", "CFBundleVersion": "1", "LSMinimumSystemVersion": "13.0",
                        "CFBundleShortVersionString": version, "ForeloopUpdateChannel": "public",
                        "ForeloopUpdateRepository": "fixture/updates"]
        let data = try PropertyListSerialization.data(fromPropertyList: metadata, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        try Data(version.utf8).write(to: contents.appendingPathComponent("MacOS/ForeloopPilot"))
    }
    try makeFixture(app, version: "0.1.9")
    try makeFixture(candidate, version: "0.1.10")
    let bundle = try #require(Bundle(url: app))
    let service = PrivateUpdateService(bundle: bundle)
    #expect(service.isPublic && service.repository == "fixture/updates")
    let zip = root.appendingPathComponent("unsigned.zip")
    let archive = Process()
    archive.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    archive.arguments = ["-c", "-k", "--keepParent", candidate.path, zip.path]
    try archive.run()
    archive.waitUntilExit()
    try #require(archive.terminationStatus == 0)
    let data = try Data(contentsOf: zip)
    let digest = "sha256:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    let release = try fixture(digest: digest, size: data.count)
    let available = try PrivateUpdate.available(in: release, running: "0.1.9")
    let offer = try #require(available)
    let original = try files.attributesOfItem(atPath: app.path)[.systemFileNumber] as? NSNumber
    for failure in [UpdateFailure.unavailable, .unsafeArchive, .wrongApp] {
        #expect(throws: failure) {
            try service.installBesideApp(offer) { temporary in
                if failure == .unavailable { throw UpdateFailure.unavailable }
                let file = temporary.appendingPathComponent("release.zip")
                try (failure == .unsafeArchive ? Data(data.dropLast()) : data).write(to: file)
                return file
            }
        }
        let current = try files.attributesOfItem(atPath: app.path)[.systemFileNumber] as? NSNumber
        #expect(current == original && original != nil)
        #expect(try Data(contentsOf: app.appendingPathComponent("Contents/MacOS/ForeloopPilot")) == Data("0.1.9".utf8))
        let leftovers = try files.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix(".Foreloop-update-") }
        #expect(leftovers.isEmpty)
    }
}
