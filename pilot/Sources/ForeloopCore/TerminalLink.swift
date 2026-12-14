import Foundation

public enum TerminalLink: Equatable, Sendable {
    case browser(URL)
    case file(URL)

    public static func resolve(_ input: String, relativeTo directory: String) -> Self? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf8.count <= 8192,
              !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        if let url = URL(string: text), let scheme = url.scheme?.lowercased() {
            switch scheme {
            case "https", "http":
                guard url.host?.isEmpty == false, url.user == nil, url.password == nil,
                      SafetyGuards.redactSecrets(in: text) == text else { return nil }
                return .browser(url)
            case "file":
                guard url.isFileURL, url.host == nil || url.host == "localhost" || url.host == "" else { return nil }
                return localFile(url)
            default:
                if text.contains("://") { return nil }
            }
        }
        let path = text.replacingOccurrences(of: #":\d+(?::\d+)?$"#, with: "", options: .regularExpression)
        let expanded = (path as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return localFile(URL(fileURLWithPath: expanded)) }
        guard let base = ProjectRegistry.existingFolder(URL(fileURLWithPath: directory)) else { return nil }
        return localFile(base.appendingPathComponent(expanded))
    }

    private static func localFile(_ candidate: URL) -> Self? {
        guard !SafetyGuards.isExcludedPath(candidate.path) else { return nil }
        let path = candidate.standardizedFileURL.resolvingSymlinksInPath()
        guard !SafetyGuards.isExcludedPath(path.path), FileManager.default.fileExists(atPath: path.path) else { return nil }
        return .file(path)
    }
}
