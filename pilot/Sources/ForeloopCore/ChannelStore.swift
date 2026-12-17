import Darwin
import Foundation
import SQLite3

public struct ChannelStore: Sendable {
    public struct Channel: Identifiable, Equatable, Sendable {
        public let id: UUID
        public let projectPath: String
        public let name: String
    }

    public struct Ticket: Identifiable, Equatable, Sendable {
        public enum State: String, CaseIterable, Identifiable, Sendable {
            case requested = "Asked, not built"
            case review = "Needs review"
            case built = "Built, not pushed"
            case pushed = "Pushed, not live"
            case done = "Done"
            public var id: Self { self }
        }

        public let id: UUID
        public let agentID: UUID?
        public let text: String
        public let state: State
        public let created: Date
    }

    public struct Worktree: Identifiable, Equatable, Sendable {
        public let agentID: UUID
        public let path: String
        public let branch: String
        public var id: UUID { agentID }

        /// No registered checkout. Only valid for a text run with no path claims.
        public static func readOnly(agentID: UUID, in channel: Channel) -> Self {
            Self(agentID: agentID, path: channel.projectPath, branch: "")
        }

        public func matches(gitPath: String, branch gitBranch: String?) -> Bool {
            // Git can report /private/tmp for a checkout registered by Foundation under /tmp.
            let listed = URL(fileURLWithPath: gitPath, isDirectory: true)
            return gitBranch == branch && listed.standardizedFileURL.path == path
                && ProjectRegistry.existingFolder(listed)?.path == path
        }
    }

    public struct FileOwner: Identifiable, Equatable, Sendable {
        public let path: String
        public let agentID: UUID
        public var id: String { path }
    }

    public struct Run: Identifiable, Equatable, Sendable {
        public enum State: String, Sendable {
            case waiting = "Waiting"
            case cancelled = "Cancelled"
            case interrupted = "Interrupted"
            case running = "Running"
            case completed = "Completed"
            case failed = "Failed"
            case unconfirmed = "Result unconfirmed"
        }

        /// What happened to a run's proposed file edit. A proposal alone never changes the checkout.
        public enum EditState: String, Sendable {
            case proposed = "Edit awaiting approval"
            case unchanged = "No edit proposed"
            case applied = "Edit applied"
            case declined = "Edit declined"
            case notApplied = "Edit not applied"
            case expired = "Edit proposal expired"
        }

        public struct Edit: Equatable, Sendable {
            public let paths: [String]
            public let state: EditState

            public init(paths: [String], state: EditState) {
                self.paths = paths
                self.state = state
            }

            public init(path: String, state: EditState) { self.init(paths: [path], state: state) }

            /// One path, or the count followed by the paths.
            public var label: String {
                paths.count == 1 ? paths[0] : "\(paths.count) files: " + paths.joined(separator: ", ")
            }

            var stored: String { paths.joined(separator: "\n") }
        }

        public let id: UUID
        public let ticketID: UUID
        public let started: Date
        public let state: State
        public let reply: String?
        public let usage: ManagedChannelResult.Usage?
        public var edit: Edit? = nil
        public var waitReason: String? { state == .waiting ? reply : nil }
    }

    public struct RunHistoryPage: Sendable {
        public let runs: [Run]
        public let nextCursor: UUID?
    }

    public struct ProjectRun: Sendable {
        public let id: UUID
        public let agentID: UUID
        public let channel: String
        public let platform: String
        public let task: String
        public let started: Date
        public let state: Run.State
        public var edit: Run.Edit? = nil
    }

    public enum StoreError: LocalizedError {
        case unavailable, sqlite(Int32), invalidName, invalidTask, unknownAgent(String), invalidFilePath,
             ownershipConflict(String), pathInUse(String), runInProgress, editUnrecorded

        public var errorDescription: String? {
            switch self {
            case .unavailable: "Couldn’t read or save the project Channel."
            case .sqlite(let code): "Couldn’t read or save the project Channel (SQLite \(code))."
            case .invalidName: "Enter a unique Channel name."
            case .invalidTask: "Enter a task without credentials."
            case .unknownAgent(let handle): "\(handle) must match one active Channel member."
            case .invalidFilePath: "Use a project-relative file or folder path."
            case .ownershipConflict(let path): "\(path) already has an overlapping owner."
            case .pathInUse(let path): "\(path) is claimed by another approved run. Try applying the edit when that claim ends."
            case .runInProgress: "This agent already has an active managed run in the Channel."
            case .editUnrecorded: "The file was written, but Foreloop couldn’t record the edit. Check the worktree before continuing."
            }
        }
    }

    private let url: URL

    public init(url: URL) { self.url = url }

    public func channels(for project: RegisteredProject) throws -> [Channel] {
        try withDatabase { db in
            try db.rows("SELECT id, project, name FROM channels WHERE project = ? ORDER BY created, name", [.text(project.path)]) { statement in
                guard let id = db.string(statement, at: 0).flatMap(UUID.init(uuidString:)),
                      let path = db.string(statement, at: 1), let name = db.string(statement, at: 2) else { throw StoreError.unavailable }
                return Channel(id: id, projectPath: path, name: name)
            }
        }
    }

