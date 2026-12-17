import Foundation

/// One entry per ended agent pane. Commands, prompts and credentials are never part of this file. A conversation is
/// kept by its ID alone.
public struct QuitRecovery: Codable, Equatable, Sendable {
    public enum ResumeChoice: String, Codable, CaseIterable, Sendable {
        case automatic, exact, fresh
    }

    public struct Session: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public let spaceID: String
        public let name: String
        public let directory: String
        public fileprivate(set) var mayContinue = true
        public let resumeChoice: ResumeChoice
        // Missing in notices written before crash recovery.
        package var interrupted: Bool?
        /// The conversation the agent said it was in. Versions before this one ignore it.
        public fileprivate(set) var conversation: ConversationID?

        private enum CodingKeys: String, CodingKey {
            case id, spaceID, name, directory, mayContinue, interrupted, conversation, resumeChoice
        }

        /// `startsFresh` is for a pane whose conversation is empty, so the latest one in its folder is another one.
        public init(id: UUID, spaceID: String, name: String, directory: String,
                    conversation: ConversationID? = nil, startsFresh: Bool = false, resumeChoice: ResumeChoice = .automatic) {
            self.id = id
            self.spaceID = spaceID
            self.name = name
            self.directory = directory
            self.resumeChoice = resumeChoice
            self.conversation = resumeChoice == .fresh ? nil : conversation
            mayContinue = !startsFresh && resumeChoice == .automatic
        }

