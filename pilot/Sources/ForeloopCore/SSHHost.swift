import Darwin
import Foundation

/// User-supplied destinations and literal aliases only. OpenSSH owns config evaluation and authentication.
package struct SSHHost: Identifiable, Hashable, Sendable {
    package let id: String
    package let port: Int?
    package let destination: String

    package init?(_ label: String) {
        let value = label.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty, value.utf8.count <= 320, SafetyGuards.redactSecrets(in: value) == value else { return nil }
        let parts = value.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count <= 2, let host = parts.last, !host.isEmpty else { return nil }
        if parts.count == 2 && !Self.isName(parts[0]) { return nil }
        let suffix: Substring
        let target: String
        if host.hasPrefix("[") {
            guard let end = host.firstIndex(of: "]") else { return nil }
            let ip = String(host[host.index(after: host.startIndex)..<end])
            var addr = in6_addr()
            guard !ip.utf8.contains(0), inet_pton(AF_INET6, ip, &addr) == 1 else { return nil }
            target = ip
            suffix = host[host.index(after: end)...]
        } else {
            let name = host.prefix { $0 != ":" }
            guard Self.isName(name), name.count <= 253 else { return nil }
            target = String(name)
            suffix = host.dropFirst(name.count)
        }
        if suffix.isEmpty { port = nil }
        else {
            guard suffix.first == ":", let number = Int(suffix.dropFirst()), (1...65535).contains(number),
                  String(number) == suffix.dropFirst() else { return nil }
            port = number
        }
        destination = (parts.count == 2 ? String(parts[0]) + "@" : "") + target
        id = value
    }

    private static func isName(_ text: Substring) -> Bool {
        guard let first = text.first, first != "-", first != "." else { return false }
        return text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }
    }

    package var arguments: [String] {
        (port.map { ["-p", String($0)] } ?? []) + ["--", destination]
    }

    package static func aliases(in config: String) -> [SSHHost] {
        unique(directives(in: config).flatMap { $0.key == "host" ? $0.words : [] })
    }

    /// The aliases in a user's SSH config and in the files it includes. Files are only read: no Match is evaluated, and
    /// a file included for some hosts only, inside a Host or Match block, is left out because ssh may skip it.
    package static func aliases(inFile config: URL) -> [SSHHost] {
        let folder = config.deletingLastPathComponent().path
        var names: [String] = []
        var filesLeft = 256
        func read(_ path: String, depth: Int) {
            // ssh stops at the same depth, which also ends a file that includes itself.
            guard depth <= 16, filesLeft > 0, let text = text(of: URL(fileURLWithPath: path)) else { return }
            filesLeft -= 1
            var forAll = true
            for (key, words) in directives(in: text) {
                switch key {
                case "host":
                    names += words
                    forAll = words.contains("*") && !words.contains { $0.hasPrefix("!") }
                case "match": forAll = words.map { $0.lowercased() } == ["all"]
                case "include" where forAll:
                    for word in words {
                        let pattern = word.hasPrefix("/") || word.hasPrefix("~") ? word : folder + "/" + word
                        for path in paths(matching: pattern) { read(path, depth: depth + 1) }
                    }
                default: break
                }
            }
        }
        read(config.path, depth: 0)
        return unique(names)
    }

    private static func unique(_ names: [String]) -> [SSHHost] {
        var seen = Set<String>()
        return names.compactMap { name in
            guard isName(name[...]), let item = SSHHost(name), seen.insert(name.lowercased()).inserted else { return nil }
            return item
        }
    }

    private static func directives(in config: String) -> [(key: String, words: [String])] {
        config.split(whereSeparator: \.isNewline).compactMap { line in
            let text = line.prefix { $0 != "#" }.drop(while: \.isWhitespace)
            let key = text.prefix { !$0.isWhitespace && $0 != "=" }
            guard !key.isEmpty else { return nil }
            var words: [String] = []
            var word = ""
            var quoted = false
            for letter in text.dropFirst(key.count).drop(while: { $0.isWhitespace || $0 == "=" }) {
                if letter == "\"" { quoted.toggle() }
                else if letter.isWhitespace && !quoted { words.append(word); word = "" }
                else { word.append(letter) }
            }
            return (key.lowercased(), (words + [word]).filter { !$0.isEmpty })
        }
    }

    /// In the order ssh reads them. A pattern with ssh's own % or ${} names matches nothing here.
    private static func paths(matching pattern: String) -> [String] {
        var found = glob_t()
        defer { globfree(&found) }
        guard glob(pattern, GLOB_TILDE, nil, &found) == 0 else { return [] }
        return (0..<Int(found.gl_pathc)).compactMap { found.gl_pathv[$0].map { String(cString: $0) } }
    }

    private static func text(of url: URL) -> String? {
        let file = url.resolvingSymlinksInPath()
        guard !SafetyGuards.isExcludedPath(file.path),
              (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
              let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let bytes = try? handle.read(upToCount: 1_048_577), bytes.count <= 1_048_576 else { return nil }
        return String(data: bytes, encoding: .utf8)
    }
}