    public func create(name: String, for project: RegisteredProject, members: Set<UUID> = [],
                       lead: UUID? = nil, roster: AgentRoster = .init()) throws -> Channel {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.utf8.count <= 100, !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              SafetyGuards.redactSecrets(in: name) == name else { throw StoreError.invalidName }
        guard ProjectRegistry.existingFolder(URL(fileURLWithPath: project.path)) != nil else { throw StoreError.unavailable }
        guard members.isSubset(of: Set(roster.profiles.filter { $0.archivedAt == nil }.map(\.id))),
              lead.map(members.contains) != false else { throw StoreError.unknownAgent("Channel member") }
        let channel = Channel(id: UUID(), projectPath: project.path, name: name)
        try withDatabase { db in
            try db.transaction {
                try db.execute("INSERT OR IGNORE INTO channels (id, project, name, created) VALUES (?, ?, ?, ?)",
                               [.text(channel.id.uuidString), .text(channel.projectPath), .text(name), .number(Date.now.timeIntervalSince1970)])
                guard sqlite3_changes(db.handle) == 1 else { throw StoreError.invalidName }
                for member in members {
                    try db.execute("INSERT INTO channel_members (channel, agent) VALUES (?, ?)",
                                   [.text(channel.id.uuidString), .text(member.uuidString)])
                }
                if let lead {
                    try db.execute("INSERT INTO channel_leads(channel, agent) VALUES (?, ?)",
                                   [.text(channel.id.uuidString), .text(lead.uuidString)])
                }
            }
        }
        return channel
    }

    public func members(in channel: Channel) throws -> [UUID] {
        try withDatabase { db in
            try members(in: channel, db: db)
        }
    }

    private func members(in channel: Channel, db: Database) throws -> [UUID] {
        try db.rows("SELECT agent FROM channel_members WHERE channel = ? ORDER BY agent", [.text(channel.id.uuidString)]) { statement in
            guard let id = db.string(statement, at: 0).flatMap(UUID.init(uuidString:)) else { throw StoreError.unavailable }
            return id
        }
    }

    public func lead(in channel: Channel) throws -> UUID? {
        try withDatabase { try lead(in: channel, db: $0) }
    }

    private func lead(in channel: Channel, db: Database) throws -> UUID? {
        try db.rows("SELECT agent FROM channel_leads WHERE channel = ?", [.text(channel.id.uuidString)]) { row in
            guard let id = db.string(row, at: 0).flatMap(UUID.init(uuidString:)) else { throw StoreError.unavailable }
            return id
        }.first
    }

    public func setLead(_ id: UUID?, in channel: Channel, roster: AgentRoster) throws {
        try withDatabase { db in
            guard let id else {
                try db.execute("DELETE FROM channel_leads WHERE channel = ?", [.text(channel.id.uuidString)])
                return
            }
            guard roster.profiles.contains(where: { $0.id == id && $0.archivedAt == nil }),
                  try members(in: channel, db: db).contains(id) else { throw StoreError.unknownAgent("The lead") }
            try db.execute("""
                INSERT INTO channel_leads(channel, agent) VALUES (?, ?)
                ON CONFLICT(channel) DO UPDATE SET agent = excluded.agent
                """, [.text(channel.id.uuidString), .text(id.uuidString)])
        }
    }

    public func setMember(_ id: UUID, in channel: Channel, included: Bool) throws {
        try withDatabase { db in
            let operation = included ? "INSERT OR IGNORE INTO channel_members (channel, agent) VALUES (?, ?)"
                                     : "DELETE FROM channel_members WHERE channel = ? AND agent = ?"
            try db.execute(operation, [.text(channel.id.uuidString), .text(id.uuidString)])
        }
    }

    /// A local review reminder. It has no command, credentials or dispatch path.
    public struct Review: Sendable, Equatable {
        public enum Trigger: Hashable, Sendable {
            case hour, retry, after(UUID)
        }
        public let trigger: Trigger
        public let created: Date

        /// A task cannot depend on itself or on a reminder that already depends on it.
        public static func blockedSources(for ticket: UUID, reviews: [UUID: Review]) -> Set<UUID> {
            var children: [UUID: [UUID]] = [:]
            for (id, review) in reviews {
                if case .after(let parent) = review.trigger { children[parent, default: []].append(id) }
            }
            var pending = [ticket]
            var blocked: Set<UUID> = []
            while let current = pending.popLast() {
                if blocked.insert(current).inserted { pending += children[current] ?? [] }
            }
            return blocked
        }

        public func isDue(at now: Date, ticket: UUID, states: [UUID: Run.State]) -> Bool {
            switch trigger {
            case .hour: now >= created.addingTimeInterval(3600)
            case .retry: states[ticket] == .failed
            case .after(let source): states[source] == .completed
            }
        }
    }

    public func queueReview(_ trigger: Review.Trigger?, for ticket: Ticket, in channel: Channel, now: Date = Date()) throws {
        try withDatabase { db in
            let key: [Database.Value] = [.text(ticket.id.uuidString), .text(channel.id.uuidString)]
            guard let trigger else {
                try db.execute("DELETE FROM channel_reviews WHERE ticket = ? AND channel = ?", key)
                return
            }
            // Serialize the dependency check with replacement, even across store instances.
            try db.transaction {
                let source: UUID
                let kind: String
                switch trigger {
                case .hour: kind = "hour"; source = ticket.id
                case .retry: kind = "retry"; source = ticket.id
                case .after(let id):
                    let reviews = try queuedReviews(in: channel, db: db)
                    guard !Review.blockedSources(for: ticket.id, reviews: reviews).contains(id)
                    else { throw StoreError.unavailable }
                    kind = "after"; source = id
                }
                try db.execute("""
                    INSERT OR REPLACE INTO channel_reviews (ticket, channel, kind, source, created)
                    SELECT t.id, t.channel, ?, s.id, ? FROM channel_tickets t
                    JOIN channel_tickets s ON s.channel = t.channel
                    WHERE t.id = ? AND t.channel = ? AND s.id = ?
                    """, [.text(kind), .number(now.timeIntervalSince1970)] + key + [.text(source.uuidString)])
                guard sqlite3_changes(db.handle) == 1 else { throw StoreError.unavailable }
            }
        }
    }

