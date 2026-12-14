import ForeloopCore
import Foundation

struct WorkspaceDiagnostics: Sendable {
    struct Entry: Sendable {
        let category: String
        let timestamp: Date
        let message: String

        init(category: String, message: String, timestamp: Date = .now) {
            self.category = WorkspaceDiagnostics.clean(category)
            self.message = WorkspaceDiagnostics.clean(message)
            self.timestamp = timestamp
        }
    }

    private(set) var entries: [Entry] = []

    mutating func append(category: String, message: String) {
        let event = Entry(category: category, message: message)
        guard entries.last?.category != event.category || entries.last?.message != event.message else { return }
        entries.append(event)
        if entries.count > 60 { entries.removeFirst(entries.count - 60) }
    }

    func report(version: String, systemVersion: String, layout: String, mode: String, memory: Double,
                spaces: [(name: String, installed: Bool, sessions: Int)]) -> String {
        let system = Self.clean(systemVersion)
        let heading = """
        Foreloop Diagnostics
        App version · \(Self.clean(version))
        macOS · \(system)
        Workspace · \(Self.clean(layout)) / \(Self.clean(mode))
        App memory · \(Int(max(0, memory.isFinite ? memory : 0))) MB

        Spaces
        """
        let installed = spaces.map { "\(Self.clean($0.name)) · \($0.installed ? "Installed" : "Missing CLI") · \($0.sessions) terminal(s)" }
        let events = entries.map { "\($0.timestamp.ISO8601Format()) · \($0.category) · \($0.message)" }
        return ([heading] + installed + ["", "Recent application events"] + (events.isEmpty ? ["No events"] : events))
            .joined(separator: "\n") + "\n"
    }

    private static func clean(_ text: String) -> String {
        let redacted = SafetyGuards.redactSecrets(in: text)
        let singleLine = redacted.split(whereSeparator: \.isNewline).joined(separator: " ")
        return String(singleLine.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.prefix(720))
    }
}
