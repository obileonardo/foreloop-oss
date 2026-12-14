import Darwin
import Foundation
import SQLite3

extension ChannelStore {
    public struct RunLease: Equatable, Sendable {
        public let runID: UUID
        public let generation: UUID
    }

    public struct BudgetConsent: Equatable, Sendable {
        public let runID: UUID
        public let agentID: UUID
        public let percent: Int
        public let reason: AgentBudget.Reason

        public init(runID: UUID, agentID: UUID, percent: Int, reason: AgentBudget.Reason = .unavailable) {
            self.runID = runID
            self.agentID = agentID
            self.percent = percent
            self.reason = reason
        }
    }

    public enum BudgetError: LocalizedError {
        case consentRequired
        case newDecision(AgentBudget.Assessment)

        public var errorDescription: String? {
            switch self {
            case .consentRequired: "This run needs a fresh budget review."
            case .newDecision(let assessment): assessment.message
            }
        }
    }

    public enum RunAdmission: Equatable, Sendable {
        case waiting(String)
        case acquired(RunLease)
    }

    public struct CoordinationEvent: Identifiable, Sendable {
        public let id: Int
        public let runID: UUID
        public let date: Date
        public let channel: String
        public let agentID: UUID
        public let detail: String
    }

    struct Claim {
        let lease: RunLease
        let sequence: Int64
        let channelID: UUID
        let ticketID: UUID
        let agentID: UUID
        let repository: String
        let worktree: String
        let branch: String
        let paths: [String]
        let host: ChannelProcessIdentity
        let child: ChannelProcessIdentity?
        let state: Run.State
        let blocker: String?
        let compatibility: Bool
        let expires: TimeInterval
    }

    func createClaimTables(_ db: Database) throws {
        try db.execute("""
            CREATE TABLE IF NOT EXISTS channel_claims (
                ordinal INTEGER PRIMARY KEY AUTOINCREMENT, run TEXT NOT NULL UNIQUE REFERENCES channel_runs(id),
                repository TEXT NOT NULL, generation TEXT NOT NULL, approved_tree TEXT NOT NULL, approved_branch TEXT NOT NULL,
                approved_body TEXT NOT NULL, approved_state TEXT NOT NULL, paths TEXT NOT NULL, host_start TEXT NOT NULL,
                child_pid INTEGER, child_start TEXT, expires REAL NOT NULL, compatibility INTEGER NOT NULL DEFAULT 0)
            """)
        try db.execute("CREATE INDEX IF NOT EXISTS channel_claims_repository ON channel_claims(repository, ordinal)")
        try db.execute("""
            CREATE TABLE IF NOT EXISTS channel_claim_events (
                id INTEGER PRIMARY KEY AUTOINCREMENT, run TEXT NOT NULL REFERENCES channel_runs(id),
                at REAL NOT NULL, detail TEXT NOT NULL)
            """)
        try db.execute("""
            CREATE TABLE IF NOT EXISTS channel_budget_consents (
                run TEXT PRIMARY KEY REFERENCES channel_runs(id), percent INTEGER NOT NULL CHECK(percent BETWEEN 1 AND 100),
                approval TEXT NOT NULL DEFAULT 'unavailable')
            """)
        try db.ensureColumn("approval", type: "TEXT NOT NULL DEFAULT 'unavailable'", in: "channel_budget_consents")
        try db.execute("CREATE INDEX IF NOT EXISTS channel_claim_events_run ON channel_claim_events(run)")
    }