    public func queuedReviews(in channel: Channel) throws -> [UUID: Review] {
        try withDatabase { db in try queuedReviews(in: channel, db: db) }
    }

    private func queuedReviews(in channel: Channel, db: Database) throws -> [UUID: Review] {
        let pairs: [(UUID, Review)] = try db.rows("""
            SELECT ticket, kind, source, created FROM channel_reviews WHERE channel = ?
            """, [.text(channel.id.uuidString)]) { row in
            guard let id = db.string(row, at: 0).flatMap(UUID.init(uuidString:)),
                  let source = db.string(row, at: 2).flatMap(UUID.init(uuidString:)) else { throw StoreError.unavailable }
            let trigger: Review.Trigger
            switch db.string(row, at: 1) {
            case "hour": trigger = .hour
            case "retry": trigger = .retry
            case "after": trigger = .after(source)
            default: throw StoreError.unavailable
            }
            return (id, Review(trigger: trigger, created: Date(timeIntervalSince1970: sqlite3_column_double(row, 3))))
        }
        return Dictionary(uniqueKeysWithValues: pairs)
    }

    public func tickets(in channel: Channel) throws -> [Ticket] {
        try withDatabase { db in
            try db.rows("SELECT id, agent, body, state, created FROM channel_tickets WHERE channel = ? ORDER BY created DESC, rowid",
                        [.text(channel.id.uuidString)]) { statement in
                guard let id = db.string(statement, at: 0).flatMap(UUID.init(uuidString:)),
                      let text = db.string(statement, at: 2),
                      let state = db.string(statement, at: 3).flatMap(Ticket.State.init(rawValue:)) else { throw StoreError.unavailable }
                return Ticket(id: id, agentID: db.string(statement, at: 1).flatMap(UUID.init(uuidString:)), text: text, state: state,
                              created: Date(timeIntervalSince1970: sqlite3_column_double(statement, 4)))
            }
        }
    }

    public struct Assignment: Equatable, Sendable {
        public let agent: AgentProfile
        public let text: String
    }

    /// Preview and save use the same parser. Only the human composer may schedule turns.
    public static func delivery(_ input: String, members: [AgentProfile], lead: UUID?) throws -> [Assignment] {
        let active = members.filter { $0.archivedAt == nil }
        let command = try ChannelCommand.parse(input, members: active)
        guard command == nil || command?.kind == .prompt else { throw StoreError.invalidTask }
        let body = input.trimmingCharacters(in: .whitespacesAndNewlines)
        var tasks = try assign(body, agents: active, lead: lead)
        let intro = tasks.count > 1 && tasks.first?.0 == nil ? tasks.removeFirst().1 + "\n\n" : ""
        guard (1...6).contains(tasks.count) else { throw StoreError.invalidTask }
        return try tasks.map { id, text in
            guard let agent = active.first(where: { $0.id == id }),
                  !text.hasPrefix("!"), text != "/use", !text.hasPrefix("/use ") else { throw StoreError.invalidTask }
            return Assignment(agent: agent, text: intro + text)
        }
    }

    public func post(_ body: String, to channel: Channel, roster: AgentRoster) throws {
        _ = try post(body, to: channel, roster: roster, expecting: nil)
    }

    public func post(_ body: String, to channel: Channel, roster: AgentRoster,
                     expecting preview: [Assignment]?) throws -> [Ticket] {
        let body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, body.utf8.count <= 24_576, !body.contains("\0"),
              SafetyGuards.redactSecrets(in: body) == body else { throw StoreError.invalidTask }
        return try withDatabase { db in
            try db.execute("BEGIN IMMEDIATE")
            do {
                let memberIDs = try members(in: channel, db: db)
                let active = roster.profiles.filter { memberIDs.contains($0.id) && $0.archivedAt == nil }
                let preferred = try lead(in: channel, db: db)
                let leadID = active.first(where: { $0.id == preferred })?.id
                let tickets: [(UUID?, String)]
                if let preview {
                    guard try Self.delivery(body, members: active, lead: leadID) == preview else {
                        throw ChannelCommand.InputError.stale
                    }
                    tickets = preview.map { ($0.agent.id, $0.text) }
                } else {
                    tickets = try Self.assign(body, agents: active, lead: leadID)
                }
                var saved = [Ticket]()
                let date = Date.now.timeIntervalSince1970
                for (agentID, text) in tickets {
                    let id = UUID()
                    let ticketID = id.uuidString
                    saved.append(Ticket(id: id, agentID: agentID, text: text, state: .requested,
                                        created: Date(timeIntervalSince1970: date)))
                    try db.execute(
                        "INSERT INTO channel_tickets (id, channel, agent, body, state, created) VALUES (?, ?, ?, ?, ?, ?)",
                        [.text(ticketID), .text(channel.id.uuidString), agentID.map { .text($0.uuidString) } ?? .empty,
                         .text(text), .text(Ticket.State.requested.rawValue), .number(date)]
                    )
                    if let agentID { try deliverAssignment(ticketID, recipient: agentID, channel: channel, db: db) }
                }
                try db.execute("COMMIT")
                return saved
            } catch {
                try? db.execute("ROLLBACK")
                throw error
            }
        }
    }

    public func setState(_ state: Ticket.State, for ticket: Ticket, in channel: Channel) throws {
        try withDatabase { db in
            try db.execute("UPDATE channel_tickets SET state = ? WHERE id = ? AND channel = ?",
                           [.text(state.rawValue), .text(ticket.id.uuidString), .text(channel.id.uuidString)])
        }
    }

