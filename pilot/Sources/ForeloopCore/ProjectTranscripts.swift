import Foundation

public enum ProjectTranscripts {
    public struct Session: Codable, Identifiable, Equatable, Sendable {
        public let id: UUID
        public let title: String
        public let platform: String
        public let imported: Date
        public let text: String
    }

    public enum ImportError: Error, Equatable { case unavailable, unsupported, customIgnoreFile }
    private static let inputLimit = 524_288
    private static let recordLimit = 1_100_000

    public static func preview(file: URL, platform: String, now: Date = .now) throws -> Session {
        guard file.isFileURL, ProjectHandoff.isAllowed(file, allowJSONLines: true) else { throw ImportError.unavailable }
        let file = file.standardizedFileURL.resolvingSymlinksInPath()
        let format = file.pathExtension.lowercased()
        guard ProjectHandoff.isAllowed(file, allowJSONLines: true) else { throw ImportError.unavailable }
        guard ["md", "markdown", "txt", "jsonl"].contains(format) else { throw ImportError.unsupported }
        let data = try ProjectFileAccess.withRoot(file.deletingLastPathComponent()) { folder in
            try ProjectFileAccess.read(file.lastPathComponent, in: folder, maxBytes: inputLimit)
        }
        guard let data, let contents = String(data: data, encoding: .utf8), !contents.contains("\0") else {
            throw ImportError.unavailable
        }
        let body: String
        body = format == "jsonl" ? parseJSONLines(contents) : contents
        let title = clean(file.deletingPathExtension().lastPathComponent)
        let text = clean(body)
        guard !title.isEmpty, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ImportError.unsupported }
        return Session(id: UUID(), title: title, platform: clean(platform), imported: now, text: text)
    }

    public static func save(_ session: Session, in project: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(session)
        guard data.count <= recordLimit else { throw ImportError.unavailable }
        let file = session.id.uuidString + ".json"
        let saved = try ProjectFileAccess.withLocalCollection("transcripts", in: project, create: true) { directory in
            guard try ProjectFileAccess.ensureGitIgnore(in: directory) else { throw ImportError.customIgnoreFile }
            let created = try ProjectFileAccess.create(file, data: data, in: directory, mode: 0o600)
            if !created, try ProjectFileAccess.read(file, in: directory, maxBytes: recordLimit) != data {
                throw CocoaError(.fileWriteFileExists)
            }
            return created
        }
        guard saved != nil else { throw ImportError.unavailable }
    }

    public static func sessions(in project: URL) throws -> [Session] {
        try ProjectFileAccess.withLocalCollection("transcripts", in: project, create: false) { directory in
            let names = try ProjectFileAccess.names(in: directory).compactMap { name -> (String, Int)? in
                guard name.hasSuffix(".json"), UUID(uuidString: String(name.dropLast(5))) != nil,
                      let info = ProjectFileAccess.metadata(name, in: directory), ProjectFileAccess.isRegularFile(info) else { return nil }
                return (name, info.st_mtimespec.tv_sec)
            }
            .sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }
            let decoder = JSONDecoder()
            return names.prefix(64).compactMap { name, _ -> Session? in
                guard let data = try? ProjectFileAccess.read(name, in: directory, maxBytes: recordLimit) else { return nil }
                return try? decoder.decode(Session.self, from: data)
            }
            .sorted { $0.imported > $1.imported }
        } ?? []
    }

    private static func parseJSONLines(_ contents: String) -> String {
        var messages: [(role: String, text: String)] = []
        for line in contents.split(whereSeparator: \.isNewline) {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let message = message(from: object), !message.text.isEmpty else { continue }
            if message.delta, messages.last?.role == message.role {
                messages[messages.count - 1].text += message.text
            } else {
                messages.append((message.role, message.text))
            }
        }
        return messages.map { "## \($0.role == "user" ? "User" : "Assistant")\n\n\($0.text)" }.joined(separator: "\n\n")
    }

    private static func message(from object: [String: Any]) -> (role: String, text: String, delta: Bool)? {
        switch object["type"] as? String {
        case "user", "assistant":
            guard object["isMeta"] as? Bool != true, let type = object["type"] as? String,
                  let message = object["message"] as? [String: Any], let text = strings(message["content"]) else { return nil }
            return (type, text, false)
        case "response_item":
            guard let payload = object["payload"] as? [String: Any], payload["type"] as? String == "message",
                  let role = payload["role"] as? String, allowedRole(role), let text = strings(payload["content"]) else { return nil }
            return (role, text, false)
        case "item.completed":
            guard let item = object["item"] as? [String: Any], item["type"] as? String == "agent_message",
                  let text = item["text"] as? String else { return nil }
            return ("assistant", text, false)
        case "message":
            guard let role = object["role"] as? String, allowedRole(role), let text = strings(object["content"]) else { return nil }
            return (role, text, object["delta"] as? Bool == true)
        default: return nil
        }
    }

    private static func allowedRole(_ role: String) -> Bool {
        role == "user" || role == "assistant"
    }

    private static func strings(_ content: Any?) -> String? {
        if let text = content as? String { return text }
        guard let parts = content as? [[String: Any]] else { return nil }
        return parts.compactMap { part in
            guard let kind = part["type"] as? String, ["text", "input_text", "output_text"].contains(kind) else { return nil }
            return part["text"] as? String
        }.joined(separator: "\n")
    }

    private static func clean(_ input: String) -> String {
        let text = String(input.unicodeScalars.filter {
            $0 == "\n" || $0 == "\t" || !CharacterSet.controlCharacters.contains($0)
        })
        return SafetyGuards.redactSecrets(in: text)
    }
}
