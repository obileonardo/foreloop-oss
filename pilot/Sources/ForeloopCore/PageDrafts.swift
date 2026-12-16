import Foundation

/// The agent editor's fields before they are saved.
public struct AgentDraft: Equatable, Sendable {
    public var profile: AgentProfile
    public var contextPaths: String
    public var writeFolders: String
    public var budget: String
    /// The face a new agent was dealt. It is not an edit until another is chosen.
    public var dealt: AgentProfile.Portrait?

    public init(_ profile: AgentProfile = AgentProfile()) {
        self.profile = profile
        contextPaths = profile.contextFiles.joined(separator: "\n")
        writeFolders = profile.permissions.writeFolders.joined(separator: "\n")
        budget = profile.budgetPercent.map(String.init) ?? ""
    }

    public init(profile: AgentProfile, contextPaths: String, writeFolders: String, budget: String, dealt: AgentProfile.Portrait? = nil) {
        self.profile = profile
        self.dealt = dealt
        self.contextPaths = contextPaths
        self.writeFolders = writeFolders
        self.budget = budget
    }

    /// Whether anything was edited since `start`, or since an empty form. Archiving an agent is not an edit.
    public func differs(from start: AgentProfile?) -> Bool {
        var start = start ?? AgentProfile()
        start.id = profile.id
        start.archivedAt = profile.archivedAt
        if let dealt { start.portrait = dealt }
        var untouched = Self(start)
        untouched.dealt = dealt
        return self != untouched
    }
}

extension AgentProfile.Portrait {
    /// A face for a new agent that none of `others` wears yet, so a team can be told apart from the first day.
    public static func dealt(beside others: [AgentProfile.Portrait]) -> Self {
        let worn = Set(others.filter { $0.person == nil }.map(\.shape))
        return Self(shape: Shape.allCases.first { !worn.contains($0) } ?? Shape.allCases[others.count % Shape.allCases.count], eyes: .dots)
    }
}

/// Agent edits that are not saved yet, one for each agent and one for a new agent. The editor leaves the window with
/// its page and with a change of layout, so what was typed is kept here until it is saved or discarded. Nothing is
/// written to disk: instructions are checked for credentials only when they are saved.
public struct AgentDrafts: Equatable, Sendable {
    private var drafts: [UUID?: AgentDraft] = [:]
    /// The agent whose editor was last open. Nil inside means a new agent; nil outside, none yet.
    public private(set) var last: UUID??

    public init() {}

    public mutating func open(_ agent: AgentProfile?) -> AgentDraft {
        last = .some(agent?.id)
        return drafts[agent?.id] ?? AgentDraft(agent ?? AgentProfile())
    }

    /// Remembers `draft`, or forgets it once it says the same as the saved agent.
    public mutating func keep(_ draft: AgentDraft, for agent: AgentProfile?) {
        drafts[agent?.id] = draft.differs(from: agent) ? draft : nil
    }

    public mutating func discard(_ id: UUID?) { drafts[id] = nil }
    public func draft(_ id: UUID?) -> AgentDraft? { drafts[id] }
}

/// What a project's Channels page holds before it is created or sent.
public struct ChannelDraft: Equatable, Sendable {
    public var creating = false
    public var name = ""
    public var members: Set<UUID> = []
    public var lead: UUID?
    public var channel: UUID?
    public var tasks: [UUID: String] = [:]
    public var notes: [UUID: String] = [:]
    package var parents: [UUID: ChannelStore.DiscussionItem] = [:]

    public init() {}

    /// Forgets text that has been sent, unless it was edited while sending.
    public mutating func sent(_ body: String, in channel: UUID, asNote: Bool, replyingTo parent: String? = nil) {
        if asNote {
            if notes[channel] == body { notes[channel] = nil }
            if parents[channel]?.id == parent { parents[channel] = nil }
        } else if tasks[channel] == body { tasks[channel] = nil }
    }

    public mutating func clearForm() { (creating, name, members, lead) = (false, "", [], nil) }
}