    public func worktrees(in channel: Channel) throws -> [Worktree] {
        try withDatabase { db in
            try db.rows("SELECT agent, path, branch FROM channel_worktrees WHERE channel = ?", [.text(channel.id.uuidString)]) { row in
                guard let id = db.string(row, at: 0).flatMap(UUID.init(uuidString:)),
                      let path = db.string(row, at: 1), let branch = db.string(row, at: 2) else { throw StoreError.unavailable }
                return Worktree(agentID: id, path: path, branch: branch)
            }
        }
    }

    public func beginRun(_ id: UUID, ticket: Ticket, worktree: Worktree, in channel: Channel, paths: [String] = []) throws {
        _ = try admitRun(id, ticket: ticket, worktree: worktree, in: channel, paths: paths, legacy: true)
    }

    /// Records a run's result. `edit` is set only when the run asked for a file edit; its state must be
    /// `.proposed` or `.unchanged`, because nothing is applied until a separate approval.
    public func finishRun(_ id: UUID, in channel: Channel, result: ManagedChannelResult?, edit: Run.Edit? = nil) throws {
        try withDatabase { db in
            try db.transaction {
                let claim = try loadClaim(id, db: db)
                guard claim.compatibility else { throw StoreError.unavailable }
                try complete(claim.lease, in: channel, result: result, edit: edit, db: db)
            }
        }
    }

    func recordResult(_ id: UUID, in channel: Channel, result: ManagedChannelResult?, edit: Run.Edit?, db: Database) throws {
        let state: Run.State = result == nil ? .failed : .completed
        let reply = result.map { SafetyGuards.redactSecrets(in: $0.reply) }
        let usage = result?.usage
        let edit = result == nil ? nil : edit
        guard edit.map({ [.proposed, .unchanged].contains($0.state) && !$0.paths.isEmpty && $0.paths.allSatisfy(Self.isRelativePath) })
                != false else {
            throw StoreError.invalidFilePath
        }
        try db.execute("""
            UPDATE channel_runs SET state = ?, reply = ?, input_tokens = coalesce(?,input_tokens),
                cached_tokens = coalesce(?,cached_tokens), output_tokens = coalesce(?,output_tokens),
                edit_path = ?, edit_state = ?
            WHERE id = ? AND channel = ? AND owner_pid = ? AND state = ?
            """, [.text(state.rawValue), reply.map(Database.Value.text) ?? .empty,
                  usage.map { .integer($0.inputTokens) } ?? .empty,
                  usage?.cachedInputTokens.map(Database.Value.integer) ?? .empty,
                  usage.map { .integer($0.outputTokens) } ?? .empty,
                  edit.map { .text($0.stored) } ?? .empty, edit.map { .text($0.state.rawValue) } ?? .empty,
                  .text(id.uuidString), .text(channel.id.uuidString), .number(Double(getpid())),
                  .text(Run.State.running.rawValue)])
        guard sqlite3_changes(db.handle) == 1 else { throw StoreError.unavailable }
    }

    /// Records that this session declined or failed to apply a pending proposal.
    public func resolveEdit(_ id: UUID, in channel: Channel, as state: Run.EditState) throws {
        guard state == .declined || state == .notApplied else { throw StoreError.unavailable }
        try withDatabase { db in
            guard let host = ChannelProcessIdentity.read(getpid()) else { throw StoreError.unavailable }
            try db.execute("""
                UPDATE channel_runs SET edit_state = ? WHERE id = ? AND channel = ? AND owner_pid = ? AND edit_state = ?
                    AND EXISTS (SELECT 1 FROM channel_claims c WHERE c.run=channel_runs.id AND c.host_start=?)
                """, [.text(state.rawValue), .text(id.uuidString), .text(channel.id.uuidString), .number(Double(getpid())),
                      .text(Run.EditState.proposed.rawValue), .text(host.start)])
            guard sqlite3_changes(db.handle) == 1 else { throw StoreError.unavailable }
        }
    }

    /// Applies a pending proposal from this session while the assignment is checked and locked, then records it.
    /// `work` must perform the write. If the write succeeds but the record fails, this throws `editUnrecorded`.
    public func applyEdit(_ id: UUID, ticket: Ticket, worktree: Worktree, in channel: Channel, paths: [String],
                          _ work: () throws -> Void) throws {
        guard !paths.isEmpty else { throw StoreError.invalidFilePath }
        try withDatabase { db in
            try db.execute("BEGIN IMMEDIATE")
            var committed = false
            defer { if !committed { try? db.execute("ROLLBACK") } }
            try checkApplyClaim(id, ticket: ticket, worktree: worktree, channel: channel, paths: paths, db: db)
            for path in paths { try checkAssignment(ticket, worktree: worktree, in: channel, path: path, db: db) }
            let pending = try db.rows("""
                SELECT 1 FROM channel_runs WHERE id = ? AND channel = ? AND ticket = ? AND agent = ? AND owner_pid = ?
                    AND edit_path = ? AND edit_state = ?
                """, [.text(id.uuidString), .text(channel.id.uuidString), .text(ticket.id.uuidString),
                      .text(worktree.agentID.uuidString), .number(Double(getpid())), .text(paths.joined(separator: "\n")),
                      .text(Run.EditState.proposed.rawValue)]) { _ in true }
            guard !pending.isEmpty else { throw StoreError.unavailable }
            try work()
            do {
                try db.execute("UPDATE channel_runs SET edit_state = ? WHERE id = ? AND edit_state = ?",
                               [.text(Run.EditState.applied.rawValue), .text(id.uuidString), .text(Run.EditState.proposed.rawValue)])
                guard sqlite3_changes(db.handle) == 1 else { throw StoreError.unavailable }
                try db.execute("COMMIT")
                committed = true
            } catch {
                throw StoreError.editUnrecorded
            }
        }
    }

