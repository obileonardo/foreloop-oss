import CryptoKit
import Darwin
import Foundation

/// Names and lifecycle signals only. No transcripts, task descriptions, tool results or prompts.
public struct SubagentActivity: Equatable, Sendable {
    public struct Row: Identifiable, Equatable, Sendable {
        public let id: String
        public let name: String
        public let delegation: Bool
    }
    public private(set) var rows: [Row] = []
    public init() {}

    public mutating func apply(_ event: WorkerEvent) {
        switch event.kind {
        case .clear: rows.removeAll()
        case .stop: rows.removeAll { $0.id == event.id || $0.id.hasPrefix(event.id + ".") }
        case .countStart:
            // Some CLIs report a tool name without a unique call ID. Count simultaneous
            // calls in that group without attributing a completion to a particular task.
            if rows.count < 64 {
                rows.append(Row(id: event.id + "." + UUID().uuidString, name: event.name, delegation: false))
            }
        case .countStop:
            if let index = rows.firstIndex(where: { $0.id.hasPrefix(event.id + ".") }) { rows.remove(at: index) }
        case .start, .delegate:
            let row = Row(id: event.id, name: event.name, delegation: event.kind == .delegate)
            if let index = rows.firstIndex(where: { $0.id == row.id }) {
                rows[index] = row
            } else if rows.count < 64 {
                rows.append(row)
            }
        }
    }
}

public struct WorkerEvent: Equatable, Sendable {
    fileprivate enum Kind: String { case start, stop, delegate, clear, countStart, countStop }
    fileprivate let kind: Kind
    fileprivate let id: String
    fileprivate let name: String

    private static func identity(_ value: Any?) -> String? {
        guard let value = value as? String, !value.isEmpty, value.utf8.count <= 512 else { return nil }
        return SHA256.hash(data: Data(value.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    fileprivate static func label(_ value: Any?) -> String {
        guard let name = value as? String, !name.isEmpty, name.utf8.count <= 56,
              name.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || "-_. ".unicodeScalars.contains($0) }),
              !name.trimmingCharacters(in: .whitespaces).isEmpty else { return "Subagent" }
        return name
    }

    public static func decode(_ data: Data, source: String = "worker") -> [Self] {
        guard data.count <= AttentionSignals.inputLimit,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let event = (json["hook_event_name"] ?? json["hookEventName"]) as? String else { return [] }
        if source == "worker-gemini" {
            guard event == "BeforeTool" || event == "AfterTool",
                  let tool = json["tool_name"] as? String, SubagentHooks.geminiTools.contains(tool),
                  let key = identity(tool) else { return [] }
            return [Self(kind: event == "BeforeTool" ? .countStart : .countStop, id: key, name: tool)]
        }
        if source == "worker-vibe" {
            guard event == "pre_agent" || event == "post_agent",
                  let parent = json["parent_session_id"] as? String, !parent.isEmpty,
                  let name = json["agent_name"] as? String, name.lowercased() != "main",
                  let key = identity(json["session_id"]) else { return [] }
            return [Self(kind: event == "pre_agent" ? .start : .stop, id: key, name: label(name))]
        }
        if source == "worker-agy" {
            if event == "Stop" { return [Self(kind: .clear, id: "all", name: "")] }
            guard let call = json["toolCall"] as? [String: Any], call["name"] as? String == "invoke_subagent",
                  let key = identity(call["id"]) else { return [] }
            if event == "PostToolUse" { return [Self(kind: .stop, id: key, name: "")] }
            guard event == "PreToolUse", let args = call["args"] as? [String: Any],
                  let requests = args["Subagents"] as? [[String: Any]] else { return [] }
            // A call can request several subagents. Its end does not establish their completion.
            return requests.prefix(64).enumerated().map { index, request in
                Self(kind: .delegate, id: "\(key).\(index)", name: label(request["TypeName"]))
            }
        }
        let agent = json["agent_id"] ?? json["agentId"] ?? json["subagentId"]
        if source == "grok", agent == nil,
           event == "SubagentStart" || event == "SubagentStop",
           let key = identity(json["sessionId"]) {
            return [Self(kind: event == "SubagentStart" ? .countStart : .countStop,
                         id: key, name: "Subagent")]
        }
        guard let key = identity(agent) else { return [] }
        switch event {
        case "SubagentStart":
            return [Self(kind: .start, id: key, name: label(json["agent_type"] ?? json["agentType"]))]
        case "SubagentStop":
            return [Self(kind: .stop, id: key, name: "")]
        default: return []
        }
    }
}

extension AttentionRelay {
    /// Atomic markers use the existing session folder. Never open files supplied by a child process.
    public func recordWorker(_ event: WorkerEvent, at date: Date = .now) throws {
        let micros = UInt64(max(0, date.timeIntervalSince1970) * 1_000_000)
        let label = Data(event.name.utf8).base64EncodedString().replacingOccurrences(of: "/", with: "_")
        let marker = "worker-\(micros)-\(event.kind.rawValue)-\(event.id)-\(label)-\(UUID().uuidString.prefix(8))"
        try ProjectFileAccess.withRoot(folder) {
            _ = try ProjectFileAccess.create(marker, data: Data(), in: $0, mode: 0o600)
        }
    }

    public func takeWorkers() -> [WorkerEvent] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        return names.filter { $0.hasPrefix("worker-") }.sorted().compactMap { name in
            let parts = name.components(separatedBy: "-")
            guard parts.count == 6, UInt64(parts[1]) != nil, let kind = WorkerEvent.Kind(rawValue: parts[2]),
                  parts[3].utf8.count <= 28, parts[5].count == 8,
                  let bytes = Data(base64Encoded: parts[4].replacingOccurrences(of: "_", with: "/")),
                  let value = String(data: bytes, encoding: .utf8),
                  value.isEmpty || value == WorkerEvent.label(value) else { return nil }
            let removed = folder.appendingPathComponent(name).withUnsafeFileSystemRepresentation { path in
                path.map { unlink($0) } ?? -1
            }
            return removed == 0 ? WorkerEvent(kind: kind, id: parts[3], name: value) : nil
        }
    }
}