    public func requestRun(_ id: UUID, ticket: Ticket, worktree: Worktree, in channel: Channel,
                           paths: [String], platform: String = "codex", budgetPercent: Int? = nil,
                           consent: BudgetConsent? = nil, share: AgentBudget.Share? = nil) throws -> RunAdmission {
        let assessment = AgentBudget.assess(limit: budgetPercent, platform: platform, agent: worktree.agentID, share: share)
        if let consent {
            guard consent.runID == id, consent.agentID == worktree.agentID, consent.percent == budgetPercent else { throw BudgetError.consentRequired }
        }
        guard budgetPercent.map({ (1...100).contains($0) }) != false else { throw BudgetError.consentRequired }
        if let reason = assessment.reason, reason != consent?.reason { throw BudgetError.newDecision(assessment) }
        return try admitRun(id, ticket: ticket, worktree: worktree, in: channel, paths: paths, legacy: false,
                            platform: platform, budgetPercent: budgetPercent, consent: consent, assessment: assessment)
    }

    func admitRun(_ id: UUID, ticket: Ticket, worktree: Worktree, in channel: Channel,
                  paths: [String], legacy: Bool, platform: String = "codex", budgetPercent: Int? = nil,
                  consent: BudgetConsent? = nil, assessment: AgentBudget.Assessment = .unrestricted) throws -> RunAdmission {
        guard platform.range(of: #"^[a-z0-9][a-z0-9_-]{0,63}$"#, options: .regularExpression) != nil,
              let host = ChannelProcessIdentity.read(getpid()) else { throw StoreError.unavailable }
        return try withDatabase { db in
            try db.transaction {
                guard ticket.agentID == worktree.agentID else { throw StoreError.unavailable }
                let repository: String
                if worktree == .readOnly(agentID: worktree.agentID, in: channel) {
                    guard paths.isEmpty, !legacy else { throw StoreError.unavailable }
                    repository = try textRepository(channel.projectPath)
                } else {
                    repository = try checkedRepository(channel, worktree)
                }
                try validatePaths(paths, checkout: worktree.path)
                let keys: [Database.Value] = [.text(channel.id.uuidString), .text(channel.projectPath), .text(ticket.id.uuidString),
                    .text(ticket.text), .text(ticket.state.rawValue), .text(worktree.agentID.uuidString), .text(worktree.path),
                    .text(worktree.branch)]
                let assigned = try db.rows("""
                    SELECT 1 FROM channels c JOIN channel_tickets t ON t.channel=c.id
                    LEFT JOIN channel_worktrees w ON w.channel=c.id AND w.agent=t.agent
                    JOIN channel_members m ON m.channel=c.id AND m.agent=t.agent
                    WHERE c.id=? AND c.project=? AND t.id=? AND t.body=? AND t.state=? AND t.agent=?
                      AND COALESCE(w.path,c.project)=? AND COALESCE(w.branch,'')=?
                    """, keys) { _ in true }
                guard !assigned.isEmpty else { throw StoreError.unavailable }

                try recover(repository: repository, db: db)
                let existingPlatform = try db.rows("SELECT platform FROM channel_runs WHERE id=?", [.text(id.uuidString)]) { db.string($0, at: 0) }.first ?? nil
                if let existingPlatform, existingPlatform != platform { throw StoreError.unavailable }
                if existingPlatform == nil {
                    try db.execute("""
                        INSERT INTO channel_runs(id, channel, ticket, agent, owner_pid, started, state, platform)
                        VALUES (?,?,?,?,?,?,?,?)
                        """, [.text(id.uuidString), .text(channel.id.uuidString), .text(ticket.id.uuidString),
                              .text(worktree.agentID.uuidString), .integer(Int(host.pid)), .number(Date.now.timeIntervalSince1970),
                              .text(Run.State.waiting.rawValue), .text(platform)])
                    if let budgetPercent {
                        try db.execute("INSERT INTO channel_budget_consents(run,percent,approval) VALUES(?,?,?)",
                                       [.text(id.uuidString), .integer(budgetPercent), .text(consent?.reason.rawValue ?? "within")])
                        let decision = consent == nil ? "Within budget. " : "Allowed once. "
                        try event(id, decision + assessment.message, db: db)
                    }
                    try db.execute("""
                        INSERT INTO channel_claims(run, repository, generation, approved_tree, approved_branch,
                            approved_body, approved_state, paths, host_start, expires, compatibility)
                        VALUES(?,?,?,?,?,?,?,?,?,?,?)
                        """, [.text(id.uuidString), .text(repository), .text(UUID().uuidString), .text(worktree.path),
                              .text(worktree.branch), .text(ticket.text), .text(ticket.state.rawValue), .text(paths.joined(separator: "\n")),
                              .text(host.start), .number(Self.expiration), .integer(legacy ? 1 : 0)])
                }
                let recorded = try recordedBudget(id, db: db)
                guard recorded?.limit == budgetPercent,
                      recorded?.approval == budgetPercent.map({ _ in consent?.reason.rawValue ?? "within" }) else { throw BudgetError.consentRequired }
                let mine = try loadClaim(id, db: db)
                guard mine.host == host, mine.ticketID == ticket.id, mine.channelID == channel.id, mine.agentID == worktree.agentID,
                      mine.repository == repository, mine.worktree == worktree.path, mine.branch == worktree.branch,
                      mine.paths == paths, mine.compatibility == legacy else { throw StoreError.unavailable }
                if mine.state == .running { return .acquired(mine.lease) }
                guard mine.state == .waiting else { throw StoreError.unavailable }

                let queue = try activeClaims(repository, db: db)
                var occupying = queue.filter { $0.state == .running }
                let owners = try repositoryOwners(repository, db: db)
                let olderRuns = try olderRunning(repository, db: db)
                var reason: String?
                for request in queue where request.state == .waiting && request.sequence <= mine.sequence {
                    // Reserve capacity for older eligible approvals even if this process polls first.
                    // A blocked older waiter leaves its slot available for independent work.
                    let blocked = blocker(request, occupying: occupying, owners: owners, olderRuns: olderRuns)
                    if request.lease == mine.lease {
                        reason = blocked
                        break
                    }
                    if blocked == nil { occupying.append(request) }
                }
                if let reason {
                    if legacy { throw StoreError.runInProgress }
                    if reason != mine.blocker {
                        try db.execute("UPDATE channel_runs SET reply=? WHERE id=?", [.text(reason), .text(id.uuidString)])
                        try event(id, reason, db: db)
                    }
                    return .waiting(reason)
                }
                try db.execute("UPDATE channel_runs SET state=?, reply=NULL, started=? WHERE id=?",
                               [.text(Run.State.running.rawValue), .number(Date.now.timeIntervalSince1970), .text(id.uuidString)])
                try db.execute("UPDATE channel_claims SET expires=? WHERE run=?", [.number(Self.expiration), .text(id.uuidString)])
                try event(id, paths.isEmpty ? "Acquired the ticket and one run slot." :
                            "Acquired the ticket, one run slot and \(paths.count) path lock(s).", db: db)
                return .acquired(mine.lease)
            }
        }
    }

    /// Check the persisted decision against the reviewed profile at the last boundary before starting a provider.
    public func validateRunBudget(_ lease: RunLease, agentID: UUID, percent: Int?, platform: String = "codex",
                                  share: AgentBudget.Share? = nil) throws {
        try withDatabase { db in
            let claim = try ownedLease(lease, db: db)
            guard claim.agentID == agentID else { throw StoreError.unavailable }
            let recorded = try recordedBudget(lease.runID, db: db)
            guard recorded?.limit == percent else { throw BudgetError.consentRequired }
            let assessment = AgentBudget.assess(limit: percent, platform: platform, agent: agentID, share: share)
            if let required = assessment.reason, required.rawValue != recorded?.approval { throw BudgetError.newDecision(assessment) }
        }
    }

    private func recordedBudget(_ id: UUID, db: Database) throws -> (limit: Int, approval: String)? {
        try db.rows("SELECT percent,approval FROM channel_budget_consents WHERE run=?", [.text(id.uuidString)]) { row in
            guard let approval = db.string(row, at: 1) else { throw StoreError.unavailable }
            return (Int(sqlite3_column_int64(row, 0)), approval)
        }.first
    }

    private static var expiration: Double { Date.now.addingTimeInterval(30).timeIntervalSince1970 }

    private static let selectClaim = """
        SELECT c.run,c.generation,c.ordinal,r.channel,r.ticket,r.agent,c.repository,c.approved_tree,c.approved_branch,c.paths,
            r.owner_pid,c.host_start,c.child_pid,c.child_start,r.state,r.reply,c.compatibility,c.expires
        FROM channel_claims c JOIN channel_runs r ON r.id=c.run
        """

    private func readClaim(_ row: OpaquePointer, db: Database) throws -> Claim {
        func id(_ n: Int32) throws -> UUID {
            guard let uuid = db.string(row, at: n).flatMap(UUID.init(uuidString:)) else { throw StoreError.unavailable }
            return uuid
        }
        guard let repo = db.string(row, at: 6), let tree = db.string(row, at: 7), let branch = db.string(row, at: 8),
              let paths = db.string(row, at: 9), let hostStart = db.string(row, at: 11),
              let state = db.string(row, at: 14).flatMap(Run.State.init(rawValue:)) else { throw StoreError.unavailable }
        let child = db.string(row, at: 13).map { ChannelProcessIdentity(pid: sqlite3_column_int(row, 12), start: $0) }
        return try Claim(lease: .init(runID: id(0), generation: id(1)), sequence: sqlite3_column_int64(row, 2),
                         channelID: id(3), ticketID: id(4), agentID: id(5), repository: repo, worktree: tree, branch: branch,
                         paths: paths.isEmpty ? [] : paths.components(separatedBy: "\n"),
                         host: .init(pid: sqlite3_column_int(row, 10), start: hostStart), child: child, state: state,
                         blocker: db.string(row, at: 15), compatibility: sqlite3_column_int(row, 16) != 0, expires: sqlite3_column_double(row, 17))
    }

    func loadClaim(_ id: UUID, db: Database) throws -> Claim {
        guard let row = try db.rows(Self.selectClaim + " WHERE c.run=?", [.text(id.uuidString)],
                                    read: { try readClaim($0, db: db) }).first else { throw StoreError.unavailable }
        return row
    }

    private func activeClaims(_ repository: String, db: Database) throws -> [Claim] {
        try db.rows(Self.selectClaim + " WHERE c.repository=? AND r.state IN (?,?) ORDER BY c.ordinal",
                    [.text(repository), .text(Run.State.waiting.rawValue), .text(Run.State.running.rawValue)]) {
            try readClaim($0, db: db)
        }
    }

    private func textRepository(_ path: String) throws -> String {
        if let git = try? ChannelGitIdentity(path) { return git.repository }
        var info = stat()
        guard ProjectRegistry.existingFolder(URL(fileURLWithPath: path))?.path == path,
              lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { throw StoreError.unavailable }
        return "folder:\(info.st_dev):\(info.st_ino)"
    }

    private func checkedRepository(_ channel: Channel, _ tree: Worktree) throws -> String {
        let origin = try ChannelGitIdentity(channel.projectPath), checkout = try ChannelGitIdentity(tree.path)
        guard channel.projectPath != tree.path, origin.repository == checkout.repository,
              checkout.branch == tree.branch else { throw StoreError.unavailable }
        return origin.repository
    }

    private func validatePaths(_ paths: [String], checkout: String) throws {
        guard paths.count <= 8 else { throw StoreError.invalidFilePath }
        var seen: [[String]] = []
        for path in paths {
            let parts = Self.pathParts(path)
            guard Self.isRelativePath(path), !parts.contains(".git"), SafetyGuards.redactSecrets(in: path) == path,
                  !seen.contains(where: { $0.starts(with: parts) || parts.starts(with: $0) })
            else { throw StoreError.invalidFilePath }
            var current = URL(fileURLWithPath: checkout, isDirectory: true)
            for part in path.components(separatedBy: "/") {
                current.appendPathComponent(part)
                var info = stat()
                if lstat(current.path, &info) == 0 {
                    guard info.st_mode & S_IFMT != S_IFLNK else { throw StoreError.invalidFilePath }
                } else if errno != ENOENT { throw StoreError.invalidFilePath }
            }
            guard ProjectHandoff.isAllowed(current) else { throw StoreError.invalidFilePath }
            seen.append(parts)
        }
    }

    private func overlap(_ paths: [String], _ other: [String]) -> String? {
        let components = other.map(Self.pathParts)
        return paths.first { path in
            let a = Self.pathParts(path)
            return components.contains { a.starts(with: $0) || $0.starts(with: a) }
        }
    }

    private func repositoryOwners(_ repository: String, db: Database) throws -> [FileOwner] {
        let rows = try db.rows("""
            SELECT c.project,o.path,o.agent FROM channel_owners o JOIN channels c ON c.id=o.channel ORDER BY o.normalized
            """, []) { (db.string($0, at: 0), db.string($0, at: 1), db.string($0, at: 2)) }
        var matches: [String: Bool] = [:]
        return rows.compactMap { project, path, id in
            guard let project, let path, let agent = id.flatMap(UUID.init(uuidString:)) else { return nil }
            if matches[project] == nil { matches[project] = (try? ChannelGitIdentity(project).repository) == repository }
            return matches[project] == true ? FileOwner(path: path, agentID: agent) : nil
        }
    }

    private func blocker(_ request: Claim, occupying: [Claim], owners: [FileOwner], olderRuns: [LegacyRun]) -> String? {
        if let held = occupying.first(where: { $0.ticketID == request.ticketID }) {
            return "Waiting for this ticket, held by run " + held.lease.runID.uuidString.prefix(8) + "."
        }
        if occupying.contains(where: { $0.channelID == request.channelID && $0.agentID == request.agentID }) ||
            olderRuns.contains(where: { $0.channel == request.channelID.uuidString && $0.agent == request.agentID.uuidString }) {
            return "Waiting for this agent’s earlier run in this Channel."
        }
        let manual = owners.filter { $0.agentID != request.agentID }.map(\.path)
        if let path = overlap(request.paths, manual) { return "Waiting for the ownership assignment on " + path + "." }
        for held in occupying {
            if let path = overlap(request.paths, held.paths) {
                return "Waiting for " + path + ", claimed by run " + held.lease.runID.uuidString.prefix(8) + "."
            }
        }
        return occupying.count + olderRuns.count >= 2 ? "Waiting for one of the repository’s two run slots." : nil
    }

    private struct LegacyRun {
        let channel: String
        let agent: String
    }

    private func olderRunning(_ repository: String, db: Database) throws -> [LegacyRun] {
        let old = try db.rows("""
            SELECT c.project,r.channel,r.agent,r.owner_pid,r.id FROM channel_runs r JOIN channels c ON c.id=r.channel
            LEFT JOIN channel_claims a ON a.run=r.id WHERE a.run IS NULL AND r.state=?
            """, [.text(Run.State.running.rawValue)]) {
                (db.string($0, at: 0), db.string($0, at: 1), db.string($0, at: 2), sqlite3_column_int($0, 3), db.string($0, at: 4))
            }
        var outcomes: [LegacyRun] = []
        for (project, channel, agent, pid, id) in old {
            guard let project, let channel, let agent, (try? ChannelGitIdentity(project).repository) == repository else { continue }
            if kill(pid, 0) == -1 && errno == ESRCH, let id {
                try db.execute("UPDATE channel_runs SET state=? WHERE id=?", [.text(Run.State.unconfirmed.rawValue), .text(id)])
            } else {
                outcomes.append(LegacyRun(channel: channel, agent: agent))
            }
        }
        return outcomes
    }

    public func renewRun(_ lease: RunLease, childPID: pid_t? = nil) throws {
        try withDatabase { db in
            try db.transaction {
                let current = try ownedLease(lease, db: db)
                if current.blocker != nil {
                    try db.execute("UPDATE channel_runs SET reply=NULL WHERE id=?", [.text(lease.runID.uuidString)])
                }
                if let childPID {
                    guard let child = ChannelProcessIdentity.read(childPID, parent: getpid()),
                          current.child == nil || current.child == child else { throw StoreError.unavailable }
                    try db.execute("UPDATE channel_claims SET child_pid=?,child_start=?,expires=? WHERE run=? AND generation=?",
                        [.integer(Int(child.pid)), .text(child.start), .number(Self.expiration), .text(lease.runID.uuidString),
                         .text(lease.generation.uuidString)])
                } else {
                    try db.execute("UPDATE channel_claims SET expires=? WHERE run=? AND generation=?",
                                   [.number(Self.expiration), .text(lease.runID.uuidString), .text(lease.generation.uuidString)])
                }
            }
        }
    }

    public func recordUsage(_ usage: ManagedChannelResult.Usage, for lease: RunLease, in channel: Channel) throws {
        try withDatabase { db in
            try db.transaction {
                let claim = try ownedLease(lease, db: db)
                guard claim.channelID == channel.id else { throw StoreError.unavailable }
                try db.execute("UPDATE channel_runs SET input_tokens=?,cached_tokens=?,output_tokens=? WHERE id=?",
                               [.integer(usage.inputTokens), usage.cachedInputTokens.map(Database.Value.integer) ?? .empty,
                                .integer(usage.outputTokens), .text(lease.runID.uuidString)])
            }
        }
    }

    public func finishRun(_ lease: RunLease, in channel: Channel, result: ManagedChannelResult?, edit: Run.Edit? = nil,
                          acknowledging inboxIDs: [Int64] = [], markForReview: Bool = false) throws {
        try withDatabase { db in
            try db.transaction {
                try complete(lease, in: channel, result: result, edit: edit, acknowledging: inboxIDs, db: db)
                if markForReview, result != nil, edit == nil {
                    try db.execute("""
                        UPDATE channel_tickets SET state=? WHERE channel=? AND state=?
                            AND id=(SELECT ticket FROM channel_runs WHERE id=?)
                        """, [.text(Ticket.State.review.rawValue), .text(channel.id.uuidString),
                              .text(Ticket.State.requested.rawValue), .text(lease.runID.uuidString)])
                }
            }
        }
    }

    public func interruptRunForQuit(_ lease: RunLease, in channel: Channel) throws {
        try withDatabase { db in
            try db.transaction {
                let claim = try ownedLease(lease, db: db)
                guard claim.channelID == channel.id else { throw StoreError.unavailable }
                if let child = claim.child, child.liveness != .gone { throw StoreError.runInProgress }
                try stop(claim, reason: "Stopped when Foreloop quit. Review the run again to restart it.", db: db)
            }
        }
    }

    private func ownedLease(_ lease: RunLease, db: Database) throws -> Claim {
        let claim = try loadClaim(lease.runID, db: db)
        guard claim.state == .running, claim.lease == lease, claim.host == ChannelProcessIdentity.read(getpid())
        else { throw StoreError.unavailable }
        return claim
    }

    func complete(_ lease: RunLease, in channel: Channel, result: ManagedChannelResult?, edit: Run.Edit?,
                  acknowledging inboxIDs: [Int64] = [], db: Database) throws {
        let claim = try ownedLease(lease, db: db)
        guard claim.channelID == channel.id else { throw StoreError.unavailable }
        if let child = claim.child, child.liveness != .gone { throw StoreError.runInProgress }
        if let edit, !Set(edit.paths).isSubset(of: Set(claim.paths)) { throw StoreError.invalidFilePath }
        try recordResult(lease.runID, in: channel, result: result, edit: edit, db: db)
        if result != nil && !inboxIDs.isEmpty {
            try acknowledgeDeliveredInbox(inboxIDs, recipient: claim.agentID, channel: channel, db: db)
        }
        try event(lease.runID, result == nil ? "Run ended without a result. Released its ticket, paths and slot." :
                    "Run completed. Released its ticket, paths and slot.", db: db)
    }

    public func cancelWaitingRun(_ id: UUID, in channel: Channel) throws {
        try withDatabase { db in
            try db.transaction {
                let claim = try loadClaim(id, db: db)
                guard claim.state == .waiting, claim.channelID == channel.id, claim.host == ChannelProcessIdentity.read(getpid())
                else { throw StoreError.unavailable }
                try stop(claim, state: .cancelled, reason: "Waiting run cancelled before launch.", db: db)
            }
        }
    }

    private func stop(_ claim: Claim, state: Run.State = .interrupted, reason: String, db: Database) throws {
        try db.execute("UPDATE channel_runs SET state=?,reply=? WHERE id=? AND state=?",
                       [.text(state.rawValue), .text(reason), .text(claim.lease.runID.uuidString), .text(claim.state.rawValue)])
        if sqlite3_changes(db.handle) == 1 { try event(claim.lease.runID, reason, db: db) }
    }

    private func stillAssigned(_ claim: Claim, db: Database) throws -> Bool {
        let valid = try db.rows("""
            SELECT ch.project FROM channel_claims c JOIN channel_runs r ON r.id=c.run
            JOIN channels ch ON ch.id=r.channel JOIN channel_members m ON m.channel=r.channel AND m.agent=r.agent
            JOIN channel_tickets t ON t.id=r.ticket AND t.channel=r.channel AND t.agent=r.agent
            LEFT JOIN channel_worktrees w ON w.agent=r.agent AND w.channel=r.channel
            WHERE c.run=? AND t.body=c.approved_body AND t.state=c.approved_state AND COALESCE(w.path,ch.project)=c.approved_tree
              AND COALESCE(w.branch,'')=c.approved_branch
            """, [.text(claim.lease.runID.uuidString)]) { db.string($0, at: 0) }
        guard let project = valid.first ?? nil else { return false }
        if claim.worktree == project {
            return claim.paths.isEmpty && claim.branch.isEmpty && (try? textRepository(project)) == claim.repository
        }
        guard let origin = try? ChannelGitIdentity(project),
              let checkout = try? ChannelGitIdentity(claim.worktree), origin.repository == claim.repository,
              checkout.repository == claim.repository, checkout.branch == claim.branch else { return false }
        do { try validatePaths(claim.paths, checkout: claim.worktree); return true } catch { return false }
    }

    /// Reconcile on reopening and on polling. Expiry never outweighs a living or inaccessible process.
    private func recover(repository: String, db: Database) throws {
        for claim in try activeClaims(repository, db: db) {
            let host = claim.host.liveness
            if claim.state == .waiting {
                let approved = try host != .gone && stillAssigned(claim, db: db)
                if !approved {
                    try stop(claim, reason: "Waiting approval expired. Review the run again.", db: db)
                }
            } else if host == .gone, (claim.child?.liveness ?? .gone) == .gone {
                try stop(claim, reason: "Supervisor and child are no longer running. Released the interrupted claim.", db: db)
            } else if claim.expires <= Date.now.timeIntervalSince1970 {
                let reason = "Lease renewal is overdue. Keeping the claim until its process identities are confirmed."
                if claim.blocker != reason {
                    try db.execute("UPDATE channel_runs SET reply=? WHERE id=? AND state=?",
                                   [.text(reason), .text(claim.lease.runID.uuidString), .text(Run.State.running.rawValue)])
                    try event(claim.lease.runID, reason, db: db)
                }
            }
        }
    }

    func reconcileClaimOwners(channel: Channel, db: Database) throws {
        try reconcileProjectClaims(channel.projectPath, db: db)
    }

    func reconcileProjectClaims(_ path: String, db: Database) throws {
        let repositories = try db.rows("""
            SELECT DISTINCT c.repository FROM channel_claims c JOIN channel_runs r ON r.id=c.run JOIN channels ch ON ch.id=r.channel
            WHERE ch.project=? AND r.state IN (?,?)
            """, [.text(path), .text(Run.State.running.rawValue), .text(Run.State.waiting.rawValue)]) { db.string($0, at: 0) }
        for case let repository? in repositories {
            if sqlite3_get_autocommit(db.handle) == 0 { try recover(repository: repository, db: db) }
            else { try db.transaction { try recover(repository: repository, db: db) } }
        }
    }

    /// BEGIN IMMEDIATE covers acquisition, rechecking the review snapshots inside the caller's write,
    /// and release at commit or rollback. No provider or other process can obtain an intersecting lock mid-write.
    func checkApplyClaim(_ id: UUID, ticket: Ticket, worktree: Worktree, channel: Channel, paths: [String], db: Database) throws {
        let claim = try loadClaim(id, db: db)
        guard claim.host == ChannelProcessIdentity.read(getpid()), claim.ticketID == ticket.id, claim.channelID == channel.id,
              claim.worktree == worktree.path, claim.branch == worktree.branch, claim.state == .completed,
              try checkedRepository(channel, worktree) == claim.repository else { throw StoreError.unavailable }
        try validatePaths(paths, checkout: worktree.path)
        try recover(repository: claim.repository, db: db)
        let owners = try repositoryOwners(claim.repository, db: db)
        if let manuallyOwned = overlap(paths, owners.filter { $0.agentID != worktree.agentID }.map(\.path)) {
            throw StoreError.ownershipConflict(manuallyOwned)
        }
        let occupants = try activeClaims(claim.repository, db: db)
        var held = occupants.filter { $0.state == .running }
        let old = try olderRunning(claim.repository, db: db)
        for request in occupants where request.state == .waiting {
            if blocker(request, occupying: held, owners: owners, olderRuns: old) == nil { held.append(request) }
        }
        if let path = overlap(paths, held.flatMap(\.paths)) { throw StoreError.pathInUse(path) }
    }

    func checkNewOwnership(_ path: String, agent: UUID, channel: Channel, db: Database) throws {
        guard let repository = try? ChannelGitIdentity(channel.projectPath).repository else { return }
        try recover(repository: repository, db: db)
        if let conflict = overlap([path], try repositoryOwners(repository, db: db).filter { $0.agentID != agent }.map(\.path)) {
            throw StoreError.ownershipConflict(conflict)
        }
        let running = try activeClaims(repository, db: db).filter { $0.state == .running && $0.agentID != agent }
        if let conflict = overlap([path], running.flatMap(\.paths)) { throw StoreError.pathInUse(conflict) }
    }

    public func coordinationEvents(for project: RegisteredProject) throws -> [CoordinationEvent] {
        try withDatabase { db in
            try reconcileProjectClaims(project.path, db: db)
            return try db.rows("""
                SELECT e.id,e.run,e.at,ch.name,r.agent,e.detail FROM channel_claim_events e
                JOIN channel_runs r ON r.id=e.run JOIN channels ch ON ch.id=r.channel
                WHERE ch.project=? ORDER BY e.id DESC LIMIT 150
                """, [.text(project.path)]) { row in
                guard let run = db.string(row, at: 1).flatMap(UUID.init(uuidString:)), let channel = db.string(row, at: 3),
                      let agent = db.string(row, at: 4).flatMap(UUID.init(uuidString:)), let detail = db.string(row, at: 5)
                else { throw StoreError.unavailable }
                return CoordinationEvent(id: Int(sqlite3_column_int64(row, 0)), runID: run,
                                         date: Date(timeIntervalSince1970: sqlite3_column_double(row, 2)),
                                         channel: channel, agentID: agent, detail: detail)
            }
        }
    }

    private func event(_ id: UUID, _ detail: String, db: Database) throws {
        try db.execute("INSERT INTO channel_claim_events(run,at,detail) VALUES(?,?,?)",
                       [.text(id.uuidString), .number(Date.now.timeIntervalSince1970), .text(detail)])
    }
}