    public func latestRuns(in channel: Channel) throws -> [UUID: Run] {
        try withDatabase { db in
            try reconcileRuns(in: channel, db: db)
            let runs = try db.rows("""
                SELECT r.id, r.ticket, r.state, r.started, r.reply, r.input_tokens, r.cached_tokens, r.output_tokens,
                    r.edit_path, r.edit_state
                FROM channel_runs r WHERE r.channel = ? AND r.rowid =
                    (SELECT max(q.rowid) FROM channel_runs q WHERE q.channel = r.channel AND q.ticket = r.ticket)
                """, [.text(channel.id.uuidString)], read: db.run(from:))
            return Dictionary(uniqueKeysWithValues: runs.map { ($0.ticketID, $0) })
        }
    }

    /// A retry can hide a successful answer in latestRuns. Keep the last successful
    /// attempt per agent separate from live work and never treat queue reasons as output.
    package func lastResults(in channel: Channel) throws -> [UUID: Run] {
        try withDatabase { db in
            let rows = try db.rows("""
                SELECT r.id, r.ticket, r.state, r.started, r.reply, r.input_tokens, r.cached_tokens, r.output_tokens,
                       r.edit_path, r.edit_state, r.agent
                FROM channel_runs r WHERE r.rowid IN (
                    SELECT max(rowid) FROM channel_runs WHERE channel = ? AND state = ? GROUP BY agent
                )
                """, [.text(channel.id.uuidString), .text(Run.State.completed.rawValue)]) { row -> (UUID, Run) in
                guard let agent = db.string(row, at: 10).flatMap(UUID.init(uuidString:)) else {
                    throw StoreError.unavailable
                }
                return (agent, try db.run(from: row))
            }
            return Dictionary(rows, uniquingKeysWith: { _, newer in newer })
        }
    }

    public func runHistory(in channel: Channel, before cursor: UUID? = nil) throws -> RunHistoryPage {
        let pageSize = 20
        return try withDatabase { db in
            try reconcileRuns(in: channel, db: db)
            let channelID = Database.Value.text(channel.id.uuidString)
            let before = cursor.map { Database.Value.text($0.uuidString) } ?? .empty
            let rows = try db.rows("""
                SELECT r.id, r.ticket, r.state, r.started, r.reply, r.input_tokens, r.cached_tokens, r.output_tokens,
                    r.edit_path, r.edit_state
                FROM channel_runs r WHERE r.channel = ? AND
                    (? IS NULL OR r.rowid < (SELECT rowid FROM channel_runs WHERE channel = ? AND id = ?))
                ORDER BY r.rowid DESC LIMIT ?
                """, [channelID, before, channelID, before, .integer(pageSize + 1)], read: db.run(from:))
            let runs = Array(rows.prefix(pageSize))
            return RunHistoryPage(runs: runs, nextCursor: rows.count > pageSize ? runs.last?.id : nil)
        }
    }

    public func recentRuns(for project: RegisteredProject) throws -> [ProjectRun] {
        try withDatabase { db in
            try reconcileProjectClaims(project.path, db: db)
            return try db.rows("""
                SELECT r.id, r.agent, ch.name, t.body, r.started, r.state, r.owner_pid, r.edit_path, r.edit_state, c.host_start, r.platform
                FROM channel_runs r LEFT JOIN channel_claims c ON c.run = r.id JOIN channels ch ON ch.id = r.channel
                JOIN channel_tickets t ON t.id = r.ticket WHERE ch.project = ?
                ORDER BY r.started DESC, r.rowid DESC LIMIT 150
                """, [.text(project.path)]) { row in
                guard let id = db.string(row, at: 0).flatMap(UUID.init(uuidString:)),
                      let agent = db.string(row, at: 1).flatMap(UUID.init(uuidString:)),
                      let channel = db.string(row, at: 2), let task = db.string(row, at: 3),
                      var state = db.string(row, at: 5).flatMap(Run.State.init(rawValue:)) else { throw StoreError.unavailable }
                let owner = sqlite3_column_int(row, 6)
                let exited = db.string(row, at: 9).map { ChannelProcessIdentity(pid: owner, start: $0).liveness == .gone } ?? Self.ownerExited(owner)
                if state == .running && exited && db.string(row, at: 9) == nil { state = .unconfirmed }
                return ProjectRun(id: id, agentID: agent, channel: channel, platform: db.string(row, at: 10) ?? "codex", task: task,
                                  started: Date(timeIntervalSince1970: sqlite3_column_double(row, 4)), state: state,
                                  edit: db.edit(row, at: 7, ownerExited: exited))
            }
        }
    }

    public func withEditAssignment<T>(_ ticket: Ticket, worktree: Worktree, in channel: Channel, paths: [String],
                                      _ work: () throws -> T) throws -> T {
        guard !paths.isEmpty else { throw StoreError.invalidFilePath }
        return try withDatabase { db in
            try db.execute("BEGIN IMMEDIATE")
            defer { try? db.execute("ROLLBACK") }
            for path in paths { try checkAssignment(ticket, worktree: worktree, in: channel, path: path, db: db) }
            return try work()
        }
    }

