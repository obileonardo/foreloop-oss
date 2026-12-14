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
        var seen = Set<String>()
        var hosts: [SSHHost] = []
        for line in config.split(whereSeparator: \.isNewline) {
            let text = line.prefix { $0 != "#" }.drop(while: \.isWhitespace)
            let key = text.prefix { !$0.isWhitespace && $0 != "=" }
            guard key.lowercased() == "host" else { continue }
            let rest = text.dropFirst(key.count).drop(while: { $0.isWhitespace || $0 == "=" })
            for alias in rest.split(whereSeparator: \.isWhitespace) {
                guard isName(alias), let item = SSHHost(String(alias)), seen.insert(alias.lowercased()).inserted else { continue }
                hosts.append(item)
            }
        }
        return hosts
    }
}
