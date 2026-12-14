import CryptoKit
import Foundation

public enum UpdateFailure: Error, Equatable {
    case missingCLI, signIn, unavailable, invalidRelease, unsafeArchive, wrongApp, reopen, location, install
}

/// Signed daily builds from the configured stable release channel can replace Foreloop.
public struct PrivateUpdate: Equatable, Sendable {
    public enum Channel: String, Equatable, Sendable {
        case `private`
        case `public`
    }

    public let version: String
    let assetID: Int
    let size: Int
    let digest: String
    static let maxDownload = 128 * 1024 * 1024
    static let allowedAssetHosts: Set<String> = [
        "api.github.com",
        "github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com",
    ]

    public static func validRepository(_ slug: String) -> String? {
        let trimmed = slug.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2,
              parts.allSatisfy({ part in
                  !part.isEmpty && part.count <= 100 && part != "." && part != ".."
                      && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }
              }) else { return nil }
        return trimmed
    }

    public static func allowedPublicDownloadURL(_ url: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: true),
              parts.scheme?.lowercased() == "https",
              parts.user == nil, parts.password == nil, parts.port == nil,
              let host = parts.host?.lowercased(),
              allowedAssetHosts.contains(host) else { return false }
        return true
    }

    private struct Release: Decodable {
        let tag_name: String
        let draft, prerelease: Bool
        let assets: [Asset]

        struct Asset: Decodable {
            let id: Int
            let name, state: String
            let size: Int
            let digest: String?
        }
    }

    static func components(_ version: String) throws -> [Int] {
        let fields = version.split(separator: ".", omittingEmptySubsequences: false)
        guard fields.count == 3 else { throw UpdateFailure.invalidRelease }
        return try fields.map { field in
            guard let value = Int(field), value >= 0, String(value) == field else {
                throw UpdateFailure.invalidRelease
            }
            return value
        }
    }

    public static func available(in data: Data, running: String) throws -> Self? {
        guard let release = try? JSONDecoder().decode(Release.self, from: data),
              !release.draft, !release.prerelease, release.tag_name.first == "v" else {
            throw UpdateFailure.invalidRelease
        }
        let version = String(release.tag_name.dropFirst())
        guard try components(running).lexicographicallyPrecedes(components(version)) else { return nil }
        let matches = release.assets.filter { $0.name == "Foreloop-\(release.tag_name).zip" }
        guard matches.count == 1, let asset = matches.first, asset.state == "uploaded",
              asset.id > 0, (1...maxDownload).contains(asset.size),
              let digest = asset.digest, digest.hasPrefix("sha256:"), digest.utf8.count == 71,
              digest.dropFirst(7).allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else {
            throw UpdateFailure.invalidRelease
        }
        return Self(version: version, assetID: asset.id, size: asset.size, digest: String(digest.dropFirst(7)))
    }

    func verify(_ data: Data) throws {
        guard data.count == size, SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == digest
        else { throw UpdateFailure.unsafeArchive }
    }

    // Foreloop's distribution ZIP contains one bundle made of directories and ordinary files.
    static func validateListing(_ listing: String) throws {
        let lines = listing.split(separator: "\n")
        guard lines.count > 3, lines.count < 10004, lines[0].hasPrefix("Archive:"),
              lines[1].hasPrefix("Zip file size:"), lines.last?.hasPrefix("\(lines.count - 3) files,") == true
        else { throw UpdateFailure.unsafeArchive }
        var remaining = 512 * 1024 * 1024
        var seen = Set<String>()
        for line in lines.dropFirst(2).dropLast() {
            let fields = line.split(separator: " ", maxSplits: 9)
            guard fields.count == 10, fields[0].first == "d" || fields[0].first == "-",
                  let bytes = Int(fields[3]), (0...remaining).contains(bytes),
                  fields[9].hasPrefix("Foreloop.app/"), !fields[9].contains("\\"),
                  !fields[9].contains(":"), !fields[9].contains("//"),
                  !fields[9].split(separator: "/").contains(where: { $0 == ".." || $0 == "." }),
                  seen.insert(fields[9].lowercased()).inserted else { throw UpdateFailure.unsafeArchive }
            remaining -= bytes
        }
    }
}
