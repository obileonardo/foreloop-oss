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