    func checkAssignment(_ ticket: Ticket, worktree: Worktree, in channel: Channel, path: String, db: Database) throws {
        let matches = try db.rows("""
            SELECT 1 FROM channels ch JOIN channel_tickets t ON t.channel = ch.id
            JOIN channel_worktrees w ON w.channel = ch.id AND w.agent = t.agent
            JOIN channel_members m ON m.channel = ch.id AND m.agent = t.agent
            WHERE ch.id = ? AND ch.project = ? AND t.id = ? AND t.body = ? AND w.agent = ? AND w.path = ? AND w.branch = ?
            """, [.text(channel.id.uuidString), .text(channel.projectPath), .text(ticket.id.uuidString), .text(ticket.text),
                  .text(worktree.agentID.uuidString), .text(worktree.path), .text(worktree.branch)]) { _ in true }
        guard !matches.isEmpty else { throw StoreError.unavailable }
        let parts = Self.pathParts(path)
        if let conflict = try conflictingOwner(parts, agent: worktree.agentID, channel: channel, db: db) {
            throw StoreError.ownershipConflict(conflict.path)
        }
    }

    private func reconcileRuns(in channel: Channel, db: Database) throws {
        try reconcileClaimOwners(channel: channel, db: db)
        let running = try db.rows("SELECT id, owner_pid FROM channel_runs WHERE channel = ? AND state = ? AND id NOT IN (SELECT run FROM channel_claims)",
                                  [.text(channel.id.uuidString), .text(Run.State.running.rawValue)]) { row in
            (db.string(row, at: 0), sqlite3_column_int(row, 1))
        }
        for (id, owner) in running {
            if let id, Self.ownerExited(owner) {
                try db.execute("UPDATE channel_runs SET state = ? WHERE id = ? AND state = ?",
                               [.text(Run.State.unconfirmed.rawValue), .text(id), .text(Run.State.running.rawValue)])
            }
        }
        let proposals = try db.rows("""
            SELECT r.id,r.owner_pid,c.host_start FROM channel_runs r LEFT JOIN channel_claims c ON c.run=r.id
            WHERE r.channel=? AND r.edit_state=?
            """, [.text(channel.id.uuidString), .text(Run.EditState.proposed.rawValue)]) { row in
                (db.string(row, at: 0), sqlite3_column_int(row, 1), db.string(row, at: 2))
            }
        for (id, owner, birth) in proposals {
            let gone = birth.map { ChannelProcessIdentity(pid: owner, start: $0).liveness == .gone } ?? Self.ownerExited(owner)
            if let id, gone {
                try db.execute("UPDATE channel_runs SET edit_state = ? WHERE id = ? AND edit_state = ?",
                               [.text(Run.EditState.expired.rawValue), .text(id), .text(Run.EditState.proposed.rawValue)])
            }
        }
    }

    private static func ownerExited(_ owner: pid_t) -> Bool { owner > 0 && kill(owner, 0) == -1 && errno == ESRCH }

    public func recordWorktree(for agentID: UUID, folder: URL, branch: String, in channel: Channel) throws {
        guard let folder = ProjectRegistry.existingFolder(folder), !branch.isEmpty, !branch.contains("\0") else {
            throw StoreError.unavailable
        }
        try withDatabase { db in
            try db.execute("""
                INSERT INTO channel_worktrees (channel, agent, path, branch) VALUES (?, ?, ?, ?)
                ON CONFLICT (channel, agent) DO UPDATE SET path = excluded.path, branch = excluded.branch
                """, [.text(channel.id.uuidString), .text(agentID.uuidString), .text(folder.path), .text(branch)])
        }
    }

    public func fileOwners(in channel: Channel) throws -> [FileOwner] {
        try withDatabase { db in try fileOwners(in: channel, db: db) }
    }

    public func claim(_ rawPath: String, for agent: UUID, in channel: Channel) throws {
        let path = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = Self.pathParts(path)
        guard !path.isEmpty, path.utf8.count <= 1024, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
              !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              SafetyGuards.redactSecrets(in: path) == path,
              let project = ProjectRegistry.existingFolder(URL(fileURLWithPath: channel.projectPath, isDirectory: true))
        else { throw StoreError.invalidFilePath }
        let file = project.appendingPathComponent(path)
        let resolved = file.resolvingSymlinksInPath()
        guard ProjectHandoff.isAllowed(file), ProjectHandoff.isAllowed(resolved),
              resolved.path == file.path else { throw StoreError.invalidFilePath }

        try withDatabase { db in
            try db.execute("BEGIN IMMEDIATE")
            do {
                guard try members(in: channel, db: db).contains(agent) else { throw StoreError.unavailable }
                try checkNewOwnership(path, agent: agent, channel: channel, db: db)
                if let conflict = try conflictingOwner(parts, agent: agent, channel: channel, db: db) {
                    throw StoreError.ownershipConflict(conflict.path)
                }
                try db.execute("INSERT OR IGNORE INTO channel_owners (channel, path, normalized, agent) VALUES (?, ?, ?, ?)",
                               [.text(channel.id.uuidString), .text(path), .text(parts.joined(separator: "/")), .text(agent.uuidString)])
                try db.execute("COMMIT")
            } catch {
                try? db.execute("ROLLBACK")
                throw error
            }
        }
    }

    public func release(_ owner: FileOwner, in channel: Channel) throws {
        try withDatabase { db in
            try db.execute("DELETE FROM channel_owners WHERE channel = ? AND normalized = ? AND agent = ?",
                           [.text(channel.id.uuidString), .text(Self.pathParts(owner.path).joined(separator: "/")),
                            .text(owner.agentID.uuidString)])
        }
    }

    private func fileOwners(in channel: Channel, db: Database) throws -> [FileOwner] {
        try db.rows("SELECT path, agent FROM channel_owners WHERE channel = ? ORDER BY normalized", [.text(channel.id.uuidString)]) { row in
            guard let path = db.string(row, at: 0),
                  let agent = db.string(row, at: 1).flatMap(UUID.init(uuidString:)) else { throw StoreError.unavailable }
            return FileOwner(path: path, agentID: agent)
        }
    }