        public init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            id = try fields.decode(UUID.self, forKey: .id)
            spaceID = try fields.decode(String.self, forKey: .spaceID)
            name = try fields.decode(String.self, forKey: .name)
            directory = try fields.decode(String.self, forKey: .directory)
            // Legacy notices have no choice. Unknown preferences must never broaden recovery.
            resumeChoice = fields.contains(.resumeChoice)
                ? (try? fields.decode(ResumeChoice.self, forKey: .resumeChoice)) ?? .fresh : .automatic
            mayContinue = try fields.decode(Bool.self, forKey: .mayContinue) && resumeChoice == .automatic
            interrupted = try fields.decodeIfPresent(Bool.self, forKey: .interrupted)
            // Anything but a UUID is no ID, and never a reason to lose the rest of the file.
            conversation = resumeChoice == .fresh ? nil : ConversationID(try? fields.decode(String.self, forKey: .conversation))
        }

        public func sharesDirectory(with other: String) -> Bool {
            QuitRecovery.directoryKey(directory) == QuitRecovery.directoryKey(other)
        }

        /// What the pane shows when it restarts.
        package enum Return: Equatable, Sendable {
            case conversation(ConversationID)
            /// The latest conversation in the folder, for an agent that gave no ID.
            case latest
            case fresh
        }

        package var returns: Return {
            if let conversation, ["claude", "grok", "antigravity"].contains(spaceID) { return .conversation(conversation) }
            return mayContinue && ["codex", "claude", "grok", "mistral", "gemini"].contains(spaceID) ? .latest : .fresh
        }

        /// Only use commands whose documented latest conversation is scoped to the working directory.
        public var continuationArguments: [String] {
            switch (returns, spaceID) {
            case (.conversation(let id), "antigravity"): ["--conversation", id.argument]
            case (.conversation(let id), _): ["--resume", id.argument]
            case (.latest, "codex"): ["resume", "--last"]
            case (.latest, "gemini"): ["--resume", "latest"]
            case (.latest, _): ["--continue"]
            case (.fresh, _): []
            }
        }
    }

    private struct Location: Hashable {
        let space: String
        let directory: String
    }

    private static func directoryKey(_ directory: String) -> String {
        guard directory.hasPrefix("/"), let path = ProjectRegistry.existingFolder(URL(fileURLWithPath: directory))?.path else { return directory }
        if let attributes = try? FileManager.default.attributesOfItem(atPath: path),
           let device = attributes[.systemNumber] as? NSNumber, let inode = attributes[.systemFileNumber] as? NSNumber {
            return "\(device):\(inode)"
        }
        return path
    }

    private let revision: Int
    public let sessions: [Session]
    package private(set) var layouts: [String: RecoveryLayout]?

    public init(sessions: [Session]) {
        revision = 1
        // A directory's latest conversation cannot identify two panes independently. Persist that decision
        // so an unavailable pane cannot acquire a sibling's conversation on a later retry.
        let locations = sessions.map { session in
            Location(space: session.spaceID, directory: Self.directoryKey(session.directory))
        }
        let counts = Dictionary(grouping: locations, by: { $0 }).mapValues(\.count)
        var taken = Set<ConversationID>()
        self.sessions = zip(sessions, locations).map { session, location in
            var entry = session
            if counts[location, default: 0] > 1 { entry.mayContinue = false }
            // One conversation in two panes would have both agents writing to it.
            if let id = entry.conversation, !taken.insert(id).inserted {
                entry.conversation = nil
                entry.mayContinue = false
            }
            return entry
        }
    }

    public func merging(_ current: [Session]) -> Self {
        checkpoint(current, layouts: [:], interrupted: false)
    }

    /// Merge against unanswered sessions only. A previous live checkpoint may
    /// contain a pane the person has since closed.
    package func checkpoint(_ current: [Session], layouts live: [String: RecoveryLayout], interrupted: Bool) -> Self {
        let currentIDs = Set(current.map(\.id))
        let pending = retaining(Set(sessions.map(\.id)).subtracting(currentIDs))
        var next = Self(sessions: pending.sessions + current.map { entry in
            var session = entry
            session.interrupted = interrupted ? true : nil
            return session
        })
        var combined = pending.layouts ?? [:]
        for (space, layout) in live {
            let ids = Set(current.filter { $0.spaceID == space }.map(\.id))
            guard let active = layout.keeping(ids) else { continue }
            let previous = combined[space]?.tabs ?? []
            combined[space] = RecoveryLayout(tabs: previous + active.tabs, selectedTabID: active.selectedTabID)
        }
        next.layouts = combined.isEmpty ? nil : combined
        return next
    }

    package func retaining(_ ids: Set<UUID>) -> Self {
        var next = Self(sessions: sessions.filter { ids.contains($0.id) })
        let remaining = layouts?.compactMapValues { $0.keeping(ids) }
        next.layouts = remaining?.isEmpty == false ? remaining : nil
        return next
    }

    private var isValid: Bool {
        for (space, layout) in layouts ?? [:] {
            let ids = sessions.filter { $0.spaceID == space }.map(\.id)
            let leaves = layout.tabs.flatMap(\.layout.paneIDs)
            guard !leaves.isEmpty, Set(leaves).isSubset(of: Set(ids)), layout.matches(leaves) else { return false }
        }
        return revision == 1 && Set(sessions.map(\.id)).count == sessions.count && sessions.allSatisfy { entry in
            entry.spaceID != "shell" && !entry.spaceID.isEmpty && !entry.name.isEmpty && entry.directory.hasPrefix("/")
                && !SafetyGuards.isExcludedPath(entry.directory)
                && [entry.spaceID, entry.name, entry.directory].allSatisfy { $0.rangeOfCharacter(from: .controlCharacters) == nil }
        }
    }

    public static func read(from url: URL) throws -> Self? {
        guard let data = try RecoveryFile.read(url, limit: 1024 * 1024) else { return nil }
        let record = try JSONDecoder().decode(Self.self, from: data)
        guard record.isValid else { throw CocoaError(.fileReadCorruptFile) }
        return record.retaining(Set(record.sessions.map(\.id)))
    }

    public func write(to url: URL) throws {
        guard isValid else { throw CocoaError(.fileWriteUnknown) }
        if sessions.isEmpty { try Self.clear(at: url); return }
        let data = try JSONEncoder().encode(self)
        try RecoveryFile.write(data, to: url, limit: 1024 * 1024)
    }

    public static func clear(at url: URL) throws {
        try RecoveryFile.clear(url)
    }
}
