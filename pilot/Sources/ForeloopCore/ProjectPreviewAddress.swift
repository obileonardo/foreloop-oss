import Foundation

/// A development server chosen by the person viewing the project.
public struct ProjectPreviewAddress: Equatable, Sendable {
    public let url: URL

    public init?(_ address: String) {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let input = trimmed.contains("://") ? trimmed : "http://" + trimmed
        guard !input.contains("\\"),
              !input.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              let parts = URLComponents(string: input),
              ["http", "https"].contains(parts.scheme?.lowercased()),
              let host = parts.percentEncodedHost?.lowercased(),
              ["127.0.0.1", "localhost", "[::1]"].contains(host),
              let port = parts.port, (1...65535).contains(port),
              parts.user == nil, parts.password == nil,
              let url = parts.url else { return nil }
        self.url = url
    }

    public func allows(_ destination: URL) -> Bool {
        // WebKit drops a default port during navigation. Initial input still needs one.
        guard var parts = URLComponents(url: destination, resolvingAgainstBaseURL: true),
              parts.scheme?.lowercased() == url.scheme?.lowercased() else { return false }
        if parts.port == nil { parts.port = url.scheme?.lowercased() == "https" ? 443 : 80 }
        guard let address = parts.string, let other = Self(address) else { return false }
        return url.host?.lowercased() == other.url.host?.lowercased() && url.port == other.url.port
    }
}