    func conflictingOwner(_ parts: [String], agent: UUID, channel: Channel, db: Database) throws -> FileOwner? {
        try fileOwners(in: channel, db: db).first { owner in
            let existing = Self.pathParts(owner.path)
            return owner.agentID != agent && (parts.starts(with: existing) || existing.starts(with: parts))
        }
    }

    static func isRelativePath(_ path: String) -> Bool {
        path.utf8.count <= 1024 && !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            && path.components(separatedBy: "/").allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    static func pathParts(_ path: String) -> [String] {
        path.precomposedStringWithCanonicalMapping.lowercased().components(separatedBy: "/")
    }

    public static func handle(_ agent: AgentProfile) -> String {
        let parts = agent.name.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        return parts.joined(separator: "-")
    }

    private static func assign(_ body: String, agents: [AgentProfile], lead: UUID?) throws -> [(UUID?, String)] {
        let pattern = try NSRegularExpression(pattern: #"(?<![\p{L}\p{N}._/])@([\p{L}\p{N}_-]+)"#)
        let matches = pattern.matches(in: body, range: NSRange(body.startIndex..., in: body))
        guard !matches.isEmpty else { return [(lead, body)] }
        let agents = Dictionary(grouping: agents) { handle($0).lowercased() }
        var assigned: [(UUID?, String)] = []
        for (index, match) in matches.enumerated() {
            guard let name = Range(match.range(at: 1), in: body), let whole = Range(match.range, in: body) else { continue }
            let handle = String(body[name])
            guard let candidates = agents[handle.lowercased()], candidates.count == 1, let agent = candidates.first else {
                throw StoreError.unknownAgent("@" + handle)
            }
            if index == 0 {
                let intro = body[..<whole.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                if !intro.isEmpty { assigned.append((nil, intro)) }
            }
            let end = matches.indices.contains(index + 1) ? Range(matches[index + 1].range, in: body)?.lowerBound : nil
            let task = body[whole.upperBound..<(end ?? body.endIndex)].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !task.isEmpty else { throw StoreError.invalidTask }
            assigned.append((agent.id, task))
        }
        return assigned
    }

    func withDatabase<T>(_ work: (Database) throws -> T) throws -> T {
        guard url.isFileURL, !SafetyGuards.isExcludedPath(url.path) else { throw StoreError.unavailable }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let folder = ProjectRegistry.existingFolder(url.deletingLastPathComponent()),
              let resolved = realpath(folder.path, nil) else { throw StoreError.unavailable }
        defer { free(resolved) }
        let parent = URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
        let file = parent.appendingPathComponent(url.lastPathComponent)
        var handle: OpaquePointer?
        let result = sqlite3_open_v2(file.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOFOLLOW, nil)
        defer { sqlite3_close(handle) }
        guard result == SQLITE_OK, let handle else { throw StoreError.sqlite(result) }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        sqlite3_busy_timeout(handle, 2_000)
        let db = Database(handle: handle)
        try db.execute("PRAGMA foreign_keys = ON")
        try db.execute("""
            CREATE TABLE IF NOT EXISTS channels (
                id TEXT PRIMARY KEY, project TEXT NOT NULL, name TEXT COLLATE NOCASE NOT NULL, created REAL NOT NULL,
                UNIQUE (project, name)
            )
            """)
        try db.execute("""
            CREATE TABLE IF NOT EXISTS channel_members (
                channel TEXT NOT NULL REFERENCES channels(id), agent TEXT NOT NULL, PRIMARY KEY (channel, agent)
            )
            """)
        try db.execute("""
            CREATE TABLE IF NOT EXISTS channel_leads (
                channel TEXT PRIMARY KEY NOT NULL, agent TEXT NOT NULL,
                FOREIGN KEY(channel, agent) REFERENCES channel_members(channel, agent) ON DELETE CASCADE
            )
            """)
        try db.execute("""
            CREATE TABLE IF NOT EXISTS channel_tickets (
                id TEXT PRIMARY KEY, channel TEXT NOT NULL REFERENCES channels(id), agent TEXT,
                body TEXT NOT NULL, state TEXT NOT NULL, created REAL NOT NULL
            )
            """)
        try db.execute("""
            CREATE TABLE IF NOT EXISTS channel_reviews (
                ticket TEXT PRIMARY KEY REFERENCES channel_tickets(id) ON DELETE CASCADE,
                channel TEXT NOT NULL REFERENCES channels(id) ON DELETE CASCADE,
                kind TEXT NOT NULL, source TEXT NOT NULL REFERENCES channel_tickets(id) ON DELETE CASCADE,
                created REAL NOT NULL
            )
            """)
        try db.execute("""
            CREATE TABLE IF NOT EXISTS channel_worktrees (
                channel TEXT NOT NULL REFERENCES channels(id), agent TEXT NOT NULL,
                path TEXT NOT NULL, branch TEXT NOT NULL, PRIMARY KEY (channel, agent)
            )
            """)
        try db.execute("""
            CREATE TABLE IF NOT EXISTS channel_owners (
                channel TEXT NOT NULL REFERENCES channels(id), path TEXT NOT NULL, normalized TEXT NOT NULL,
                agent TEXT NOT NULL, PRIMARY KEY (channel, normalized)
            )
            """)
        try db.execute("""
            CREATE TABLE IF NOT EXISTS channel_runs (
                id TEXT PRIMARY KEY, channel TEXT NOT NULL REFERENCES channels(id),
                ticket TEXT NOT NULL REFERENCES channel_tickets(id), agent TEXT NOT NULL, owner_pid INTEGER NOT NULL,
                started REAL NOT NULL, state TEXT NOT NULL, reply TEXT, input_tokens INTEGER, cached_tokens INTEGER,
                output_tokens INTEGER, platform TEXT NOT NULL DEFAULT 'codex'
            )
            """)
        try db.execute("""
            CREATE UNIQUE INDEX IF NOT EXISTS channel_runs_active ON channel_runs (channel, agent)
            WHERE state = 'Running'
            """)
        try db.execute("CREATE INDEX IF NOT EXISTS channel_runs_ticket ON channel_runs (channel, ticket)")
        let columns = try db.columns(in: "channel_runs")
        // All managed runs written before platform identity was recorded used Codex.
        for (column, type) in [("edit_path", "TEXT"), ("edit_state", "TEXT"), ("platform", "TEXT NOT NULL DEFAULT 'codex'")] where !columns.contains(column) {
            try db.addColumn(column, type: type, to: "channel_runs")
        }
        try createClaimTables(db)
        try createInboxTable(db)
        try db.execute("""
            CREATE TABLE IF NOT EXISTS channel_notes (
                id TEXT PRIMARY KEY, channel TEXT NOT NULL REFERENCES channels(id), parent TEXT,
                body TEXT NOT NULL, created REAL NOT NULL
            )
            """)
        try db.execute("CREATE INDEX IF NOT EXISTS channel_notes_order ON channel_notes(channel, created)")
        try createCommandTable(db)
        try createUsageTables(db)
        return try work(db)
    }

    struct Database {
        enum Value { case text(String), number(Double), integer(Int), empty }
        let handle: OpaquePointer

        func columns(in table: String) throws -> Set<String> {
            Set(try rows("PRAGMA table_info(\(table))", []) { string($0, at: 1) }.compactMap { $0 })
        }

        func ensureColumn(_ column: String, type: String, in table: String) throws {
            if try !columns(in: table).contains(column) { try addColumn(column, type: type, to: table) }
        }

        func addColumn(_ column: String, type: String, to table: String) throws {
            do { try execute("ALTER TABLE \(table) ADD COLUMN \(column) \(type)") }
            catch { guard try columns(in: table).contains(column) else { throw error } }
        }

        func transaction<T>(_ body: () throws -> T) throws -> T {
            try execute("BEGIN IMMEDIATE")
            do {
                let value = try body()
                try execute("COMMIT")
                return value
            } catch {
                try? execute("ROLLBACK")
                throw error
            }
        }

        func execute(_ sql: String, _ values: [Value] = []) throws {
            _ = try rows(sql, values) { _ in true }
        }

        func rows<T>(_ sql: String, _ values: [Value], read: (OpaquePointer) throws -> T) throws -> [T] {
            var statement: OpaquePointer?
            let result = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
            defer { sqlite3_finalize(statement) }
            guard result == SQLITE_OK, let statement else { throw StoreError.sqlite(result) }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            for (offset, value) in values.enumerated() {
                let index = Int32(offset + 1)
                let status: Int32
                switch value {
                case .text(let text): status = sqlite3_bind_text(statement, index, text, -1, transient)
                case .number(let number): status = sqlite3_bind_double(statement, index, number)
                case .integer(let number): status = sqlite3_bind_int64(statement, index, Int64(number))
                case .empty: status = sqlite3_bind_null(statement, index)
                }
                guard status == SQLITE_OK else { throw StoreError.sqlite(status) }
            }
            var output: [T] = []
            while true {
                let status = sqlite3_step(statement)
                if status == SQLITE_DONE { return output }
                guard status == SQLITE_ROW else { throw StoreError.sqlite(status) }
                output.append(try read(statement))
            }
        }

        func string(_ statement: OpaquePointer, at index: Int32) -> String? {
            sqlite3_column_text(statement, index).map { String(cString: $0) }
        }

        func run(from row: OpaquePointer) throws -> Run {
            guard let id = string(row, at: 0).flatMap(UUID.init(uuidString:)),
                  let ticket = string(row, at: 1).flatMap(UUID.init(uuidString:)),
                  let state = string(row, at: 2).flatMap(Run.State.init(rawValue:)) else { throw StoreError.unavailable }
            let usage: ManagedChannelResult.Usage?
            if let input = integer(row, at: 5), let output = integer(row, at: 7) {
                usage = ManagedChannelResult.Usage(inputTokens: input, cachedInputTokens: integer(row, at: 6), outputTokens: output)
            } else {
                usage = nil
            }
            return Run(id: id, ticketID: ticket, started: Date(timeIntervalSince1970: sqlite3_column_double(row, 3)),
                       state: state, reply: string(row, at: 4).map(SafetyGuards.redactSecrets), usage: usage,
                       edit: edit(row, at: 8, ownerExited: false))
        }

        /// Reads an edit path and state pair. A proposal whose session ended can no longer be applied.
        func edit(_ row: OpaquePointer, at index: Int32, ownerExited: Bool) -> Run.Edit? {
            guard let stored = string(row, at: index),
                  var state = string(row, at: index + 1).flatMap(Run.EditState.init(rawValue:)) else { return nil }
            if state == .proposed && ownerExited { state = .expired }
            return Run.Edit(paths: stored.components(separatedBy: "\n"), state: state)
        }

        private func integer(_ row: OpaquePointer, at index: Int32) -> Int? {
            guard sqlite3_column_type(row, index) != SQLITE_NULL else { return nil }
            return Int(sqlite3_column_int64(row, index))
        }
    }
}
